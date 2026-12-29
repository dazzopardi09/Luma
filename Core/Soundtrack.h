#pragma once
#import <Foundation/Foundation.h>
#include <libavformat/avformat.h>
#include <libavcodec/avcodec.h>

// Choose the soundtrack before comparing codecs. An English language tag
// describes the stream, and is not evidence about the film's original language.
static NSString *audioTag(const AVDictionary *tags,const char *name) {
    const AVDictionaryEntry *tag=av_dict_get(tags,name,NULL,0);
    if(!tag || !tag->value)return @"";
    return [[NSString stringWithUTF8String:tag->value] stringByTrimmingCharactersInSet:
            NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString ?: @"";
}
static NSString *languageCode(NSString *value){
    NSString *s=[value componentsSeparatedByCharactersInSet:
        [NSCharacterSet characterSetWithCharactersInString:@"-_"]].firstObject;
    if(!s.length || [@[@"und",@"mul",@"zxx",@"mis",@"unknown"] containsObject:s])return @"";
    // Native filenames never enter the language decision. Support two- and
    // three-letter ISO tags, including common bibliographic variants.
    static NSDictionary *codes;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        NSMutableDictionary *map=[NSMutableDictionary dictionary];
        NSLocale *en=[[NSLocale alloc] initWithLocaleIdentifier:@"en"];
        for(NSString *code in NSLocale.ISOLanguageCodes) {
            NSString *name=[en localizedStringForLanguageCode:code].lowercaseString;
            if(name.length && code.length==2)map[name]=code;
        }
        codes=[map copy];
    });
    if(codes[s])return codes[s];
    NSString *name=[[[NSLocale alloc] initWithLocaleIdentifier:@"en"] localizedStringForLanguageCode:s].lowercaseString;
    return name.length && codes[name] ? codes[name]:s;
}
static BOOL audioDirect(const AVCodecParameters *a){
    return a->codec_id==AV_CODEC_ID_AAC || a->codec_id==AV_CODEC_ID_AC3 || a->codec_id==AV_CODEC_ID_EAC3;
}
typedef struct {
    BOOL supported, extra, dub, primary;
    int original;
} Soundtrack;
static Soundtrack audioTraits(const AVStream *stream,NSString *declared,NSString *lang){
    const AVCodecParameters *a=stream->codecpar;
    if(a->codec_type!=AVMEDIA_TYPE_AUDIO || a->ch_layout.nb_channels<1 || a->ch_layout.nb_channels>8 ||
       (!audioDirect(a) && !avcodec_find_decoder(a->codec_id)))return (Soundtrack){0};
    int flags=stream->disposition;
    NSString *title=audioTag(stream->metadata,"title");
    NSSet *words=[NSSet setWithArray:[title componentsSeparatedByCharactersInSet:NSCharacterSet.alphanumericCharacterSet.invertedSet]];
    BOOL extra=(flags&(AV_DISPOSITION_COMMENT|AV_DISPOSITION_VISUAL_IMPAIRED|AV_DISPOSITION_DESCRIPTIONS)) ||
        [words containsObject:@"commentary"] || [title containsString:@"audio description"] || [title containsString:@"descriptive audio"];
    BOOL original=!!(flags&AV_DISPOSITION_ORIGINAL);
    BOOL dub=!original && ((flags&AV_DISPOSITION_DUB) || [words containsObject:@"dub"] || [words containsObject:@"dubbed"]);
    int evidence=original ? 3 : (declared.length && [lang isEqual:declared]) ? 2 :
        ([words containsObject:@"original"] && ![title containsString:@"non-original"] && ![title containsString:@"not original"]) ? 1:0;
    return (Soundtrack){YES,extra,dub,!!(flags&AV_DISPOSITION_DEFAULT),evidence};
}
static int chooseSoundtrack(AVFormatContext *movie,BOOL compatible){
    NSString *declared=@"";
    for(NSString *tag in @[@"original_language",@"original-language",@"original language",@"original_language_code"]){
        declared=languageCode(audioTag(movie->metadata,tag.UTF8String));
        if(declared.length)break;
    }
    int anchor=-1,top=-1;
    NSString *language=@"";
    Soundtrack selected={0};
    for(int i=0;i<movie->nb_streams;i++) {
        AVStream *s=movie->streams[i];
        if(s->codecpar->codec_type!=AVMEDIA_TYPE_AUDIO)continue;
        NSString *lang=languageCode(audioTag(s->metadata,"language"));
        Soundtrack t=audioTraits(s,declared,lang);
        if(!t.supported)continue;
        int rank=(!t.extra)*32+(!t.dub)*16+t.original*2+t.primary;
        if(rank>top){anchor=i;top=rank;language=lang;selected=t;}
    }
    // With no trustworthy language, do not assume all untagged tracks match.
    if(anchor<0 || !language.length || selected.extra)return anchor;
    int best=-1,result=anchor;
    for(int i=0;i<movie->nb_streams;i++) {
        AVStream *s=movie->streams[i];
        AVCodecParameters *a=s->codecpar;
        if(a->codec_type!=AVMEDIA_TYPE_AUDIO || ![languageCode(audioTag(s->metadata,"language")) isEqual:language])continue;
        Soundtrack t=audioTraits(s,declared,language);
        if(!t.supported || t.extra || t.dub!=selected.dub)continue;
        int quality=a->ch_layout.nb_channels*4+(audioDirect(a)?2:0)+(a->codec_id==AV_CODEC_ID_EAC3?1:0);
        if(compatible && audioDirect(a)){
            quality+=40;
            if(a->codec_id==AV_CODEC_ID_EAC3 && a->profile==AV_PROFILE_EAC3_DDP_ATMOS)quality+=40;
        }
        if(quality>best || (quality==best && i==anchor)){best=quality;result=i;}
    }
    return result;
}
