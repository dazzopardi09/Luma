#import "Player.h"
int main(int argc,const char **argv){@autoreleasepool{
    if(argc<5 || argc>9)return 2;
    MediaSource *p=[MediaSource new];
    p.renderTrueHD=getenv("LUMA_RENDER")!=NULL;
    if(getenv("LUMA_INDEX"))p.requestedAudio=atoi(getenv("LUMA_INDEX"));
    __block int cues=0;
    if(getenv("LUMA_CAPTION_TEST")){
        p.requestedSubtitle=3;
        p.includeSubtitle=^BOOL(int index,NSString *language){
            fprintf(stderr,"audio=%d %s\\n",index,language.UTF8String);
            return [language isEqualToString:@"por"];
        };
        p.caption=^(double start,double end,NSString *text,NSArray *parts){
            if([text containsString:@"Test caption"])cues++;
        };
    }
    [p consumed:1000];
    [p consumedAudio:1000];
    if(argc>=6)p.offsetMS=atoi(argv[5]);
    if(argc>=7)p.preferCompatible=atoi(argv[6]);
    if(argc>=8)p.checkBitstream=atoi(argv[7]);
    if(argc>=9)p.allowSeparateAudio=atoi(argv[8]);
    NSString *err=[p play:@(argv[1]) folder:@(argv[2]) hdrOnly:atoi(argv[3]) start:atof(argv[4])];
    NSLog(@"%@",p.audioPath);
    if(p.separateAudio)fprintf(stderr,"split %d %d %.3f %s %d\n",p.videoWidth,p.videoHeight,p.frameRate,p.audioLanguage.UTF8String,p.picture);
    NSLog(@"status %@, mode %d, channels %d, origin %.2f duration %.3f",err,p.picture,p.channels,p.origin,p.duration);
    if(getenv("LUMA_CAPTION_TEST"))fprintf(stderr,"selected=%d cues=%d\\n",p.subtitleDecision,cues);
    return err.length?1:0;
}}
