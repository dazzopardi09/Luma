#pragma once
#include <libavformat/avformat.h>
#include <libavutil/intreadwrite.h>

// IEC 61937 is binary data. Never use an ordinary PCM sink for these bytes.
// A sink consumes the buffer synchronously. Return 0 on success.
typedef int (*BurstSink)(void *,const uint8_t *,int);
typedef struct {
    AVFormatContext *out;
    int type, channels, rate;
    int64_t frames;
    BurstSink submit;
    void *opaque;
} BurstWriter;

static void burstClose(BurstWriter *w) {
    if(w->out) {
        if(w->out->pb) {
            uint8_t *tmp=NULL;
            avio_close_dyn_buf(w->out->pb,&tmp);
            av_free(tmp);
            w->out->pb=NULL;
        }
        avformat_free_context(w->out);
        w->out=NULL;
    }
}
static int burstOpen(BurstWriter *w,const AVCodecParameters *a,BurstSink sink,void *opaque) {
    if(!a || !sink || a->sample_rate!=48000 || a->codec_type!=AVMEDIA_TYPE_AUDIO)return -1;
    *w=(BurstWriter){.submit=sink,.opaque=opaque,.channels=2,.rate=48000};
    switch(a->codec_id){
        case AV_CODEC_ID_AC3:w->type=1;break;
        case AV_CODEC_ID_EAC3:w->type=21;w->rate=192000;break;
        case AV_CODEC_ID_TRUEHD:w->type=22;w->rate=192000;w->channels=8;break;
        case AV_CODEC_ID_DTS:
            if(a->profile==AV_PROFILE_DTS_HD_MA || a->profile==AV_PROFILE_DTS_HD_MA_X ||
               a->profile==AV_PROFILE_DTS_HD_MA_X_IMAX || a->profile==AV_PROFILE_DTS_HD_HRA){
                w->type=17;w->rate=192000;w->channels=8;
            } else if(a->profile==AV_PROFILE_DTS)w->type=11;
            else return -1;
            break;
        default:return -1;
    }
    if(avformat_alloc_output_context2(&w->out,NULL,"spdif",NULL)<0)return -1;
    AVStream *s=avformat_new_stream(w->out,NULL);
    if(!s || avcodec_parameters_copy(s->codecpar,a)<0 || avio_open_dyn_buf(&w->out->pb)<0)goto fail;
    s->time_base=(AVRational){1,a->sample_rate};
    AVDictionary *opts=NULL;
    if(w->type==17){
        av_dict_set(&opts,"dtshd_rate","768000",0);
        av_dict_set(&opts,"dtshd_fallback_time","0",0);
    }
    int ok=avformat_write_header(w->out,&opts)>=0 && !av_dict_count(opts);
    av_dict_free(&opts);
    if(ok)return 0;
fail:
    burstClose(w);return -1;
}
static int burstPush(BurstWriter *w,const AVPacket *input){
    if(!w->out || !input || input->size<8 || input->size>61440 || (input->flags&AV_PKT_FLAG_CORRUPT))return -1;
    AVPacket *pkt=av_packet_clone(input);
    if(!pkt)return -1;
    pkt->stream_index=0;
    // Millisecond MKV timestamps can repeat on sub-millisecond TrueHD frames.
    // MAT uses the timing in the access unit. Keep the outer mux clock monotonic.
    pkt->pts=pkt->dts=w->frames++;
    pkt->duration=1;
    int r=av_write_frame(w->out,pkt);
    av_packet_free(&pkt);
    if(r<0)return -1;
    uint8_t *buf=NULL;
    int len=avio_close_dyn_buf(w->out->pb,&buf);
    w->out->pb=NULL;
    if(len<0 || avio_open_dyn_buf(&w->out->pb)<0){av_free(buf);return -1;}
    if(!len){av_free(buf);return 0;}
    int t=len>=8 ? AV_RL16(buf+4)&31 : -1;
    int valid=len>=8 && AV_RL32(buf)==0x4e1ff872 && len%(w->channels*2)==0 &&
        (w->type==11 ? t>=11 && t<=13 : t==w->type);
    if(w->type==22)valid=valid && len==61440 && AV_RL16(buf+6)==61424;
    if(w->type==17){
        // Reject DTS-HD core fallback. The full frame length is big endian before word swapping.
        valid=valid && len>=20 && AV_RL16(buf+18)==input->size;
    }
    int rc=valid ? w->submit(w->opaque,buf,len):-1;
    av_free(buf);
    return rc;
}
