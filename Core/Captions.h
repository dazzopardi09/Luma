// Decode only the selected track. All timestamps refer to the original file.
static void readSubtitle(MediaSource *source, AVCodecContext *decoder, AVPacket *pkt, AVStream *stream, int64_t epoch) {
    if (!source.caption || pkt->pts==AV_NOPTS_VALUE || pkt->size<0) return;
    double start=pkt->pts*av_q2d(stream->time_base)-epoch/(double)AV_TIME_BASE;
    double span=pkt->duration>0 ? pkt->duration*av_q2d(stream->time_base):5;
    if (!isfinite(start)||!isfinite(span)) return;
    if (!decoder) {
        if (pkt->size>65536) return;
        int off=stream->codecpar->codec_id==AV_CODEC_ID_MOV_TEXT ? 2:0;
        if (pkt->size<off)return;
        int length=off ? MIN(AV_RB16(pkt->data),pkt->size-2):pkt->size;
        NSString *value=[[NSString alloc] initWithBytes:pkt->data+off length:length encoding:NSUTF8StringEncoding];
        if (stream->codecpar->codec_id==AV_CODEC_ID_ASS || stream->codecpar->codec_id==AV_CODEC_ID_SSA) {
            for (int i=0;i<8 && value.length;i++){
                NSRange comma=[value rangeOfString:@","];
                if(comma.location==NSNotFound)break;
                value=[value substringFromIndex:NSMaxRange(comma)];
            }
        }
        source.caption(start,start+MIN(span,600),value?:@"",@[]);
        return;
    }
    AVSubtitle sub={0};int ready=0;
    int rc=avcodec_decode_subtitle2(decoder,&sub,&ready,pkt);
    if(rc>=0 && ready) {
        NSMutableArray *layers=[NSMutableArray array];
        for (unsigned n=0;n<MIN(sub.num_rects,8);n++){
            AVSubtitleRect *r=sub.rects[n];
            if(!r || r->type!=SUBTITLE_BITMAP || !r->data[0] || !r->data[1] || r->w<1 || r->h<1 ||
               r->w>4096 || r->h>2160 || r->linesize[0]<r->w || r->nb_colors<1 || r->nb_colors>256) continue;
            NSMutableData *data=[NSMutableData dataWithLength:(NSUInteger)r->w*r->h*4];
            uint8_t *dst=data.mutableBytes;
            for (int y=0;y<r->h;y++) for (int x=0;x<r->w;x++){
                uint8_t ix=r->data[0][y*r->linesize[0]+x];
                uint32_t rgba=ix<r->nb_colors ? ((uint32_t *)r->data[1])[ix] : 0;
                uint8_t a=rgba>>24;
                *dst++=((rgba>>16)&255)*a/255; *dst++=((rgba>>8)&255)*a/255;
                *dst++=(rgba&255)*a/255; *dst++=a;
            }
            [layers addObject:@{@"pixels":data,@"x":@(r->x),@"y":@(r->y),@"w":@(r->w),@"h":@(r->h),
                                @"cw":@(decoder->width>0?decoder->width:1920),@"ch":@(decoder->height>0?decoder->height:1080)}];
        }
        double duration=sub.end_display_time>0 && sub.end_display_time<600000 ? sub.end_display_time/1000.0:60;
        source.caption(start+sub.start_display_time/1000.0,start+duration,@"",layers);
    }
    avsubtitle_free(&sub);
}
