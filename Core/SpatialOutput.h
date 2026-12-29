// The Swift renderer hands back ordinary interleaved signed PCM only.
// No IEC61937 or encoded payload ever enters this path.
typedef int32_t (*LumaPCMWrite)(void *,const uint8_t *,int32_t,int64_t);
extern void *luma_spatial_new(void);
extern void luma_spatial_drop(void *);
extern int32_t luma_spatial_feed(void *,const uint8_t *,int32_t,int64_t,void *,LumaPCMWrite);

static int32_t writeBed(void *opaque,const uint8_t *samples,int32_t frames,int64_t pts) {
    if (!opaque || !samples || frames<=0 || frames>1024 || pts<0) return -1;
    AVFormatContext *out=opaque;
    AVPacket *a=av_packet_alloc();
    if(!a) return -1;
    int rc=av_new_packet(a,frames*36);
    if(rc>=0) {
        memcpy(a->data,samples,frames*36);
#ifdef LUMA_FIXTURE
        if(getenv("LUMA_COMPARE") && fwrite(samples,36,frames,stdout)!=frames){av_packet_free(&a);return -1;}
#endif
        a->stream_index=1;
        a->pts=a->dts=pts;
        a->duration=frames;
        a->flags=AV_PKT_FLAG_KEY;
        av_packet_rescale_ts(a,(AVRational){1,48000},out->streams[1]->time_base);
        rc=av_interleaved_write_frame(out,a);
    }
    av_packet_free(&a);
    return rc<0 ? -1:0;
}
static int configureBed(AVStream *s) {
    const enum AVChannel map[12]={
        AV_CHAN_FRONT_LEFT,AV_CHAN_FRONT_RIGHT,AV_CHAN_FRONT_CENTER,AV_CHAN_LOW_FREQUENCY,
        AV_CHAN_SIDE_LEFT,AV_CHAN_SIDE_RIGHT,AV_CHAN_BACK_LEFT,AV_CHAN_BACK_RIGHT,
        AV_CHAN_TOP_FRONT_LEFT,AV_CHAN_TOP_FRONT_RIGHT,AV_CHAN_TOP_BACK_LEFT,AV_CHAN_TOP_BACK_RIGHT};
    AVCodecParameters *a=s->codecpar;
    a->codec_type=AVMEDIA_TYPE_AUDIO;a->codec_id=AV_CODEC_ID_PCM_S24LE;
    a->sample_rate=48000;a->bits_per_coded_sample=24;a->bits_per_raw_sample=24;
    a->block_align=36;a->bit_rate=13824000;
    s->time_base=(AVRational){1,48000};
    if(av_channel_layout_custom_init(&a->ch_layout,12)<0)return -1;
    for(int n=0;n<12;n++)a->ch_layout.u.map[n].id=map[n];
    return av_channel_layout_check(&a->ch_layout)?0:-1;
}
