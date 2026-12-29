#pragma once
#include "Burst.h"
#include <libavutil/mathematics.h>
#include <libavutil/channel_layout.h>

// Single-owner packet timeline. There is deliberately no audio output backend.
// A generation change invalidates buffered packets across seeks and route changes.
typedef enum { TL_FAILED=-1, TL_OK=0, TL_RETRY=1, TL_PREROLL=2, TL_STALE=3 } TimelineResult;
typedef struct {
    BurstWriter writer;
    BurstSink consume;
    void *context;
    uint64_t generation;
    int stream;
    AVRational tb;
    int64_t baseUS, lastUS, carrierFrames;
    unsigned preroll;
    int64_t inputTicks;
    uint16_t lastTick;
    int state;
} BurstTimeline;

enum { TL_CLOSED, TL_RUNNING, TL_PAUSED, TL_FAULT };
static inline void tlClose(BurstTimeline *t) {
    burstClose(&t->writer);
    t->state=TL_CLOSED;
    t->consume=NULL;t->context=NULL;
}
static inline int tlFault(BurstTimeline *t) {
    tlClose(t);t->state=TL_FAULT;return TL_FAILED;
}
static int tlCount(void *opaque,const uint8_t *data,int n) {
    BurstTimeline *t=opaque;
    if(t->state!=TL_RUNNING || !t->consume || n<8 || !data)return -1;
    int type=AV_RL16(data+4)&31;
    int payload=AV_RL16(data+6);
    int stride=t->writer.channels*2;
    if(!payload || n%stride)return -1;
    switch(type) {
        case 1: if(n!=6144 || payload>(n-8)*8)return -1;break;
        case 11: case 12: case 13:
            if(n!=(2048<<(type-11)) || payload>(n-8)*8)return -1;
            break;
        case 17: if(payload>n-8 || n<20 || AV_RL16(data+18)>n-20)return -1;break;
        case 21: if(n!=24576 || payload>n-8)return -1;break;
        case 22: if(n!=61440 || payload!=61424)return -1;break;
        default:return -1;
    }
    if(t->carrierFrames>INT64_MAX-n/stride || t->consume(t->context,data,n))return -1;
    t->carrierFrames+=n/stride;
    return 0;
}
// Must be zero-initialized. Re-open on a new timeline (seek, route or track
// change). Pause/resume alone preserves a partially assembled MAT frame.
static inline int tlOpen(BurstTimeline *t, const AVStream *s, BurstSink sink, void *ctx) {
    tlClose(t);
    if(t->generation==UINT64_MAX)return tlFault(t);
    *t=(BurstTimeline){.generation=t->generation+1,.consume=sink,.context=ctx,
        .baseUS=AV_NOPTS_VALUE,.lastUS=AV_NOPTS_VALUE};
    if(!s || !s->codecpar || !sink || s->time_base.den<=0 || s->time_base.num<=0 ||
       s->index<0 || !av_channel_layout_check(&s->codecpar->ch_layout) ||
       s->codecpar->ch_layout.nb_channels>8 || burstOpen(&t->writer,s->codecpar,tlCount,t)<0)
        return tlFault(t);
    t->stream=s->index;t->tb=s->time_base;t->state=TL_RUNNING;
    return TL_OK;
}
static inline int tlPause(BurstTimeline *t,int pause) {
    if(t->state!=TL_RUNNING && t->state!=TL_PAUSED)return TL_FAILED;
    t->state=pause?TL_PAUSED:TL_RUNNING;
    return TL_OK;
}
// TrueHD has separate presentation and delivery clocks. 48 kHz presentation
// advances by 40 samples per access unit. Delivery follows the rolling 16-bit
// input timing field used by the MAT muxer. Compare like clocks independently
// so partial 20 ms bursts do not inflate measured presentation drift.
static inline int tlWithinLimit(int64_t a,int64_t b) {
    return a>=0 && b>=0 && a-b<=75000 && b-a<=75000;
}
static inline int tlTrueHDClocks(BurstTimeline *t,const AVPacket *p,
                                  int64_t elapsed,int64_t carrierUS) {
    if(p->size<10 || (AV_RB16(p->data)&0x0fff)*2!=p->size)return 0;
    if(AV_RB24(p->data+4)==0xf8726f &&
       (p->data[7]!=0xba || (p->data[8]>>4)!=0))return 0;
    uint16_t tick=AV_RB16(p->data+2);
    if(t->writer.frames>0){
        uint16_t delta=(uint16_t)(tick-t->lastTick);
        if(delta>3600 || t->inputTicks>INT64_MAX-delta)return 0;
        t->inputTicks+=delta;
    }
    t->lastTick=tick;
    int64_t frameUS=av_rescale(t->writer.frames,1000000,1200);
    int64_t deliveryUS=av_rescale(t->inputTicks,1000000,48000);
    return tlWithinLimit(elapsed,frameUS) && tlWithinLimit(carrierUS,deliveryUS) &&
           tlWithinLimit(elapsed,deliveryUS);
}
static inline int tlFeed(BurstTimeline *t,uint64_t gen,const AVPacket *p) {
    if(gen!=t->generation)return TL_STALE;
    if(t->state==TL_PAUSED)return TL_RETRY;
    if(t->state!=TL_RUNNING)return TL_FAILED;
    if(!p || !p->data || p->size<8 || p->size>61440 || p->stream_index!=t->stream ||
       p->pts==AV_NOPTS_VALUE || (p->flags&AV_PKT_FLAG_CORRUPT))return tlFault(t);
    int64_t pts=av_rescale_q(p->pts,t->tb,AV_TIME_BASE_Q);
    if(pts==INT64_MIN || pts==INT64_MAX)return tlFault(t);
    if(t->baseUS==AV_NOPTS_VALUE) {
        if(t->writer.type==22 && (p->size<10 || AV_RB32(p->data+4)!=0xf8726fba)) {
            // A seek can land between two TrueHD major syncs. Never hand
            // an incomplete leading frame to the MAT muxer.
            if(++t->preroll>180)return tlFault(t);
            return TL_PREROLL;
        }
        t->baseUS=pts;
    }
    int64_t elapsed;
    if(__builtin_sub_overflow(pts,t->baseUS,&elapsed) || elapsed<0 ||
       (t->lastUS!=AV_NOPTS_VALUE && pts<t->lastUS))return tlFault(t);
    // Absolute packet PTS may be rounded to milliseconds. Compare the
    // cumulative carrier sample clock instead of adding rounded durations.
    int64_t clockUS=av_rescale(t->carrierFrames,1000000,t->writer.rate);
    if(t->writer.type==22){
        if(!tlTrueHDClocks(t,p,elapsed,clockUS))return tlFault(t);
    }else if(!tlWithinLimit(elapsed,clockUS))return tlFault(t);
    t->lastUS=pts;
    if(burstPush(&t->writer,p)<0)return tlFault(t);
    return TL_OK;
}
