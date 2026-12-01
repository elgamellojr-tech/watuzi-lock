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
    [[self d] setBool:YES forKey:kFBUnlockedKey];
    [[self d] synchronize];
    if (msg) *msg = [NSString stringWithFormat:@"Activada (%ld días restantes).", (long)[self days]];
    return YES;
}
@end

@interface FBLockVC : UIViewController <UITextFieldDelegate>
@property (nonatomic, strong) UIView *box;
@property (nonatomic, strong) UILabel *idLbl;
@property (nonatomic, strong) UILabel *daysLbl;
@property (nonatomic, strong) UITextField *tfKey;
@property (nonatomic, strong) UIButton *btnAct;
@property (nonatomic, strong) UIButton *btnCopy;
@property (nonatomic, strong) UIButton *btnPaste;
@property (nonatomic, strong) UIButton *btnAdmin;
@property (nonatomic, strong) UILabel *stLbl;
@end

@implementation FBLockVC
- (void)viewDidLoad {
    [super viewDidLoad];
    if (@available(iOS 13.0, *)) self.modalInPresentation = YES;
    self.view.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.45];

    self.box = [[UIView alloc] init];
    self.box.translatesAutoresizingMaskIntoConstraints = NO;
    self.box.backgroundColor = [UIColor colorWithRed:0.10 green:0.10 blue:0.12 alpha:0.98];
    self.box.layer.cornerRadius = 16;
    self.box.layer.borderWidth = 1.0;
    self.box.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.12].CGColor;
    [self.view addSubview:self.box];

    UILabel *t = [[UILabel alloc] init];
    t.translatesAutoresizingMaskIntoConstraints = NO;
    t.text = @"FOGON  BOSS";
    t.textColor = [UIColor whiteColor];
    t.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBlack];
    t.textAlignment = NSTextAlignmentCenter;
    [self.box addSubview:t];

    self.idLbl = [[UILabel alloc] init];
    self.idLbl.translatesAutoresizingMaskIntoConstraints = NO;
    self.idLbl.text = [NSString stringWithFormat:@"ID: %@", [FBLicense uid]];
    self.idLbl.textColor = [UIColor colorWithRed:0.35 green:0.82 blue:0.45 alpha:1.0];
    self.idLbl.font = [UIFont boldSystemFontOfSize:14];
    self.idLbl.textAlignment = NSTextAlignmentCenter;
    [self.box addSubview:self.idLbl];

    self.daysLbl = [[UILabel alloc] init];
    self.daysLbl.translatesAutoresizingMaskIntoConstraints = NO;
    self.daysLbl.textColor = [UIColor colorWithWhite:0.70 alpha:1.0];
    self.daysLbl.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
    self.daysLbl.textAlignment = NSTextAlignmentCenter;
    [self.box addSubview:self.daysLbl];

    self.tfKey = [[UITextField alloc] init];
    self.tfKey.translatesAutoresizingMaskIntoConstraints = NO;
    self.tfKey.backgroundColor = [UIColor colorWithRed:0.16 green:0.16 blue:0.19 alpha:1.0];
    self.tfKey.textColor = [UIColor whiteColor];
    self.tfKey.font = [UIFont systemFontOfSize:13];
    self.tfKey.attributedPlaceholder = [[NSAttributedString alloc] initWithString:@"Pon tu key aquí" attributes:@{NSForegroundColorAttributeName:[UIColor grayColor]}];
    self.tfKey.layer.cornerRadius = 9;
    self.tfKey.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    self.tfKey.autocorrectionType = UITextAutocorrectionTypeNo;
    self.tfKey.delegate = self;
    self.tfKey.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 10, 1)];
    self.tfKey.leftViewMode = UITextFieldViewModeAlways;
    [self.box addSubview:self.tfKey];

    self.btnAct = [UIButton buttonWithType:UIButtonTypeSystem];
    self.btnAct.translatesAutoresizingMaskIntoConstraints = NO;
    [self.btnAct setTitle:@"Activar (30d)" forState:UIControlStateNormal];
    [self.btnAct setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.btnAct.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    self.btnAct.backgroundColor = [UIColor colorWithRed:0.20 green:0.78 blue:0.35 alpha:1.0];
    self.btnAct.layer.cornerRadius = 9;
    [self.btnAct addTarget:self action:@selector(doAct) forControlEvents:UIControlEventTouchUpInside];
    [self.box addSubview:self.btnAct];

    self.btnCopy = [UIButton buttonWithType:UIButtonTypeSystem];
    self.btnCopy.translatesAutoresizingMaskIntoConstraints = NO;
    [self.btnCopy setTitle:@"ID" forState:UIControlStateNormal];
    [self.btnCopy setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.btnCopy.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    self.btnCopy.backgroundColor = [UIColor colorWithRed:0.20 green:0.20 blue:0.24 alpha:1.0];
    self.btnCopy.layer.cornerRadius = 8;
    [self.btnCopy addTarget:self action:@selector(doCopy) forControlEvents:UIControlEventTouchUpInside];
    [self.box addSubview:self.btnCopy];

    self.btnPaste = [UIButton buttonWithType:UIButtonTypeSystem];
    self.btnPaste.translatesAutoresizingMaskIntoConstraints = NO;
    [self.btnPaste setTitle:@"Pegar" forState:UIControlStateNormal];
    [self.btnPaste setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.btnPaste.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    self.btnPaste.backgroundColor = [UIColor colorWithRed:0.20 green:0.20 blue:0.24 alpha:1.0];
    self.btnPaste.layer.cornerRadius = 8;
    [self.btnPaste addTarget:self action:@selector(doPaste) forControlEvents:UIControlEventTouchUpInside];
    [self.box addSubview:self.btnPaste];

    self.btnAdmin = [UIButton buttonWithType:UIButtonTypeSystem];
    self.btnAdmin.translatesAutoresizingMaskIntoConstraints = NO;
    [self.btnAdmin setTitle:@"Admin" forState:UIControlStateNormal];
    [self.btnAdmin setTitleColor:[UIColor colorWithRed:0.45 green:0.72 blue:1.0 alpha:1.0] forState:UIControlStateNormal];
    self.btnAdmin.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    self.btnAdmin.backgroundColor = [UIColor colorWithRed:0.20 green:0.20 blue:0.24 alpha:1.0];
    self.btnAdmin.layer.cornerRadius = 8;
    [self.btnAdmin addTarget:self action:@selector(doAdmin) forControlEvents:UIControlEventTouchUpInside];
    [self.box addSubview:self.btnAdmin];

    self.stLbl = [[UILabel alloc] init];
    self.stLbl.translatesAutoresizingMaskIntoConstraints = NO;
    self.stLbl.textColor = [UIColor lightGrayColor];
    self.stLbl.font = [UIFont systemFontOfSize:11];
    self.stLbl.textAlignment = NSTextAlignmentCenter;
    self.stLbl.numberOfLines = 0;
    [self.box addSubview:self.stLbl];

    [NSLayoutConstraint activateConstraints:@[
        [self.box.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.box.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [self.box.widthAnchor constraintEqualToConstant:300],

        [t.topAnchor constraintEqualToAnchor:self.box.topAnchor constant:16],
        [t.leadingAnchor constraintEqualToAnchor:self.box.leadingAnchor constant:14],
        [t.trailingAnchor constraintEqualToAnchor:self.box.trailingAnchor constant:-14],

        [self.idLbl.topAnchor constraintEqualToAnchor:t.bottomAnchor constant:6],
        [self.idLbl.leadingAnchor constraintEqualToAnchor:self.box.leadingAnchor constant:14],
        [self.idLbl.trailingAnchor constraintEqualToAnchor:self.box.trailingAnchor constant:-14],

        [self.daysLbl.topAnchor constraintEqualToAnchor:self.idLbl.bottomAnchor constant:3],
        [self.daysLbl.leadingAnchor constraintEqualToAnchor:self.box.leadingAnchor constant:14],
        [self.daysLbl.trailingAnchor constraintEqualToAnchor:self.box.trailingAnchor constant:-14],

        [self.tfKey.topAnchor constraintEqualToAnchor:self.daysLbl.bottomAnchor constant:10],
        [self.tfKey.leadingAnchor constraintEqualToAnchor:self.box.leadingAnchor constant:14],
        [self.tfKey.trailingAnchor constraintEqualToAnchor:self.box.trailingAnchor constant:-14],
        [self.tfKey.heightAnchor constraintEqualToConstant:38],

        [self.btnAct.topAnchor constraintEqualToAnchor:self.tfKey.bottomAnchor constant:10],
        [self.btnAct.leadingAnchor constraintEqualToAnchor:self.box.leadingAnchor constant:14],
        [self.btnAct.trailingAnchor constraintEqualToAnchor:self.box.trailingAnchor constant:-14],
        [self.btnAct.heightAnchor constraintEqualToConstant:38],

        [self.btnCopy.topAnchor constraintEqualToAnchor:self.btnAct.bottomAnchor constant:8],
        [self.btnCopy.leadingAnchor constraintEqualToAnchor:self.box.leadingAnchor constant:14],
        [self.btnCopy.widthAnchor constraintEqualToAnchor:self.btnPaste.widthAnchor],
        [self.btnCopy.heightAnchor constraintEqualToConstant:32],

        [self.btnPaste.topAnchor constraintEqualToAnchor:self.btnAct.bottomAnchor constant:8],
        [self.btnPaste.leadingAnchor constraintEqualToAnchor:self.btnCopy.trailingAnchor constant:8],
        [self.btnPaste.widthAnchor constraintEqualToAnchor:self.btnAdmin.widthAnchor],
        [self.btnPaste.heightAnchor constraintEqualToConstant:32],

        [self.btnAdmin.topAnchor constraintEqualToAnchor:self.btnAct.bottomAnchor constant:8],
        [self.btnAdmin.leadingAnchor constraintEqualToAnchor:self.btnPaste.trailingAnchor constant:8],
        [self.btnAdmin.trailingAnchor constraintEqualToAnchor:self.box.trailingAnchor constant:-14],
        [self.btnAdmin.heightAnchor constraintEqualToConstant:32],

        [self.stLbl.topAnchor constraintEqualToAnchor:self.btnCopy.bottomAnchor constant:8],
        [self.stLbl.leadingAnchor constraintEqualToAnchor:self.box.leadingAnchor constant:14],
        [self.stLbl.trailingAnchor constraintEqualToAnchor:self.box.trailingAnchor constant:-14],
        [self.stLbl.bottomAnchor constraintEqualToAnchor:self.box.bottomAnchor constant:-14]
    ]];
    [self syncDays];
}

- (void)syncDays {
    NSInteger d = [FBLicense days];
    self.daysLbl.text = d > 0 ? [NSString stringWithFormat:@"Activa: %ld días restantes", (long)d] : @"30 días • Ligada a tu ID";
}

- (void)doCopy {
    [UIPasteboard generalPasteboard].string = [FBLicense uid];
    self.stLbl.textColor = [UIColor colorWithRed:0.35 green:0.82 blue:0.45 alpha:1.0];
    self.stLbl.text = @"ID copiado.";
}

- (void)doPaste {
    NSString *c = [[UIPasteboard generalPasteboard].string stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([c length] > 0) {
        self.tfKey.text = c;
        self.stLbl.textColor = [UIColor lightGrayColor];
        self.stLbl.text = @"Key pegada.";
    }
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    [self doAct];
    return YES;
}

- (void)doAct {
    NSString *m = nil;
    BOOL ok = [FBLicense activate:self.tfKey.text msg:&m];
    [self syncDays];
    self.stLbl.textColor = ok ? [UIColor systemGreenColor] : [UIColor systemRedColor];
    self.stLbl.text = m ?: @"";
    if (ok) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self dismissViewControllerAnimated:YES completion:nil];
        });
    }
}

- (void)doAdmin {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Admin • FOGON  BOSS" message:@"Ingresa tu PIN:" preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField * _Nonnull tf) { tf.placeholder = @"PIN"; tf.secureTextEntry = YES; tf.keyboardType = UIKeyboardTypeNumberPad; }];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancelar" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Entrar" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull act) {
        if ([a.textFields.firstObject.text isEqualToString:kFBAdminPin]) {
            UIAlertController *s = [UIAlertController alertControllerWithTitle:@"Generador (30 días)" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
            [s addAction:[UIAlertAction actionWithTitle:@"Key para ESTE ID" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull x) {
                NSString *k = FBGenKey([FBLicense uid], [[NSDate date] timeIntervalSince1970] + kFB30Days);
                [UIPasteboard generalPasteboard].string = k;
                self.tfKey.text = k;
                self.stLbl.textColor = [UIColor systemGreenColor];
                self.stLbl.text = [NSString stringWithFormat:@"Copiada:\n%@", k];
            }]];
            [s addAction:[UIAlertAction actionWithTitle:@"Key para OTRO ID" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull x) {
                UIAlertController *p = [UIAlertController alertControllerWithTitle:@"ID Usuario" message:@"FB-XXXXXXXX" preferredStyle:UIAlertControllerStyleAlert];
                [p addTextFieldWithConfigurationHandler:^(UITextField * _Nonnull tf) { tf.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters; }];
                [p addAction:[UIAlertAction actionWithTitle:@"Cancelar" style:UIAlertActionStyleCancel handler:nil]];
                [p addAction:[UIAlertAction actionWithTitle:@"Generar" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull y) {
                    NSString *tid = p.textFields.firstObject.text;
                    if ([tid length] > 0) {
                        NSString *k = FBGenKey(tid, [[NSDate date] timeIntervalSince1970] + kFB30Days);
                        [UIPasteboard generalPasteboard].string = k;
                        self.stLbl.textColor = [UIColor systemGreenColor];
                        self.stLbl.text = [NSString stringWithFormat:@"Key para %@:\n%@", tid, k];
                    }
                }]];
                [self presentViewController:p animated:YES completion:nil];
            }]];
            [s addAction:[UIAlertAction actionWithTitle:@"Revocar Acceso" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull x) {
                [FBLicense revoke];
                [self syncDays];
                self.stLbl.textColor = [UIColor systemRedColor];
                self.stLbl.text = @"Revocado.";
            }]];
            [s addAction:[UIAlertAction actionWithTitle:@"Cerrar" style:UIAlertActionStyleCancel handler:nil]];
            [self presentViewController:s animated:YES completion:nil];
        } else {
            self.stLbl.textColor = [UIColor systemRedColor];
            self.stLbl.text = @"PIN incorrecto.";
        }
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
@end

static UIViewController *FBTop(void) {
    UIWindow *w = nil;
    if (@available(iOS 13.0, *)) {
        for (UIScene *sc in [[UIApplication sharedApplication] connectedScenes]) {
            if ([sc isKindOfClass:[UIWindowScene class]] && sc.activationState == UISceneActivationStateForegroundActive) {
                for (UIWindow *win in [(UIWindowScene *)sc windows]) if ([win isKeyWindow]) { w = win; break; }
                if (!w) w = [[(UIWindowScene *)sc windows] firstObject];
                break;
            }
        }
    }
    if (!w) {
        #pragma clang diagnostic push
        #pragma clang diagnostic ignored "-Wdeprecated-declarations"
        w = [[UIApplication sharedApplication] keyWindow] ?: [[[UIApplication sharedApplication] windows] firstObject];
        #pragma clang diagnostic pop
    }
    UIViewController *top = [w rootViewController];
    while ([top presentedViewController]) top = [top presentedViewController];
    return top;
}

static void FBShowLock(void) {
    if ([FBLicense active]) return;
    UIViewController *top = FBTop();
    if (!top || [top isKindOfClass:[FBLockVC class]]) return;
    FBLockVC *vc = [[FBLockVC alloc] init];
    [vc setModalPresentationStyle:UIModalPresentationOverCurrentContext];
    [top presentViewController:vc animated:NO completion:nil];
}

__attribute__((constructor))
static void FBInit(void) {
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification * _Nonnull note) {
        FBShowLock();
    }];
}
