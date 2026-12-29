#import <Foundation/Foundation.h>
#import <stdatomic.h>

/// Fixed-size HTTP reads, only for direct HTTPS Matroska links. Reject whole-file
/// responses before the body arrives and never cache signed URLs or cookies.
@interface HTTPRange : NSObject <NSURLSessionDataDelegate>
@property(nonatomic,strong) NSURLSession *session;
@property(nonatomic,strong) NSMutableData *bytes;
@property(nonatomic,strong) dispatch_semaphore_t ready;
@property(nonatomic) int64_t begin,end,total;
@property(nonatomic) BOOL accepted;
@property(nonatomic,copy) NSString *token,*client;
@property(nonatomic,copy) NSURLCredential * (^credential)(NSURLProtectionSpace *);
@end

@implementation HTTPRange
- (instancetype)init {
    if((self=[super init])){
        NSURLSessionConfiguration *config=NSURLSessionConfiguration.ephemeralSessionConfiguration;
#ifdef LUMA_HTTP_TEST
        config.protocolClasses=@[NSClassFromString(@"FixtureProtocol")];
#endif
        config.URLCache=nil;config.HTTPCookieStorage=nil;config.URLCredentialStorage=nil;
        config.timeoutIntervalForRequest=12;config.timeoutIntervalForResource=22;
        self.session=[NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:nil];
    }
    return self;
}
- (void)URLSession:(NSURLSession *)session didReceiveChallenge:(NSURLAuthenticationChallenge *)challenge completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential *))reply {
    if(!self.credential){reply(NSURLSessionAuthChallengePerformDefaultHandling,nil);return;}
    NSURLCredential *c=self.credential(challenge.protectionSpace);
    reply(c ? NSURLSessionAuthChallengeUseCredential:NSURLSessionAuthChallengeCancelAuthenticationChallenge,c);
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)reply newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completion {
    completion(nil);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completion {
    NSHTTPURLResponse *http=(NSHTTPURLResponse *)response;
    long long a=-1,b=-1,n=-1;
    NSString *range=[http valueForHTTPHeaderField:@"Content-Range"];
    BOOL ok=http.statusCode==206 && range && sscanf(range.UTF8String,"bytes %lld-%lld/%lld",&a,&b,&n)==3 &&
        a==self.begin && b==self.end && n>b && (!self.total||n==self.total);
    if(ok){self.total=n;self.accepted=YES;}
    completion(ok?NSURLSessionResponseAllow:NSURLSessionResponseCancel);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    if(data.length+self.bytes.length>self.end-self.begin+1){self.accepted=NO;[task cancel];return;}
    [self.bytes appendData:data];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if(error)self.accepted=NO;
    dispatch_semaphore_signal(self.ready);
}
- (int)read:(NSURL *)url start:(int64_t)offset into:(uint8_t *)dst size:(int)size cancel:(atomic_bool *)cancel {
    if(size<=0 || offset<0 || offset>INT64_MAX-size || atomic_load(cancel))return -1;
    self.begin=offset;self.end=offset+size-1;
    self.bytes=[NSMutableData dataWithCapacity:size];self.accepted=NO;self.ready=dispatch_semaphore_create(0);
    NSMutableURLRequest *req=[NSMutableURLRequest requestWithURL:url];
    [req setValue:[NSString stringWithFormat:@"bytes=%lld-%lld",self.begin,self.end] forHTTPHeaderField:@"Range"];
    if (self.token.length){
        [req setValue:self.token forHTTPHeaderField:@"X-Plex-Token"];
        [req setValue:self.client forHTTPHeaderField:@"X-Plex-Client-Identifier"];
        [req setValue:@"Luma TV" forHTTPHeaderField:@"X-Plex-Product"];
    }
    [req setValue:@"identity" forHTTPHeaderField:@"Accept-Encoding"];
    NSURLSessionDataTask *task=[self.session dataTaskWithRequest:req];[task resume];
    while(dispatch_semaphore_wait(self.ready,dispatch_time(DISPATCH_TIME_NOW,100*NSEC_PER_MSEC))){
        if(atomic_load(cancel)){[task cancel];return -1;}
    }
    if(!self.accepted || self.bytes.length!=size)return -1;
    memcpy(dst,self.bytes.bytes,size);return size;
}
@end
