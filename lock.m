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
@property (nonatomic, strong) UIButton *copyUserIdBtn __attribute__((objc_method_family(none)));
@property (nonatomic, strong) UIButton *pasteKeyBtn;
@property (nonatomic, strong) UIButton *adminBtn;
@property (nonatomic, strong) UILabel *statusLabel;
@end

@implementation FogonBossIdLockVC

- (void)viewDidLoad {
    [super viewDidLoad];
    if (@available(iOS 13.0, *)) {
        self.modalInPresentation = YES;
    }
    self.view.backgroundColor = [UIColor colorWithRed:0.08 green:0.08 blue:0.09 alpha:1.0];

    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    titleLabel.text = @"FOGON  BOSS";
    titleLabel.textColor = [UIColor whiteColor];
    titleLabel.font = [UIFont systemFontOfSize:34 weight:UIFontWeightBlack];
    titleLabel.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:titleLabel];

    UIView *idCard = [[UIView alloc] init];
    idCard.translatesAutoresizingMaskIntoConstraints = NO;
    idCard.backgroundColor = [UIColor colorWithRed:0.13 green:0.13 blue:0.15 alpha:1.0];
    idCard.layer.cornerRadius = 14;
    idCard.layer.borderWidth = 1.0;
    idCard.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.09].CGColor;
    [self.view addSubview:idCard];

    UILabel *idCaption = [[UILabel alloc] init];
    idCaption.translatesAutoresizingMaskIntoConstraints = NO;
    idCaption.text = @"TU ID";
    idCaption.textColor = [UIColor colorWithWhite:0.55 alpha:1.0];
    idCaption.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold];
    idCaption.textAlignment = NSTextAlignmentCenter;
    [idCard addSubview:idCaption];

    self.idValueLabel = [[UILabel alloc] init];
    self.idValueLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.idValueLabel.text = [FogongIdLicenseStore userId];
    self.idValueLabel.textColor = [UIColor colorWithRed:0.35 green:0.82 blue:0.45 alpha:1.0];
    if (@available(iOS 13.0, *)) {
        self.idValueLabel.font = [UIFont monospacedSystemFontOfSize:20 weight:UIFontWeightBold];
    } else {
        self.idValueLabel.font = [UIFont boldSystemFontOfSize:20];
    }
    self.idValueLabel.textAlignment = NSTextAlignmentCenter;
    [idCard addSubview:self.idValueLabel];

    self.copyUserIdBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.copyUserIdBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [self.copyUserIdBtn setTitle:@"Copiar ID" forState:UIControlStateNormal];
    [self.copyUserIdBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.copyUserIdBtn.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    self.copyUserIdBtn.backgroundColor = [UIColor colorWithRed:0.20 green:0.20 blue:0.24 alpha:1.0];
    self.copyUserIdBtn.layer.cornerRadius = 8;
    [self.copyUserIdBtn addTarget:self action:@selector(copyIdTapped) forControlEvents:UIControlEventTouchUpInside];
    [idCard addSubview:self.copyUserIdBtn];

    self.daysInfoLabel = [[UILabel alloc] init];
    self.daysInfoLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.daysInfoLabel.textColor = [UIColor colorWithWhite:0.70 alpha:1.0];
    self.daysInfoLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    self.daysInfoLabel.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:self.daysInfoLabel];

    self.keyInput = [[UITextField alloc] init];
    self.keyInput.translatesAutoresizingMaskIntoConstraints = NO;
    self.keyInput.backgroundColor = [UIColor colorWithRed:0.14 green:0.14 blue:0.16 alpha:1.0];
    self.keyInput.textColor = [UIColor whiteColor];
    self.keyInput.attributedPlaceholder = [[NSAttributedString alloc] initWithString:@"Pon tu key aquí"
                                                                      attributes:@{NSForegroundColorAttributeName: [UIColor colorWithWhite:0.45 alpha:1.0]}];
    self.keyInput.layer.cornerRadius = 12;
    self.keyInput.layer.borderWidth = 1.0;
    self.keyInput.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.10].CGColor;
    self.keyInput.autocorrectionType = UITextAutocorrectionTypeNo;
    self.keyInput.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    self.keyInput.returnKeyType = UIReturnKeyDone;
    self.keyInput.delegate = self;

    UIView *leftPad = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 14, 1)];
    self.keyInput.leftView = leftPad;
    self.keyInput.leftViewMode = UITextFieldViewModeAlways;
    [self.view addSubview:self.keyInput];

    self.activateBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.activateBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [self.activateBtn setTitle:@"Activar Key (30 días)" forState:UIControlStateNormal];
    [self.activateBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.activateBtn.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBold];
    self.activateBtn.backgroundColor = [UIColor colorWithRed:0.20 green:0.78 blue:0.35 alpha:1.0];
    self.activateBtn.layer.cornerRadius = 12;
    [self.activateBtn addTarget:self action:@selector(activateKeyTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.activateBtn];

    UIStackView *actionsRow = [[UIStackView alloc] init];
    actionsRow.translatesAutoresizingMaskIntoConstraints = NO;
    actionsRow.axis = UILayoutConstraintAxisHorizontal;
    actionsRow.distribution = UIStackViewDistributionFillEqually;
    actionsRow.spacing = 12;
    [self.view addSubview:actionsRow];

    self.pasteKeyBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.pasteKeyBtn setTitle:@"Pegar Key" forState:UIControlStateNormal];
    [self.pasteKeyBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.pasteKeyBtn.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    self.pasteKeyBtn.backgroundColor = [UIColor colorWithRed:0.16 green:0.16 blue:0.19 alpha:1.0];
    self.pasteKeyBtn.layer.cornerRadius = 12;
    [self.pasteKeyBtn addTarget:self action:@selector(pasteKeyTapped) forControlEvents:UIControlEventTouchUpInside];

    self.adminBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.adminBtn setTitle:@"Admin" forState:UIControlStateNormal];
    [self.adminBtn setTitleColor:[UIColor colorWithRed:0.45 green:0.72 blue:1.0 alpha:1.0] forState:UIControlStateNormal];
    self.adminBtn.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    self.adminBtn.backgroundColor = [UIColor colorWithRed:0.16 green:0.16 blue:0.19 alpha:1.0];
    self.adminBtn.layer.cornerRadius = 12;
    [self.adminBtn addTarget:self action:@selector(adminTapped) forControlEvents:UIControlEventTouchUpInside];

    [actionsRow addArrangedSubview:self.pasteKeyBtn];
    [actionsRow addArrangedSubview:self.adminBtn];

    self.statusLabel = [[UILabel alloc] init];
    self.statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.statusLabel.text = @"";
    self.statusLabel.textColor = [UIColor lightGrayColor];
    self.statusLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    self.statusLabel.numberOfLines = 0;
    [self.view addSubview:self.statusLabel];

    [NSLayoutConstraint activateConstraints:@[
        [titleLabel.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:54],
        [titleLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:24],
        [titleLabel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-24],

        [idCard.topAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:22],
        [idCard.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:24],
        [idCard.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-24],
        [idCard.heightAnchor constraintEqualToConstant:104],

        [idCaption.topAnchor constraintEqualToAnchor:idCard.topAnchor constant:10],
        [idCaption.centerXAnchor constraintEqualToAnchor:idCard.centerXAnchor],

        [self.idValueLabel.topAnchor constraintEqualToAnchor:idCaption.bottomAnchor constant:4],
        [self.idValueLabel.centerXAnchor constraintEqualToAnchor:idCard.centerXAnchor],

        [self.copyUserIdBtn.topAnchor constraintEqualToAnchor:self.idValueLabel.bottomAnchor constant:8],
        [self.copyUserIdBtn.centerXAnchor constraintEqualToAnchor:idCard.centerXAnchor],
        [self.copyUserIdBtn.widthAnchor constraintEqualToConstant:110],
        [self.copyUserIdBtn.heightAnchor constraintEqualToConstant:28],

        [self.daysInfoLabel.topAnchor constraintEqualToAnchor:idCard.bottomAnchor constant:12],
        [self.daysInfoLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:24],
        [self.daysInfoLabel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-24],

        [self.keyInput.topAnchor constraintEqualToAnchor:self.daysInfoLabel.bottomAnchor constant:14],
        [self.keyInput.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:24],
        [self.keyInput.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-24],
        [self.keyInput.heightAnchor constraintEqualToConstant:48],

        [self.activateBtn.topAnchor constraintEqualToAnchor:self.keyInput.bottomAnchor constant:14],
        [self.activateBtn.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:24],
        [self.activateBtn.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-24],
        [self.activateBtn.heightAnchor constraintEqualToConstant:48],

        [actionsRow.topAnchor constraintEqualToAnchor:self.activateBtn.bottomAnchor constant:12],
        [actionsRow.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:24],
        [actionsRow.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-24],
        [actionsRow.heightAnchor constraintEqualToConstant:44],

        [self.statusLabel.topAnchor constraintEqualToAnchor:actionsRow.bottomAnchor constant:14],
        [self.statusLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:24],
        [self.statusLabel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-24]
    ]];

    [self updateDaysLabel];
}

- (void)updateDaysLabel {
    NSInteger left = [FogongIdLicenseStore remainingDays];
    if (left > 0) {
        self.daysInfoLabel.text = [NSString stringWithFormat:@"Vigencia activa: %ld días restantes (1 mes)", (long)left];
    } else {
        self.daysInfoLabel.text = @"Duración al activar: 30 días (1 mes) • Ligada a tu ID";
    }
}

- (void)copyIdTapped {
    [UIPasteboard generalPasteboard].string = [FogongIdLicenseStore userId];
    self.statusLabel.textColor = [UIColor colorWithRed:0.35 green:0.82 blue:0.45 alpha:1.0];
    self.statusLabel.text = @"Tu ID fue copiado al portapapeles.";
}

- (void)pasteKeyTapped {
    NSString *clip = [UIPasteboard generalPasteboard].string ?: @"";
    if ([clip length] > 0) {
        self.keyInput.text = [clip stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        self.statusLabel.textColor = [UIColor lightGrayColor];
        self.statusLabel.text = @"Key pegada.";
    } else {
        self.statusLabel.textColor = [UIColor systemRedColor];
        self.statusLabel.text = @"Portapapeles vacío.";
    }
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    [self activateKeyTapped];
    return YES;
}

- (void)activateKeyTapped {
    NSString *typed = self.keyInput.text ?: @"";
    self.activateBtn.enabled = NO;
    self.statusLabel.textColor = [UIColor lightGrayColor];
    self.statusLabel.text = @"Verificando key para tu ID...";

    FogongIdLicenseVC_SafeActivate(self, typed);
}

static void FogongIdLicenseVC_SafeActivate(FogongBossIdLockVC *vc, NSString *typed) {
    [FogongIdLicenseStore activateKey:typed completion:^(BOOL ok, NSString *msg) {
        dispatch_async(dispatch_get_main_queue(), ^{
            vc.activateBtn.enabled = YES;
            [vc updateDaysLabel];

            if (ok) {
                vc.statusLabel.textColor = [UIColor systemGreenColor];
                vc.statusLabel.text = msg;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    [vc dismissViewControllerAnimated:YES completion:nil];
                });
            } else {
                vc.statusLabel.textColor = [UIColor systemRedColor];
                vc.statusLabel.text = msg;
            }
        });
    }];
}

- (void)adminTapped {
    UIAlertController *pinAlert = [UIAlertController alertControllerWithTitle:@"Admin • FOGON  BOSS"
                                                                    message:@"Ingresa tu PIN para generar o revocar keys:"
                                                             preferredStyle:UIAlertControllerStyleAlert];
    [pinAlert addTextFieldWithConfigurationHandler:^(UITextField * _Nonnull tf) {
        tf.placeholder = @"PIN";
        tf.secureTextEntry = YES;
        tf.keyboardType = UIKeyboardTypeNumberPad;
    }];

    [pinAlert addAction:[UIAlertAction actionWithTitle:@"Cancelar" style:UIAlertActionStyleCancel handler:nil]];
    [pinAlert addAction:[UIAlertAction actionWithTitle:@"Entrar" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        NSString *pin = pinAlert.textFields.firstObject.text ?: @"";
        if ([pin isEqualToString:kFBAdminPin]) {
            [self presentAdminGenerator];
        } else {
            self.statusLabel.textColor = [UIColor systemRedColor];
            self.statusLabel.text = @"PIN incorrecto.";
        }
    }]];

    [self presentViewController:pinAlert animated:YES completion:nil];
}

- (void)presentAdminGenerator {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Generador por ID (30 días)"
                                                                 message:@"Genera una key válida SOLO para el ID indicado:"
                                                          preferredStyle:UIAlertControllerStyleActionSheet];

    [sheet addAction:[UIAlertAction actionWithTitle:@"Generar Key para ESTE ID (30 días)" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        NSTimeInterval exp = [[NSDate date] timeIntervalSince1970] + kFBMonthSeconds;
        NSString *key = FBGenerateKeyForUserId([FogongIdLicenseStore userId], exp);
        [UIPasteboard generalPasteboard].string = key;
        self.keyInput.text = key;
        self.statusLabel.textColor = [UIColor colorWithRed:0.35 green:0.82 blue:0.45 alpha:1.0];
        self.statusLabel.text = [NSString stringWithFormat:@"Key generada y copiada:\n%@", key];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"Generar Key para OTRO ID (30 días)" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        UIAlertController *idPrompt = [UIAlertController alertControllerWithTitle:@"ID del Usuario"
                                                                        message:@"Pega o escribe el ID (ej: FB-8K3M9P2Q):"
                                                                 preferredStyle:UIAlertControllerStyleAlert];
        [idPrompt addTextFieldWithConfigurationHandler:^(UITextField * _Nonnull tf) {
            tf.placeholder = @"FB-XXXXXXXX";
            tf.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
        }];
        [idPrompt addAction:[UIAlertAction actionWithTitle:@"Cancelar" style:UIAlertActionStyleCancel handler:nil]];
        [idPrompt addAction:[UIAlertAction actionWithTitle:@"Generar" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull act) {
            NSString *targetId = idPrompt.textFields.firstObject.text ?: @"";
            if ([targetId length] > 0) {
                NSTimeInterval exp = [[NSDate date] timeIntervalSince1970] + kFBMonthSeconds;
                NSString *key = FBGenerateKeyForUserId(targetId, exp);
                [UIPasteboard generalPasteboard].string = key;
                self.statusLabel.textColor = [UIColor colorWithRed:0.35 green:0.82 blue:0.45 alpha:1.0];
                self.statusLabel.text = [NSString stringWithFormat:@"Key para %@ copiada:\n%@", targetId, key];
            }
        }]];
        [self presentViewController:idPrompt animated:YES completion:nil];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"Revocar Acceso Actual" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
        [FogongIdLicenseStore revokeAccess];
        [self updateDaysLabel];
        self.statusLabel.textColor = [UIColor systemRedColor];
        self.statusLabel.text = @"Acceso revocado.";
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"Cerrar" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:sheet animated:YES completion:nil];
}

@end

#pragma mark - Activación al Abrir la App

static UIViewController *FBTopVC(void) {
    UIWindow *win = nil;
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in [[UIApplication sharedApplication] connectedScenes]) {
            if ([scene isKindOfClass:[UIWindowScene class]] && scene.activationState == UISceneActivationStateForegroundActive) {
                UIWindowScene *ws = (UIWindowScene *)scene;
                for (UIWindow *w in [ws windows]) {
                    if ([w isKeyWindow]) {
                        win = w;
                        break;
                    }
                }
                if (!win) {
                    win = [[ws windows] firstObject];
                }
                break;
            }
        }
    }
    if (!win) {
        #pragma clang diagnostic push
        #pragma clang diagnostic ignored "-Wdeprecated-declarations"
        win = [[UIApplication sharedApplication] keyWindow];
        if (!win) {
            win = [[[UIApplication sharedApplication] windows] firstObject];
        }
        #pragma clang diagnostic pop
    }
    UIViewController *top = [win rootViewController];
    while ([top presentedViewController]) {
        top = [top presentedViewController];
    }
    return top;
}

static void PresentFogonBossIfLocked(void) {
    if ([FogongIdLicenseStore isLicenseActive]) return;
    UIViewController *top = FBTopVC();
    if (!top || [top isKindOfClass:[FogonBossIdLockVC class]]) return;

    FogonBossIdLockVC *vc = [[FogonBossIdLockVC alloc] init];
    [vc setModalPresentationStyle:UIModalPresentationFullScreen];
    [top presentViewController:vc animated:NO completion:nil];
}

__attribute__((constructor))
static void FogonBossIdInit(void) {
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification * _Nonnull note) {
        PresentFogonBossIfLocked();
    }];
}
