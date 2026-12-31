#import "Player.h"
#import "Soundtrack.h"
#import "Share.h"
#import "BurstTimeline.h"
#import "HTTPRange.h"
#include <libavcodec/avcodec.h>
#include <libavcodec/bsf.h>
#include <stdatomic.h>
#include <math.h>
#include <libavformat/avformat.h>
#include <libavutil/dovi_meta.h>
#include <libavutil/parseutils.h>
#include <libavutil/avstring.h>
#include <libavutil/intreadwrite.h>
#include <libswresample/swresample.h>
#include <Libdovi/rpu_parser.h>
#import "Captions.h"
#include "SpatialOutput.h"

typedef struct {
    struct smb2_context *s;
    struct smb2fh *file;
    int64_t size, pos;
    atomic_bool *cancel;
    int maximum;
    __unsafe_unretained HTTPRange *http;
    __unsafe_unretained NSURL *url;
} Reader;

static int readPacket(void *opaque,uint8_t *dst,int length) {
    Reader *r=opaque;
    if(atomic_load(r->cancel))return AVERROR_EXIT;
    if(r->pos>=r->size)return AVERROR_EOF;
    int n;
    if(r->http) @autoreleasepool {
        n=[r->http read:r->url start:r->pos into:dst size:(int)MIN(length,r->size-r->pos) cancel:r->cancel];
    } else n=smb2_pread(r->s,r->file,dst,MIN(length,r->maximum),r->pos);
    if(n<=0)return AVERROR(EIO);
    r->pos+=n;
    return n;
}
static int64_t seekPacket(void *opaque,int64_t delta,int flag) {
    Reader *r=opaque;
    flag &= ~AVSEEK_FORCE;
    if(flag==AVSEEK_SIZE)return r->size;
    if(flag!=SEEK_SET && flag!=SEEK_CUR && flag!=SEEK_END)return AVERROR(EINVAL);
    int64_t next,base=flag==SEEK_SET?0:flag==SEEK_CUR?r->pos:r->size;
    if(__builtin_add_overflow(base,delta,&next)||next<0||next>r->size)return AVERROR(EINVAL);
    return r->pos=next;
}
static int interrupt(void *opaque) {return atomic_load((atomic_bool *)opaque);}
static int convertPicture(AVPacket *pkt,BOOL strip) {
    AVPacket *dst=av_packet_alloc();
    DoviRpuOpaque *rpu=NULL;
    const DoviData *data=NULL;
    int result=AVERROR_INVALIDDATA;
    if(!dst || av_new_packet(dst,pkt->size)<0 || av_packet_copy_props(dst,pkt)<0)goto done;
    const uint8_t *src=pkt->data;
    int remain=pkt->size,used=0,count=0;
    while(remain) {
        if(remain<6)goto done;
        uint32_t n=AV_RB32(src); src+=4; remain-=4;
        if(n<2||n>(uint32_t)remain)goto done;
        int type=(src[0]>>1)&63;
        const uint8_t *out=src; size_t size=n;
        if(type==63)size=0;
        if(type==62){
            count++;
            if(strip)size=0;
            else {
                rpu=dovi_parse_unspec62_nalu(src,n);
                if(!rpu || dovi_rpu_get_error(rpu) || dovi_convert_rpu_with_mode(rpu,2))goto done;
                data=dovi_write_unspec62_nalu(rpu);
                if(!data||data->len<2||(data->data[0]>>1)!=62)goto done;
                out=data->data;size=data->len;
            }
        }
        if(size) {
            if(size>INT_MAX-4 || used>INT_MAX-4-(int)size)goto done;
            if(used+4+(int)size>dst->size && av_grow_packet(dst,used+4+(int)size-dst->size)<0)goto done;
            AV_WB32(dst->data+used,(uint32_t)size);
            memcpy(dst->data+used+4,out,size);used+=4+(int)size;
        }
        if(data){dovi_data_free(data);data=NULL;}
        if(rpu){dovi_rpu_free(rpu);rpu=NULL;}
        src+=n;remain-=n;
    }
    if(!used||(!strip && count!=1))goto done;
    av_shrink_packet(dst,used);
    av_packet_unref(pkt);av_packet_move_ref(pkt,dst);result=0;
done:
    if(data)dovi_data_free(data);
    if(rpu)dovi_rpu_free(rpu);
    av_packet_free(&dst);
    return result;
}

typedef struct {
    AVCodecContext *ctx;
    SwrContext *swr;
    AVFrame *frame;
    AVPacket *packet;
    int64_t samples,padded;
    int channels,rate;
} PCM;
// Keep valid presentation gaps in decoded PCM. Counting only decoded samples
// shortens a soundtrack after missing frames. Use source timestamps, never
// wall time: a slow network read must not insert silence. Ignore rounding noise
// and bound both per-gap work and the total expansion for malformed inputs.
static int alignPCM(PCM *p,AVFormatContext *out,AVRational tb,int64_t pts) {
    if(pts==AV_NOPTS_VALUE || p->rate>384000 || p->channels<1 || p->channels>8)return 0;
    int64_t at=av_rescale_q(pts,tb,(AVRational){1,p->rate}),gap;
    if(at==AV_NOPTS_VALUE || __builtin_sub_overflow(at,p->samples,&gap) ||
       gap<=p->rate/50 || gap>5LL*p->rate || p->padded+gap>30LL*p->rate)return 0;
    while(gap>0){
        int frames=(int)MIN(gap,4096);
        AVPacket *a=p->packet;av_packet_unref(a);
        if(av_new_packet(a,frames*p->channels*3)<0)return AVERROR(ENOMEM);
        memset(a->data,0,a->size);
        a->pts=a->dts=p->samples;a->duration=frames;a->stream_index=1;a->flags=AV_PKT_FLAG_KEY;
        av_packet_rescale_ts(a,(AVRational){1,p->rate},out->streams[1]->time_base);
        int ret=av_interleaved_write_frame(out,a);
        if(ret<0)return ret;
        p->samples+=frames;p->padded+=frames;gap-=frames;
    }
    return 0;
}
static int decode(PCM *p,AVPacket *input,AVFormatContext *out,AVRational tb) {
    int ret=avcodec_send_packet(p->ctx,input);
    if(ret<0)return ret;
    while((ret=avcodec_receive_frame(p->ctx,p->frame))>=0){
        AVFrame *f=p->frame;
        if(f->ch_layout.nb_channels!=p->channels || f->sample_rate!=p->rate || f->nb_samples<=0 || f->nb_samples>1048576)return AVERROR_INVALIDDATA;
        if(!p->swr) {
            if(swr_alloc_set_opts2(&p->swr,&f->ch_layout,AV_SAMPLE_FMT_S32,p->rate,&f->ch_layout,f->format,p->rate,0,NULL)<0||swr_init(p->swr)<0)return AVERROR_INVALIDDATA;
            p->samples=f->pts==AV_NOPTS_VALUE?0:av_rescale_q(f->pts,tb,(AVRational){1,p->rate});
        } else if((ret=alignPCM(p,out,tb,f->pts))<0)return ret;
        if(p->samples>INT64_MAX-f->nb_samples)return AVERROR_INVALIDDATA;
        AVPacket *a=p->packet;av_packet_unref(a);
        if(av_new_packet(a,f->nb_samples*p->channels*4)<0)return AVERROR(ENOMEM);
        uint8_t *buf=a->data;
        int n=swr_convert(p->swr,&buf,f->nb_samples,(const uint8_t **)f->extended_data,f->nb_samples);
        if(n!=f->nb_samples)return AVERROR_INVALIDDATA;
        for(int i=0;i<n*p->channels;i++){uint32_t v=AV_RL32(buf+i*4);AV_WL24(buf+i*3,v>>8);}
        av_shrink_packet(a,n*p->channels*3);
        a->pts=a->dts=p->samples;a->duration=n;a->stream_index=1;a->flags=AV_PKT_FLAG_KEY;
        p->samples+=n;
        av_packet_rescale_ts(a,(AVRational){1,p->rate},out->streams[1]->time_base);
        if((ret=av_interleaved_write_frame(out,a))<0)return ret;
    }
    return ret==AVERROR(EAGAIN)||ret==AVERROR_EOF?0:ret;
}

// A bounded dry run. Only count validated bursts. There is no route to a speaker.
typedef struct { int bursts; int64_t bytes; } PacketCheck;
static int countBurst(void *ctx,const uint8_t *data,int size) {
    PacketCheck *check=ctx;
    check->bursts++;
    check->bytes+=size;
    return 0;
}
static NSString *audioName(AVCodecParameters *a){
    switch(a->codec_id){
        case AV_CODEC_ID_TRUEHD:return a->profile==AV_PROFILE_TRUEHD_ATMOS ? @"TrueHD Atmos":@"TrueHD";
        case AV_CODEC_ID_EAC3:return a->profile==AV_PROFILE_EAC3_DDP_ATMOS ? @"Dolby Digital Plus Atmos":@"Dolby Digital Plus";
        case AV_CODEC_ID_AC3:return @"Dolby Digital";
        case AV_CODEC_ID_DTS:
            if(a->profile==AV_PROFILE_DTS_HD_MA_X || a->profile==AV_PROFILE_DTS_HD_MA_X_IMAX)return @"DTS:X";
            if(a->profile==AV_PROFILE_DTS_HD_MA || a->profile==AV_PROFILE_DTS_HD_HRA)return @"DTS-HD";
            return @"DTS";
        default:return [@(avcodec_get_name(a->codec_id)) uppercaseString];
    }
}
static NSString *trackLanguage(AVStream *stream) {
    NSString *code=languageCode(audioTag(stream->metadata,"language"));
    if(code.length<2 || code.length>3 ||
       [code rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyz"] invertedSet]].location!=NSNotFound)
        return @"Language unknown";
    return [NSLocale.currentLocale localizedStringForLanguageCode:code] ?: code.uppercaseString;
}
@interface MediaSource ()
@property(atomic,copy,readwrite) NSString *audioPath;
@property(atomic,copy,readwrite) NSString *audioLanguage;
@property(atomic,readwrite) BOOL separateAudio;
@property(atomic,readwrite) double frameRate;
@property(atomic,readwrite) int videoWidth,videoHeight;
@property(atomic,readwrite) double duration,origin;
@property(atomic,readwrite) int channels,picture,subtitleDecision;
@end
@implementation MediaSource {
    atomic_bool _cancelled;
    atomic_int _played, _audioPlayed;
}
- (instancetype)init {
    if((self=[super init])){_requestedAudio=-1;_requestedSubtitle=-1;_audioLanguage=@"";_audioPath=@"";_host=@"";_share=@"";_user=@"";_password=@"";atomic_init(&_cancelled,false);atomic_init(&_played,-1);atomic_init(&_audioPlayed,-1);}
    return self;
}
- (void)stop {atomic_store(&_cancelled,true);}
static void advance(atomic_int *mark,int index){
    int prior=atomic_load(mark);
    while(index>prior && !atomic_compare_exchange_weak(mark,&prior,index)){}
}
- (void)consumed:(int)i {advance(&_played,i);}
- (void)consumedAudio:(int)i {advance(&_audioPlayed,i);}
- (struct smb2_context *)connect {
    return connectReadOnly(self.host.UTF8String,self.share.UTF8String,self.user.UTF8String,self.password.UTF8String);
}
- (NSArray *)list:(NSString *)path {
    if(atomic_load(&_cancelled))return nil;
    struct smb2_context *s=[self connect];
    if(!s)return nil;
    struct smb2dir *dir=atomic_load(&_cancelled)?NULL:smb2_opendir(s,path.UTF8String);
    NSMutableArray *items=dir?[NSMutableArray new]:nil;
    if(dir){
        struct smb2dirent *entry;
        while(!atomic_load(&_cancelled) && (entry=smb2_readdir(s,dir))) @autoreleasepool {
            if(!entry->name||entry->name[0]=='.'||entry->st.smb2_type==SMB2_TYPE_LINK)continue;
            NSString *name=[NSString stringWithUTF8String:entry->name];
            if(!name||[name containsString:@"/"]||[name containsString:@"\\"])continue;
            BOOL folder=entry->st.smb2_type==SMB2_TYPE_DIRECTORY;
            if(!folder&&![@[@"mkv",@"mov",@"mp4",@"m4v"] containsObject:name.pathExtension.lowercaseString])continue;
            [items addObject:@{@"name":name,@"folder":@(folder)}];
        }
        smb2_closedir(s,dir);
    }
    smb2_disconnect_share(s);smb2_destroy_context(s);
    return atomic_load(&_cancelled)?nil:items;
}
#define CHECK(x,reason) do{if(!(x)){failure=reason;goto done;}}while(0)
- (NSString *)play:(NSString *)path folder:(NSString *)folder hdrOnly:(BOOL)hdrOnly start:(double)start {
    if(atomic_load(&_cancelled))return @"";
    av_log_set_level(AV_LOG_ERROR);
    NSString *failure=@"";
    NSString *dst=[folder stringByAppendingPathComponent:@"play.m3u8"];
    HTTPRange *http=nil;
    NSURL *link=self.fileURL;
    Reader r={.cancel=&_cancelled};
    AVFormatContext *in=avformat_alloc_context(),*out=NULL;
    AVIOContext *io=NULL;
    AVBSFContext *adts=NULL;
    AVPacket *pkt=av_packet_alloc();
    AVDictionary *opts=NULL;
    const int offset=MIN(1000,MAX(-1000,self.offsetMS));
    PCM pc={0};
    void *mix=NULL;
    BOOL anchored=NO;
    AVCodecContext *subdecoder=NULL;
    BurstTimeline timeline={0};
    PacketCheck count={0};
    int ret=0;
    BOOL convert=NO;
    CHECK(in && pkt,@"Insufficient memory.");
    in->interrupt_callback=(AVIOInterruptCB){interrupt,&_cancelled};
    const char *local=NULL;
#ifdef LUMA_FIXTURE
    local=path.fileSystemRepresentation;
#else
    if(link) {
        CHECK([link.scheme.lowercaseString isEqualToString:@"https"] ||
              (self.plexToken.length && [link.scheme isEqualToString:@"http"] && [link.path hasPrefix:@"/library/parts/"]),@"Use a secure media source.");
        http=[HTTPRange new];http.token=self.plexToken;http.credential=self.plexCredential;http.client=self.plexClient;r.http=http;r.url=link;
        uint8_t byte;
        CHECK([http read:link start:0 into:&byte size:1 cancel:r.cancel]==1,@"Use a direct MKV link with byte ranges and no redirects.");
        r.size=http.total;
    } else {
    r.s=[self connect];
    CHECK(r.s,@"Can’t reach the share. Check your connection and sign in again.");
    r.file=smb2_open(r.s,path.UTF8String,O_RDONLY);
    CHECK(r.file,@"The server could not open this file.");
    struct smb2_stat_64 st;
    CHECK(smb2_fstat(r.s,r.file,&st)==0 && st.smb2_size>0 && st.smb2_size<=INT64_MAX,@"Cannot read this file.");
    r.size=st.smb2_size;r.maximum=MIN(smb2_get_max_read_size(r.s),1048576);
    }
    unsigned char *buffer=av_malloc(1048576);
    CHECK(buffer,@"No input buffer.");
    io=avio_alloc_context(buffer,1048576,0,&r,readPacket,NULL,seekPacket);
    if(!io)av_free(buffer);
    CHECK(io,@"No input reader.");
    in->pb=io;in->flags|=AVFMT_FLAG_CUSTOM_IO;
#endif
    in->probesize=8*1024*1024;in->max_analyze_duration=3*AV_TIME_BASE;
    CHECK(avformat_open_input(&in,local,NULL,NULL)>=0 && avformat_find_stream_info(in,NULL)>=0,@"Couldn’t read the movie container.");
    int vi=av_find_best_stream(in,AVMEDIA_TYPE_VIDEO,-1,-1,NULL,0);
    CHECK(vi>=0,@"No video stream found.");
    AVStream *vs=in->streams[vi];AVCodecParameters *v0=vs->codecpar;
    CHECK(v0->codec_id==AV_CODEC_ID_HEVC||v0->codec_id==AV_CODEC_ID_H264,@"This build plays HEVC or H.264 video.");
    const int64_t epoch=in->start_time==AV_NOPTS_VALUE?0:in->start_time;
    int64_t length=in->duration;
    // Lavf Matroska files with a positive timestamp offset can report the
    // absolute end as duration. Require matching stream metadata as evidence.
    if(epoch>0 && length>epoch && av_match_name("matroska",in->iformat->name)){
        const AVDictionaryEntry *enc=av_dict_get(in->metadata,"encoder",NULL,0);
        const AVDictionaryEntry *tag=av_dict_get(vs->metadata,"duration",NULL,0);
        int64_t end;
        if(enc && !strncmp(enc->value,"Lavf",4) && tag &&
           av_parse_time(&end,tag->value,1)==0 && end>=epoch &&
           llabs(end-length)<=500000)length-=epoch;
    }
    self.duration=MAX(0,length/(double)AV_TIME_BASE);
    int ai=self.requestedAudio>=0 ? self.requestedAudio : chooseSoundtrack(in,self.preferCompatible);
    CHECK(ai>=0 && ai<in->nb_streams && in->streams[ai]->codecpar->codec_type==AVMEDIA_TYPE_AUDIO,@"Selected audio is unavailable.");
    // The file may identify a different original than the Plex default.
    // Publish a decision for sidecar subtitles before the first video frame.
    BOOL showSub=!self.includeSubtitle || self.includeSubtitle(ai,audioTag(in->streams[ai]->metadata,"language"));
    self.subtitleDecision=showSub ? 1:-1;
    int si=showSub ? self.requestedSubtitle:-1;
    if(si>=0){
        CHECK(si<in->nb_streams && in->streams[si]->codecpar->codec_type==AVMEDIA_TYPE_SUBTITLE,@"Selected subtitles are unavailable.");
        AVCodecParameters *p=in->streams[si]->codecpar;
        if (p->codec_id==AV_CODEC_ID_HDMV_PGS_SUBTITLE || p->codec_id==AV_CODEC_ID_DVD_SUBTITLE) {
            const AVCodec *codec=avcodec_find_decoder(p->codec_id);
            CHECK(codec,@"Bitmap subtitles unavailable.");
            subdecoder=avcodec_alloc_context3(codec);
            CHECK(subdecoder && avcodec_parameters_to_context(subdecoder,p)>=0,@"Subtitle setup failed.");
            subdecoder->pkt_timebase=in->streams[si]->time_base;
            CHECK(avcodec_open2(subdecoder,codec,NULL)>=0,@"Subtitle decoder unavailable.");
        }
    }
    CHECK(ai>=0,@"No supported audio track.");
    AVStream *as=in->streams[ai]; AVCodecParameters *a0=as->codecpar;
    convert=!audioDirect(a0);
    // Plex DVR transport streams carry ADTS-framed AAC. Supply the fMP4
    // muxer with AudioSpecificConfig and raw AAC, keeping the audio intact.
    BOOL transport=av_match_name("mpegts",in->iformat->name);
    if(a0->codec_id==AV_CODEC_ID_AAC && transport){
        const AVBitStreamFilter *filter=av_bsf_get_by_name("aac_adtstoasc");
        CHECK(filter && av_bsf_alloc(filter,&adts)>=0,@"Recording audio filter unavailable.");
        CHECK(avcodec_parameters_copy(adts->par_in,a0)>=0,@"Recording audio setup failed.");
        adts->time_base_in=as->time_base;
        CHECK(av_bsf_init(adts)>=0,@"Couldn’t read the recording’s AAC format.");
    }
#ifdef LUMA_FIXTURE
    fprintf(stderr,"Selected audio stream %d\n",ai);
#endif
    self.audioPath=[NSString stringWithFormat:@"%@ · %@ · %d %@ · %@",
        trackLanguage(as),audioName(a0),a0->ch_layout.nb_channels,
        a0->ch_layout.nb_channels==1 ? @"channel":@"channels",
        convert ? @"24-bit PCM without object audio":@"Compressed audio to tvOS"];
    if(self.checkBitstream){
        // Before creating any HLS output, validate a bounded sample against an
        // isolated timeline. The only consumer is a counter, never a renderer.
        if(tlOpen(&timeline,as,countBurst,&count)!=TL_OK){
            self.audioPath=[self.audioPath stringByAppendingString:@". No packaging test for this format."];
            goto done;
        }
        int64_t bytes=0;
        for(int n=0;n<8192 && bytes<33554432 && count.bursts<12 && !atomic_load(&_cancelled);n++){
            if(av_read_frame(in,pkt)<0)break;
            bytes+=pkt->size;
            if(pkt->stream_index==ai){
                int state=tlFeed(&timeline,timeline.generation,pkt);
                CHECK(state==TL_OK || state==TL_PREROLL,@"Audio sample failed validation. No HDMI output tested.");
            }
            av_packet_unref(pkt);
        }
        CHECK(count.bursts==12,@"Too few complete audio frames to check. No HDMI output tested.");
        self.audioPath=[self.audioPath stringByAppendingString:@". Sample checked silently. HDMI untested."];
#ifdef LUMA_FIXTURE
        fprintf(stderr,"Validated bursts %d, bytes %lld\n",count.bursts,(long long)count.bytes);
#endif
        goto done;
    }
    if(self.renderTrueHD && a0->codec_id==AV_CODEC_ID_TRUEHD) {
        CHECK(a0->profile==AV_PROFILE_TRUEHD_ATMOS && a0->sample_rate==48000,@"Spatial playback needs a 48 kHz TrueHD Atmos track. Choose standard audio.");
        mix=luma_spatial_new();
        CHECK(mix,@"Couldn’t initialise spatial playback. Choose standard audio.");
        self.audioPath=[NSString stringWithFormat:@"%@ · TrueHD Atmos → rendered 7.1.4 PCM · 24-bit",trackLanguage(as)];
    }
    // Selection precedes packaging. Splitting must never change the language
    // or upgrade a dub over an original-language track.
    const AVPacketSideData *sourceDV=av_packet_side_data_get(v0->coded_side_data,v0->nb_coded_side_data,AV_PKT_DATA_DOVI_CONF);
    const AVDOVIDecoderConfigurationRecord *record=sourceDV && sourceDV->size>=sizeof(*record)?(void*)sourceDV->data:NULL;
    const double fps=av_q2d(vs->avg_frame_rate);
    const BOOL separate=self.allowSeparateAudio && self.preferCompatible && !offset &&
        a0->codec_id==AV_CODEC_ID_EAC3 && a0->profile==AV_PROFILE_EAC3_DDP_ATMOS &&
        a0->sample_rate==48000 && a0->ch_layout.nb_channels==6 &&
        v0->codec_id==AV_CODEC_ID_HEVC && v0->color_trc==AVCOL_TRC_SMPTE2084 &&
        record && record->dv_profile==7 && v0->width>0 && v0->height>0 &&
        isfinite(fps) && fps>0 && fps<=60.1;
    if(separate){
        self.audioLanguage=languageCode(audioTag(as->metadata,"language"));
        self.frameRate=fps;self.videoWidth=v0->width;self.videoHeight=v0->height;
        self.separateAudio=YES;
        dst=[folder stringByAppendingPathComponent:@"track%v.m3u8"];
        av_dict_set(&opts,"var_stream_map","v:0,agroup:main a:0,agroup:main,default:yes",0);
        NSString *pattern=[folder stringByAppendingPathComponent:@"part%v_%d.m4s"];
        av_dict_set(&opts,"hls_segment_filename",pattern.fileSystemRepresentation,0);
    }
    CHECK(avformat_alloc_output_context2(&out,NULL,"hls",dst.fileSystemRepresentation)>=0,@"HLS unavailable.");
    out->strict_std_compliance=FF_COMPLIANCE_UNOFFICIAL;
    AVStream *vo=avformat_new_stream(out,NULL), *ao=avformat_new_stream(out,NULL);
    CHECK(vo&&ao&&avcodec_parameters_copy(vo->codecpar,v0)>=0,@"Video setup failed.");
    vo->time_base=vs->time_base; vo->avg_frame_rate=vs->avg_frame_rate;
    AVCodecParameters *v=vo->codecpar;
    v->codec_tag=v->codec_id==AV_CODEC_ID_HEVC?MKTAG('h','v','c','1'):MKTAG('a','v','c','1');
    const AVPacketSideData *sd=av_packet_side_data_get(v->coded_side_data,v->nb_coded_side_data,AV_PKT_DATA_DOVI_CONF);
    AVDOVIDecoderConfigurationRecord *dv=sd&&sd->size>=sizeof(*dv)?(void*)sd->data:NULL;
    BOOL profile7=dv&&dv->dv_profile==7;
    self.picture=v->color_trc==AVCOL_TRC_SMPTE2084?10:0;
    if(profile7){
        CHECK(v->codec_id==AV_CODEC_ID_HEVC && v->extradata_size>22 && v->extradata[0]==1 && (v->extradata[21]&3)==3 && dv->dv_bl_signal_compatibility_id==6 && dv->bl_present_flag,@"This Dolby Vision source has no compatible HDR10 base.");
        if(hdrOnly){av_packet_side_data_remove(v->coded_side_data,&v->nb_coded_side_data,AV_PKT_DATA_DOVI_CONF);self.picture=10;}
        else {dv->dv_profile=8;dv->el_present_flag=0;dv->dv_bl_signal_compatibility_id=1;self.picture=81;}
    }
    self.channels=a0->ch_layout.nb_channels;
    if(mix){
        CHECK(configureBed(ao)==0,@"Couldn’t configure 7.1.4 audio.");
        self.channels=12;
    }else if(convert){
        pc.rate=a0->sample_rate;pc.channels=self.channels;
        pc.ctx=avcodec_alloc_context3(avcodec_find_decoder(a0->codec_id));
        pc.frame=av_frame_alloc();pc.packet=av_packet_alloc();
        CHECK(pc.ctx&&pc.frame&&pc.packet&&pc.rate>0&&avcodec_parameters_to_context(pc.ctx,a0)>=0,@"Audio setup failed.");
        pc.ctx->pkt_timebase=as->time_base;
        CHECK(avcodec_open2(pc.ctx,NULL,NULL)>=0,@"Audio decoder unavailable.");
        AVCodecParameters *a=ao->codecpar;
        a->codec_type=AVMEDIA_TYPE_AUDIO;a->codec_id=AV_CODEC_ID_PCM_S24LE;
        a->sample_rate=pc.rate;a->bits_per_coded_sample=24;a->bits_per_raw_sample=24;
        a->block_align=3*pc.channels;a->bit_rate=(int64_t)pc.rate*pc.channels*24;
        av_channel_layout_copy(&a->ch_layout,&a0->ch_layout);ao->time_base=(AVRational){1,pc.rate};
    } else {
        CHECK(avcodec_parameters_copy(ao->codecpar,a0)>=0,@"Audio setup failed.");
        ao->time_base=as->time_base;ao->codecpar->codec_tag=0;
    }
    av_dict_set(&opts,"hls_segment_type","fmp4",0);
    av_dict_set(&opts,"hls_segment_options","strict=-1",0);
    av_dict_set(&opts,"hls_time","3",0);
    // Keep more complete segments on disk for a normal +30s skip.
    // Leave the separate audio/video path and AVPlayer memory target alone.
    av_dict_set(&opts,"hls_list_size",separate ? "18":"26",0);
    av_dict_set(&opts,"hls_flags","independent_segments+temp_file+delete_segments",0);
    av_dict_set(&opts,"hls_delete_threshold","3",0);
    CHECK(avformat_write_header(out,&opts)>=0,@"Couldn’t initialise playback.");
    CHECK(isfinite(start) && start>=0 && start<=INT32_MAX,@"Invalid resume time. Choose Play from start.");
    if(start>1)CHECK(self.duration==0 || start<self.duration,@"Saved time is past the end. Choose Play from start.");
    // An MPEG-TS seek can land between keyframes. Start the reader a GOP or
    // two earlier, then let the existing player seek to the exact bookmark.
    double readAt=transport ? MAX(0.0,start-5.0) : start;
    if(readAt>1){
        int64_t target;
        CHECK(!__builtin_add_overflow(epoch,(int64_t)(readAt*AV_TIME_BASE),&target),@"Invalid start time.");
        CHECK(av_seek_frame(in,vi,av_rescale_q(target,AV_TIME_BASE_Q,vs->time_base),AVSEEK_FLAG_BACKWARD)>=0,@"Could not resume. Choose Play from start.");
    }
    // Keep the initial playlist clock relative to the movie, as on resume.
    int64_t origin=readAt<=1 && (epoch>0 || transport) ? epoch : AV_NOPTS_VALUE;
    int lastCheck=-1,lastAudio=-1;
    unsigned audioFrames=0;
#ifdef LUMA_FIXTURE
    int64_t fixtureFirst=AV_NOPTS_VALUE;
#endif
    while(!atomic_load(&_cancelled)&&(ret=av_read_frame(in,pkt))>=0){
        int idx=pkt->stream_index;
        if(idx==si && si>=0) @autoreleasepool {
            readSubtitle(self,subdecoder,pkt,in->streams[si],epoch);
        }
        if(idx!=vi&&idx!=ai){av_packet_unref(pkt);continue;}
        AVStream *from=in->streams[idx];
        if(origin==AV_NOPTS_VALUE && readAt>1){
            if(idx!=vi||!(pkt->flags&AV_PKT_FLAG_KEY)||pkt->pts==AV_NOPTS_VALUE){av_packet_unref(pkt);continue;}
            // fMP4 offsets negative decode times. Retain the decoding lead
            // when seeking TS with B-frames, so the bookmark remains exact.
            int64_t anchor=pkt->pts;
            if(transport && pkt->dts!=AV_NOPTS_VALUE && pkt->dts<anchor)anchor=pkt->dts;
            origin=av_rescale_q(anchor,vs->time_base,AV_TIME_BASE_Q);
            // Shift packets by the raw clock, but expose a file-relative bookmark.
            int64_t relative;
            CHECK(origin!=AV_NOPTS_VALUE && !__builtin_sub_overflow(origin,epoch,&relative),@"Invalid keyframe time.");
            self.origin=relative/(double)AV_TIME_BASE;
        }
        if(origin!=AV_NOPTS_VALUE){
            int64_t shift=av_rescale_q(origin,AV_TIME_BASE_Q,from->time_base);
            CHECK(shift!=AV_NOPTS_VALUE,@"Invalid timestamp offset.");
            if(pkt->pts!=AV_NOPTS_VALUE)
                CHECK(!__builtin_sub_overflow(pkt->pts,shift,&pkt->pts),@"Invalid presentation time.");
            if(pkt->dts!=AV_NOPTS_VALUE)
                CHECK(!__builtin_sub_overflow(pkt->dts,shift,&pkt->dts),@"Invalid decode time.");
            if(idx==ai && pkt->pts<0 && !(mix && anchored && pkt->pts==AV_NOPTS_VALUE)){av_packet_unref(pkt);continue;}
        }
        int delay=idx==ai?MAX(0,offset):MAX(0,-offset);
        if(delay){
            int64_t ticks=av_rescale_q(delay,(AVRational){1,1000},from->time_base);
            CHECK(ticks>=0,@"Invalid audio delay.");
            if(pkt->pts!=AV_NOPTS_VALUE)
                CHECK(!__builtin_add_overflow(pkt->pts,ticks,&pkt->pts),@"Invalid delayed presentation time.");
            if(pkt->dts!=AV_NOPTS_VALUE)
                CHECK(!__builtin_add_overflow(pkt->dts,ticks,&pkt->dts),@"Invalid delayed decode time.");
        }
#ifdef LUMA_FIXTURE
        if(idx==ai && pkt->pts!=AV_NOPTS_VALUE && getenv("LUMA_CLIP")){
            if(fixtureFirst==AV_NOPTS_VALUE)fixtureFirst=pkt->pts;
            if((pkt->pts-fixtureFirst)*av_q2d(as->time_base)>=18){ret=AVERROR_EOF;break;}
        }
        if(idx==ai&&!convert&&getenv("LUMA_COMPARE")) CHECK(fwrite(pkt->data,1,pkt->size,stdout)==pkt->size,@"Test write failed");
#endif
        if(idx==ai&&mix){
            // Matroska lacing can omit PTS on the next 40-sample unit.
            // Once anchored, follow the decoder's sample count for those units.
            CHECK(pkt->size>0 && pkt->data,@"Missing TrueHD audio frame.");
            CHECK(anchored || pkt->pts!=AV_NOPTS_VALUE,@"No initial audio timestamp.");
            int64_t at=pkt->pts==AV_NOPTS_VALUE ? -1 : av_rescale_q(pkt->pts,as->time_base,(AVRational){1,48000});
            anchored=YES;
            CHECK(luma_spatial_feed(mix,pkt->data,pkt->size,at,out,writeBed)==0,@"Spatial decoding stopped. Reopen with standard audio.");
            av_packet_unref(pkt);continue;
        }
        if(idx==ai&&convert){
            CHECK(decode(&pc,pkt,out,as->time_base)>=0,@"The multichannel audio could not be decoded.");
            av_packet_unref(pkt);continue;
        }
        if(idx==ai && adts){
            // aac_adtstoasc produces one packet per input without buffering.
            CHECK(av_bsf_send_packet(adts,pkt)>=0 && av_bsf_receive_packet(adts,pkt)>=0,
                  @"Couldn’t unpack the recording’s AAC audio.");
        }
        if(idx==vi&&profile7)CHECK(convertPicture(pkt,hdrOnly)>=0,@"Invalid Dolby metadata. Try the HDR10 base.");
        BOOL key=idx==vi&&(pkt->flags&AV_PKT_FLAG_KEY);
        pkt->stream_index=idx==vi?0:1;
        av_packet_rescale_ts(pkt,from->time_base,out->streams[pkt->stream_index]->time_base);
        pkt->pos=-1;
        CHECK(av_interleaved_write_frame(out,pkt)>=0,@"Stream packaging failed.");
        if(key || (separate && idx==ai && (++audioFrames%32)==0)) @autoreleasepool {
            // Track two independent sequence spaces. A faster consumer may
            // request ahead, but cannot cause eviction of the other track.
            for(int track=0;track<(separate?2:1);track++){
                int *last=track ? &lastAudio:&lastCheck;
                while(*last<INT_MAX-1){
                    NSString *name=separate?[NSString stringWithFormat:@"part%d_%d.m4s",track,*last+1]:
                                            [NSString stringWithFormat:@"play%d.m4s",*last+1];
                    if(access([folder stringByAppendingPathComponent:name].fileSystemRepresentation,F_OK))break;
                    (*last)++;
                }
            }
            while(!atomic_load(&_cancelled)){
                int64_t video=(int64_t)lastCheck-atomic_load(&_played);
                int64_t audio=(int64_t)lastAudio-atomic_load(&_audioPlayed);
                // Leave headroom in the separate 18-fragment window even
                // when the two tracks' boundaries do not line up.
                if(!separate ? video<=12 : (video<14 && audio<14 && (video<=6 || audio<=6)))break;
                usleep(60000);
            }
        }
    }
    if(!atomic_load(&_cancelled)){
        CHECK(ret==AVERROR_EOF && (!in->pb || !in->pb->error || in->pb->error==AVERROR_EOF),@"The network stream stopped. Reopen to resume.");
        CHECK(start<=1 || origin!=AV_NOPTS_VALUE,@"No resume keyframe. Choose Play from start.");
        if(mix)CHECK(luma_spatial_feed(mix,NULL,0,0,out,writeBed)==0,@"Incomplete spatial soundtrack.");
        else if(convert)CHECK(decode(&pc,NULL,out,as->time_base)>=0,@"Incomplete audio stream.");
        CHECK(av_write_trailer(out)>=0,@"Stream ended early.");
    }
done:
    if(mix)luma_spatial_drop(mix);
    av_bsf_free(&adts);
    avcodec_free_context(&subdecoder);
    tlClose(&timeline);
    av_dict_free(&opts);av_packet_free(&pkt);
    avcodec_free_context(&pc.ctx);av_frame_free(&pc.frame);av_packet_free(&pc.packet);swr_free(&pc.swr);
    avformat_free_context(out);avformat_close_input(&in);
    if(io){av_freep(&io->buffer);avio_context_free(&io);}
    [http.session invalidateAndCancel];
    if(r.file)smb2_close(r.s,r.file);
    if(r.s){smb2_disconnect_share(r.s);smb2_destroy_context(r.s);}
    return failure;
}
@end
