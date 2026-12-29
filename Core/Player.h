#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
@interface MediaSource : NSObject
@property(copy) NSString *host, *share, *user, *password;
@property(nonatomic,copy,nullable) NSURL *fileURL;
@property(nonatomic) BOOL preferCompatible;
@property(nonatomic,copy,nullable) NSURLCredential * _Nullable (^plexCredential)(NSURLProtectionSpace *);
@property(nonatomic,copy,nullable) NSString *plexToken;
@property(nonatomic,copy,nullable) NSString *plexClient;
@property(nonatomic) int requestedAudio,requestedSubtitle;
@property(nonatomic,copy,nullable) BOOL (^includeSubtitle)(int,NSString *);
@property(atomic,readonly) int subtitleDecision;
@property(nonatomic,copy,nullable) void (^caption)(double,double,NSString *,NSArray<NSDictionary<NSString *,id> *> *);
@property(nonatomic) int offsetMS;
@property(nonatomic) BOOL checkBitstream;
@property(nonatomic) BOOL renderTrueHD;
@property(nonatomic) BOOL allowSeparateAudio;
@property(atomic,readonly) BOOL separateAudio;
@property(atomic,copy,readonly) NSString *audioLanguage;
@property(atomic,readonly) double frameRate;
@property(atomic,readonly) int videoWidth,videoHeight;
@property(atomic,copy,readonly) NSString *audioPath;
- (NSArray<NSDictionary<NSString *,id> *> * _Nullable)list:(NSString *)path;
- (NSString *)play:(NSString *)path folder:(NSString *)folder hdrOnly:(BOOL)hdrOnly start:(double)start;
- (void)stop;
- (void)consumed:(int)segment;
- (void)consumedAudio:(int)segment;
@property(atomic,readonly) double duration;
@property(atomic,readonly) double origin;
@property(atomic,readonly) int picture;
@property(atomic,readonly) int channels;
@end
NS_ASSUME_NONNULL_END
