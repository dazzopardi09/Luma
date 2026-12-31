#import <Foundation/Foundation.h>
#import <stdatomic.h>

/// Fixed-size reads for direct links and Plex library parts. Reject whole-file
/// responses before the body arrives and never cache signed URLs or cookies.
@interface HTTPRange : NSObject <NSURLSessionDataDelegate>
@property(nonatomic,strong) NSURLSession *session;
@property(nonatomic,strong) NSMutableData *bytes;
@property(nonatomic,strong) dispatch_semaphore_t ready;
@property(nonatomic) int64_t begin,end,total;
@property(nonatomic) BOOL accepted,retryable,rejected;
@property(nonatomic,copy) NSString *validator;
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
    self.rejected=YES;
    completion(nil);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completion {
    NSHTTPURLResponse *http=(NSHTTPURLResponse *)response;
    long long a=-1,b=-1,n=-1;
    NSString *range=[http valueForHTTPHeaderField:@"Content-Range"];
    BOOL ok=http.statusCode==206 && range && sscanf(range.UTF8String,"bytes %lld-%lld/%lld",&a,&b,&n)==3 &&
        a==self.begin && b==self.end && n>b && (!self.total||n==self.total);
    NSString *tag=[http valueForHTTPHeaderField:@"ETag"];
    // A valid If-Range response may omit an unchanged validator.
    if(self.validator && tag && ![self.validator isEqualToString:tag])ok=NO;
    if(ok){
        if(!self.validator && [tag hasPrefix:@"\""] && [tag hasSuffix:@"\""])self.validator=tag;
        self.total=n;self.accepted=YES;
    }else{
        self.rejected=YES;
        switch(http.statusCode){
            case 408: case 500: case 502: case 503: case 504:
                self.retryable=![http valueForHTTPHeaderField:@"Retry-After"];break;
        }
    }
    completion(ok?NSURLSessionResponseAllow:NSURLSessionResponseCancel);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    if(!self.accepted || data.length+self.bytes.length>self.end-self.begin+1){self.rejected=YES;self.accepted=NO;[task cancel];return;}
    [self.bytes appendData:data];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if(error){
        self.accepted=NO;
        if(!self.rejected && [error.domain isEqualToString:NSURLErrorDomain]){
            switch(error.code){
                case NSURLErrorNetworkConnectionLost: case NSURLErrorTimedOut:
                case NSURLErrorCannotConnectToHost: case NSURLErrorNotConnectedToInternet:
                case NSURLErrorDNSLookupFailed: case NSURLErrorCannotFindHost:
                    self.retryable=YES;break;
            }
        }
    }else if(self.accepted && self.bytes.length<self.end-self.begin+1){
        self.retryable=YES;
    }
    dispatch_semaphore_signal(self.ready);
}
- (int)read:(NSURL *)url start:(int64_t)offset into:(uint8_t *)dst size:(int)size cancel:(atomic_bool *)cancel {
    if(size<=0 || offset<0 || offset>INT64_MAX-size || atomic_load(cancel))return -1;
    self.begin=offset;self.end=offset+size-1;
    NSMutableURLRequest *req=[NSMutableURLRequest requestWithURL:url];
    [req setValue:[NSString stringWithFormat:@"bytes=%lld-%lld",self.begin,self.end] forHTTPHeaderField:@"Range"];
    if (self.token.length){
        [req setValue:self.token forHTTPHeaderField:@"X-Plex-Token"];
        [req setValue:self.client forHTTPHeaderField:@"X-Plex-Client-Identifier"];
        [req setValue:@"Luma TV" forHTTPHeaderField:@"X-Plex-Product"];
    }
    [req setValue:@"identity" forHTTPHeaderField:@"Accept-Encoding"];
    // The demuxer reads serially. Only advance its cursor after a complete,
    // validated range. Retry the same bytes while the player drains its buffer.
    for(int attempt=0;attempt<3;attempt++){
        if(attempt){
            for(int slice=0;slice<(attempt==1?2:8);slice++){
                if(atomic_load(cancel))return -1;
                [NSThread sleepForTimeInterval:0.05];
            }
        }
        if(atomic_load(cancel))return -1;
        if(self.validator)[req setValue:self.validator forHTTPHeaderField:@"If-Range"];
        self.bytes=[NSMutableData dataWithCapacity:size];
        self.accepted=NO;self.retryable=NO;self.rejected=NO;
        self.ready=dispatch_semaphore_create(0);
        NSURLSessionDataTask *task=[self.session dataTaskWithRequest:req];[task resume];
        while(dispatch_semaphore_wait(self.ready,dispatch_time(DISPATCH_TIME_NOW,100*NSEC_PER_MSEC))){
            if(atomic_load(cancel)){[task cancel];return -1;}
        }
        if(atomic_load(cancel))return -1;
        if(self.accepted && self.bytes.length==size){
            memcpy(dst,self.bytes.bytes,size);return size;
        }
        if(!self.retryable)return -1;
    }
    return -1;
}
@end
