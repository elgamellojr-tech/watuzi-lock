#import <UIKit/UIKit.h>
#import <CommonCrypto/CommonCrypto.h>

static NSString *const kFBPrefsDomain       = @"com.fogonboss.idkey.prefs";
static NSString *const kFBUserIdKey         = @"fb_user_unique_id";
static NSString *const kFBActivatedKey      = @"fb_activated_key";
static NSString *const kFBExpiresAtKey      = @"fb_expires_timestamp";
static NSString *const kFBUnlockedKey       = @"fb_unlocked_state";

// Secreto privado configurado como NSTA
static NSString *const kFBSecretKey         = @"NSTA";

// PIN de administrador (solo tú) para gestionar/revocar en el dispositivo
static NSString *const kFBAdminPin          = @"9090";

// Opcional: si usas un servidor propio para validar y registrar el ID/key
static NSString *const kFBVerifyEndpoint    = @"";

static const NSTimeInterval kFBMonthSeconds = 30.0 * 24.0 * 60.0 * 60.0;

#pragma mark - Utilidades Criptográficas y Generador de Key por ID

static NSString *FBHexStringFromData(NSData *data) {
    const unsigned char *bytes = (const unsigned char *)[data bytes];
    NSUInteger len = [data length];
    NSMutableString *hex = [NSMutableString stringWithCapacity:len * 2];
    for (NSUInteger i = 0; i < len; i++) {
        [hex appendFormat:@"%02x", bytes[i]];
    }
    return [hex uppercaseString];
}

// Genera una key vinculada a un userId y a un timestamp de expiración (en segundos epoch)
// Formato de key: FB-<EXP_HEX>-<HMAC_8_CHARS>
static NSString *FBGenerateKeyForUserId(NSString *userId, NSTimeInterval expiresAt) {
    NSString *cleanId = [[userId uppercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    long long expInt = (long long)floor(expiresAt);
    NSString *expHex = [NSString stringWithFormat:@"%llX", expInt];
    NSString *message = [NSString stringWithFormat:@"%@|%lld", cleanId, expInt];

    NSData *keyData = [kFBSecretKey dataUsingEncoding:NSUTF8StringEncoding];
    NSData *msgData = [message dataUsingEncoding:NSUTF8StringEncoding];

    unsigned char hmac[CC_SHA256_DIGEST_LENGTH];
    CCHmac(kCCHmacAlgSHA256,
           [keyData bytes], (size_t)[keyData length],
           [msgData bytes], (size_t)[msgData length],
           hmac);

    NSData *hmacData = [NSData dataWithBytes:hmac length:CC_SHA256_DIGEST_LENGTH];
    NSString *sigShort = [[FBHexStringFromData(hmacData) substringToIndex:8] copy];

    return [NSString stringWithFormat:@"FB-%@-%@", expHex, sigShort];
}

static BOOL FBValidateKeyForUserId(NSString *keyString, NSString *userId, NSTimeInterval *outExpiresAt) {
    if (!keyString || !userId) return NO;
    NSString *trimmed = [[keyString uppercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSArray<NSString *> *parts = [trimmed componentsSeparatedByString:@"-"];
    if ([parts count] != 3 || ![parts[0] isEqualToString:@"FB"]) {
        return NO;
    }

    NSScanner *scanner = [NSScanner scannerWithString:parts[1]];
    unsigned long long expVal = 0;
    if (![scanner scanHexLongLong:&expVal] || expVal == 0) {
        return NO;
    }

    NSTimeInterval expInterval = (NSTimeInterval)expVal;
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    if (now >= expInterval) {
        return NO;
    }

    if (expInterval > now + (31.0 * 24.0 * 60.0 * 60.0)) {
        return NO;
    }

    NSString *expectedKey = FBGenerateKeyForUserId(userId, expInterval);
    if (![trimmed isEqualToString:expectedKey]) {
        return NO;
    }

    if (outExpiresAt) {
        *outExpiresAt = expInterval;
    }
    return YES;
}

#pragma mark - Gestor de Licencia por ID

@interface FogongIdLicenseStore : NSObject
+ (NSUserDefaults *)prefs;
+ (NSString *)userId;
+ (BOOL)isLicenseActive;
+ (NSInteger)remainingDays;
+ (void)activateKey:(NSString *)key completion:(void (^)(BOOL ok, NSString *msg))completion;
+ (void)revokeAccess;
@end

@implementation FogongIdLicenseStore

+ (NSUserDefaults *)prefs {
    static NSUserDefaults *defaults = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        defaults = [[NSUserDefaults alloc] initWithSuiteName:kFBPrefsDomain];
        if (!defaults) {
            defaults = [NSUserDefaults standardUserDefaults];
        }
    });
    return defaults;
}

+ (NSString *)userId {
    NSString *existing = [[self prefs] stringForKey:kFBUserIdKey];
    if ([existing length] > 0) {
        return existing;
    }

    NSString *raw = [[[NSUUID UUID] UUIDString] stringByReplacingOccurrencesOfString:@"-" withString:@""];
    NSString *shortCode = [raw substringToIndex:8];
    NSString *generatedId = [NSString stringWithFormat:@"FB-%@", [shortCode uppercaseString]];

    [[self prefs] setObject:generatedId forKey:kFBUserIdKey];
    [[self prefs] synchronize];
    return generatedId;
}

+ (BOOL)isLicenseActive {
    if (![[self prefs] boolForKey:kFBUnlockedKey]) {
        return NO;
    }
    NSTimeInterval exp = [[self prefs] doubleForKey:kFBExpiresAtKey];
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    if (exp <= 0 || now >= exp) {
        [[self prefs] setBool:NO forKey:kFBUnlockedKey];
        [[self prefs] synchronize];
        return NO;
    }
    return YES;
}

+ (NSInteger)remainingDays {
    if (![self isLicenseActive]) return 0;
    NSTimeInterval exp = [[self prefs] doubleForKey:kFBExpiresAtKey];
    NSTimeInterval diff = exp - [[NSDate date] timeIntervalSince1970];
    if (diff <= 0) return 0;
    return MAX(1, (NSInteger)ceil(diff / (24.0 * 60.0 * 60.0)));
}

+ (void)revokeAccess {
    [[self prefs] setBool:NO forKey:kFBUnlockedKey];
    [[self prefs] removeObjectForKey:kFBActivatedKey];
    [[self prefs] removeObjectForKey:kFBExpiresAtKey];
    [[self prefs] synchronize];
}

+ (void)activateKey:(NSString *)key completion:(void (^)(BOOL ok, NSString *msg))completion {
    NSString *uid = [self userId];
    NSString *cleanKey = [[key uppercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];

    if ([cleanKey length] == 0) {
        if (completion) completion(NO, @"Escribe la key asignada a tu ID.");
        return;
    }

    NSTimeInterval verifiedExp = 0;
    BOOL cryptoOk = FBValidateKeyForUserId(cleanKey, uid, &verifiedExp);

    if (!cryptoOk) {
        if (completion) completion(NO, @"Key inválida para este ID o vencida.");
        return;
    }

    if ([kFBVerifyEndpoint length] > 0) {
        NSURL *url = [NSURL URLWithString:kFBVerifyEndpoint];
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
        [req setHTTPMethod:@"POST"];
        [req setTimeoutInterval:10.0];
        [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];

        NSString *bundleId = [[NSBundle mainBundle] bundleIdentifier] ?: @"";
        NSDictionary *body = @{
            @"user_id": uid,
            @"key": cleanKey,
            @"bundle_id": bundleId,
            @"expires_at": @((long long)verifiedExp)
        };
        [req setHTTPBody:[NSJSONSerialization dataWithJSONObject:body options:0 error:nil]];

        NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:req
                                                                     completionHandler:^(NSData *data, NSURLResponse *resp, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (error || !data) {
                    if (completion) completion(NO, @"No se pudo verificar con el servidor.");
                    return;
                }
                NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                BOOL allowed = [json[@"valid"] boolValue];
                NSString *serverMsg = [json[@"message"] isKindOfClass:[NSString class]]
                    ? json[@"message"]
                    : (allowed ? @"Key activada por 30 días." : @"Key rechazada por el servidor.");

                if (allowed) {
                    [[self prefs] setObject:cleanKey forKey:kFBActivatedKey];
                    [[self prefs] setDouble:verifiedExp forKey:kFBExpiresAtKey];
                    [[self prefs] setBool:YES forKey:kFBUnlockedKey];
                    [[self prefs] synchronize];
                    if (completion) completion(YES, serverMsg);
                } else {
                    if (completion) completion(NO, serverMsg);
                }
            });
        }];
        [task resume];
        return;
    }

    [[self prefs] setObject:cleanKey forKey:kFBActivatedKey];
    [[self prefs] setDouble:verifiedExp forKey:kFBExpiresAtKey];
    [[self prefs] setBool:YES forKey:kFBUnlockedKey];
    [[self prefs] synchronize];

    NSInteger days = [self remainingDays];
    if (completion) {
        completion(YES, [NSString stringWithFormat:@"Activada para tu ID (%ld días restantes).", (long)days]);
    }
}

@end

#pragma mark - Pantalla "FOGON  BOSS" con ID y Opciones de Key

@interface FogonBossIdLockVC : UIViewController <UITextFieldDelegate>
@property (nonatomic, strong) UILabel *idValueLabel;
@property (nonatomic, strong) UILabel *daysInfoLabel;
@property (nonatomic, strong) UITextField *keyInput;
@property (nonatomic, strong) UIButton *activateBtn;
@property (nonatomic, strong) UIButton *copyUserIdBtn;
@property (nonatomic, strong) UIButton *pasteKeyBtn;
@property (nonatomic, strong) UIButton *adminBtn;
@property (nonatomic, strong) UILabel *statusLabel;
@end

@implementation FogonBossIdLockVC

- (void)viewDidLoad {
    [super viewDidLoad];
    if
