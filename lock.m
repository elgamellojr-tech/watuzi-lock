#import <UIKit/UIKit.h>
#import <CommonCrypto/CommonCrypto.h>

static NSString *const kFBPrefsDomain = @"com.fogonboss.idkey.prefs";
static NSString *const kFBUserIdKey   = @"fb_user_unique_id";
static NSString *const kFBExpKey      = @"fb_expires_timestamp";
static NSString *const kFBUnlockedKey = @"fb_unlocked_state";
static NSString *const kFBSecretKey   = @"NSTA";
static NSString *const kFBAdminPin    = @"9090";
static const NSTimeInterval kFB30Days = 30.0 * 24.0 * 60.0 * 60.0;

static NSString *FBHex(NSData *d) {
    const unsigned char *b = (const unsigned char *)[d bytes];
    NSMutableString *s = [NSMutableString stringWithCapacity:[d length] * 2];
    for (NSUInteger i = 0; i < [d length]; i++) [s appendFormat:@"%02X", b[i]];
    return s;
}

static NSString *FBGenKey(NSString *uid, NSTimeInterval exp) {
    NSString *idClean = [[uid uppercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    long long e = (long long)floor(exp);
    NSString *msg = [NSString stringWithFormat:@"%@|%lld", idClean, e];
    NSData *kd = [kFBSecretKey dataUsingEncoding:NSUTF8StringEncoding];
    NSData *md = [msg dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char mac[CC_SHA256_DIGEST_LENGTH];
    CCHmac(kCCHmacAlgSHA256, [kd bytes], (size_t)[kd length], [md bytes], (size_t)[md length], mac);
    NSString *sig = [FBHex([NSData dataWithBytes:mac length:CC_SHA256_DIGEST_LENGTH]) substringToIndex:8];
    return [NSString stringWithFormat:@"FB-%llX-%@", e, sig];
}

static BOOL FBCheckKey(NSString *key, NSString *uid, NSTimeInterval *outExp) {
    if (!key || !uid) return NO;
    NSArray<NSString *> *p = [[[key uppercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] componentsSeparatedByString:@"-"];
    if ([p count] != 3 || ![p[0] isEqualToString:@"FB"]) return NO;
    unsigned long long ev = 0;
    if (![[NSScanner scannerWithString:p[1]] scanHexLongLong:&ev] || ev == 0) return NO;
    NSTimeInterval exp = (NSTimeInterval)ev, now = [[NSDate date] timeIntervalSince1970];
    if (now >= exp || exp > now + (31.0 * 24.0 * 60.0 * 60.0)) return NO;
    if (![[key uppercaseString] isEqualToString:FBGenKey(uid, exp)]) return NO;
    if (outExp) *outExp = exp;
    return YES;
}

@interface FBLicense : NSObject
+ (NSUserDefaults *)d;
+ (NSString *)uid;
+ (BOOL)active;
+ (NSTimeInterval)expiresAt;
+ (NSInteger)days;
+ (void)revoke;
+ (BOOL)activate:(NSString *)k msg:(NSString **)msg;
@end

@implementation FBLicense
+ (NSUserDefaults *)d {
    static NSUserDefaults *u = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ u = [[NSUserDefaults alloc] initWithSuiteName:kFBPrefsDomain] ?: [NSUserDefaults standardUserDefaults]; });
    return u;
}
+ (NSString *)uid {
    NSString *x = [[self d] stringForKey:kFBUserIdKey];
    if ([x length] > 0) return x;
    NSString *raw = [[[NSUUID UUID] UUIDString] stringByReplacingOccurrencesOfString:@"-" withString:@""];
    NSString *g = [NSString stringWithFormat:@"FB-%@", [[raw substringToIndex:8] uppercaseString]];
    [[self d] setObject:g forKey:kFBUserIdKey];
    [[self d] synchronize];
    return g;
}
+ (BOOL)active {
    if (![[self d] boolForKey:kFBUnlockedKey]) return NO;
    NSTimeInterval exp = [[self d] doubleForKey:kFBExpKey];
    if (exp <= 0 || [[NSDate date] timeIntervalSince1970] >= exp) {
        [[self d] setBool:NO forKey:kFBUnlockedKey];
        [[self d] synchronize];
        return NO;
    }
    return YES;
}
+ (NSTimeInterval)expiresAt {
    return [[self d] doubleForKey:kFBExpKey];
}
+ (NSInteger)days {
    if (![self active]) return 0;
    NSTimeInterval diff = [[self d] doubleForKey:kFBExpKey] - [[NSDate date] timeIntervalSince1970];
    return diff <= 0 ? 0 : MAX(1, (NSInteger)ceil(diff / 86400.0));
}
+ (void)revoke {
    [[self d] setBool:NO forKey:kFBUnlockedKey];
    [[self d] removeObjectForKey:kFBExpKey];
    [[self d] synchronize];
}
+ (BOOL)activate:(NSString *)k msg:(NSString **)msg {
    NSTimeInterval exp = 0;
    if (!FBCheckKey(k, [self uid], &exp)) {
        if (msg) *msg = @"Key inválida para este ID o vencida.";
        return NO;
    }
    [[self d] setDouble:exp forKey:kFBExpKey];
