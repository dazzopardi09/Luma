// Offline exercise of the real Plex file reader. No server or user data.
#define LUMA_HTTP_TEST 1
#import "HTTPRange.h"
#include <assert.h>

static NSArray<NSString *> *script;
static int calls;
static atomic_bool cancelled;
static NSString *expected;

@interface FixtureProtocol : NSURLProtocol
@end
@implementation FixtureProtocol
+ (BOOL)canInitWithRequest:(NSURLRequest *)request {return YES;}
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request {return request;}
- (void)stopLoading {}
- (void)startLoading {
    assert(calls<script.count);
    NSString *step=script[calls++];
    assert([[self.request valueForHTTPHeaderField:@"Range"] isEqualToString:expected]);
    assert([[self.request valueForHTTPHeaderField:@"Accept-Encoding"] isEqualToString:@"identity"]);
    if([step isEqual:@"cancel"])atomic_store(&cancelled,true);
    if([step isEqual:@"drop"] || [step isEqual:@"cancel"] || [step isEqual:@"tls"]){
        NSInteger code=[step isEqual:@"tls"]?NSURLErrorServerCertificateUntrusted:NSURLErrorNetworkConnectionLost;
        [self.client URLProtocol:self didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:code userInfo:nil]];
        return;
    }
    BOOL first=[expected isEqual:@"bytes=0-0"];
    if(!first)assert([[self.request valueForHTTPHeaderField:@"If-Range"] isEqual:@"\"v1\""]);
    NSInteger status=step.integerValue ?: 206;
    NSString *range=first?@"bytes 0-0/16":@"bytes 4-7/16";
    if([step isEqual:@"offset"])range=@"bytes 5-8/16";
    if([step isEqual:@"length"])range=@"bytes 4-7/20";
    NSString *tag=[step isEqual:@"changed"] ? @"\"v2\"":@"\"v1\"";
    NSDictionary *headers=@{@"Content-Range":range,@"ETag":tag};
    NSHTTPURLResponse *reply=[[NSHTTPURLResponse alloc]initWithURL:self.request.URL statusCode:status HTTPVersion:@"HTTP/1.1" headerFields:headers];
    [self.client URLProtocol:self didReceiveResponse:reply cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    if(status==206){
        NSString *body=first?@"a":@"efgh";
        if([step isEqual:@"short"] || [step isEqual:@"partial"])body=@"XX";
        if([step isEqual:@"excess"])body=@"XXXXX";
        [self.client URLProtocol:self didLoadData:[body dataUsingEncoding:NSUTF8StringEncoding]];
        if([step isEqual:@"partial"]){
            [self.client URLProtocol:self didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil]];
            return;
        }
    }
    [self.client URLProtocolDidFinishLoading:self];
}
@end

static void check(NSArray<NSString *> *events,BOOL success){
    @autoreleasepool {
        atomic_store(&cancelled,false);
        HTTPRange *reader=[HTTPRange new];
        NSURL *url=[NSURL URLWithString:@"https://fixture.invalid/library/parts/1/file.mkv"];
        uint8_t dst[4]={0};
        expected=@"bytes=0-0";script=@[@"ok"];calls=0;
        assert([reader read:url start:0 into:dst size:1 cancel:&cancelled]==1 && dst[0]=='a');
        memset(dst,'0',4);
        expected=@"bytes=4-7";script=events;calls=0;
        int result=[reader read:url start:4 into:dst size:4 cancel:&cancelled];
        assert(calls==events.count && result==(success?4:-1));
        assert(memcmp(dst,success?"efgh":"0000",4)==0);
        [reader.session invalidateAndCancel];
    }
}

int main(void){
    @autoreleasepool {
        check(@[@"ok"],YES);
        check(@[@"drop",@"ok"],YES);
        check(@[@"partial",@"short",@"ok"],YES);
        check(@[@"503",@"ok"],YES);
        check(@[@"drop",@"drop",@"drop"],NO);
        for(NSString *s in @[@"401",@"403",@"302",@"200",@"416",@"offset",@"length",@"changed",@"excess",@"tls",@"cancel"])
            check(@[s],NO);
        puts("PASS same-offset recovery after drops, partial reads and 503. No partial output, file changes, unsafe retries or runaway retries.");
    }
}
