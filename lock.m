#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static NSString *const kPatchDefaultsDomain = @"com.custom.lockpatches.prefs";

@interface PatchItem : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *key;
@property (nonatomic, copy) NSString *subtitle;
+ (instancetype)itemWithTitle:(NSString *)title key:(NSString *)key subtitle:(NSString *)subtitle;
@end

@implementation PatchItem
+ (instancetype)itemWithTitle:(NSString *)title key:(NSString *)key subtitle:(NSString *)subtitle {
    PatchItem *item = [[PatchItem alloc] init];
    item.title = title;
    item.key = key;
    item.subtitle = subtitle;
    return item;
}
@end

@interface PatchStore : NSObject
+ (NSUserDefaults *)prefs;
+ (BOOL)isEnabled:(NSString *)key;
+ (void)setEnabled:(BOOL)enabled forKey:(NSString *)key;
+ (NSArray<PatchItem *> *)allPatches;
@end

@implementation PatchStore

+ (NSUserDefaults *)prefs {
    static NSUserDefaults *defaults;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        defaults = [[NSUserDefaults alloc] initWithSuiteName:kPatchDefaultsDomain] ?: [NSUserDefaults standardUserDefaults];
    });
    return defaults;
}

+ (BOOL)isEnabled:(NSString *)key {
    return [[self prefs] boolForKey:key];
}

+ (void)setEnabled:(BOOL)enabled forKey:(NSString *)key {
    [[self prefs] setBool:enabled forKey:key];
    [[self prefs] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"LockPatchDidChangeNotification"
                                                        object:nil
                                                      userInfo:@{@"key": key, @"enabled": @(enabled)}];
}

+ (NSArray<PatchItem *> *)allPatches {
    return @[
        [PatchItem itemWithTitle:@"TEXT BOOM" key:@"patch_text_boom" subtitle:@"Filtro / límite de carga de texto masivo"],
        [PatchItem itemWithTitle:@"QUOTED WAK1NG" key:@"patch_quoted_waking" subtitle:@"Control de citas anidadas profundas"],
        [PatchItem itemWithTitle:@"CREATION GRUPO OFF" key:@"patch_group_create_off" subtitle:@"Bloqueo local de creación de grupos"],
        [PatchItem itemWithTitle:@"GRUPO SUSPEND (VISUAL)" key:@"patch_group_suspend_visual" subtitle:@"Indicador visual de estado suspendido"],
        [PatchItem itemWithTitle:@"ANTICRASH ESTADO" key:@"patch_anticrash_status" subtitle:@"Saneamiento de cadenas en estados"],
        [PatchItem itemWithTitle:@"ANTI-MENSAJES (GHOST)" key:@"patch_anti_ghost" subtitle:@"Detección de mensajes sin remitente/payload"],
        [PatchItem itemWithTitle:@"INMUNE V1 (TRABA BOT)" key:@"patch_immune_v1" subtitle:@"Protección contra payloads repetitivos"],
        [PatchItem itemWithTitle:@"ANTI-VERSION 1 (ACTIVAR)" key:@"patch_antiversion_1" subtitle:@"Bloqueo de avisos de versión obsoleta"],
        [PatchItem itemWithTitle:@"ANTI-VERSION 2 (ACTIVAR)" key:@"patch_antiversion_2" subtitle:@"Bypass secundario de verificación de build"],
        [PatchItem itemWithTitle:@"MENSAJES FANTASMA" key:@"patch_ghost_messages" subtitle:@"Ocultar / marcar mensajes especiales"],
        [PatchItem itemWithTitle:@"IMMUNE DOCUMENT" key:@"patch_immune_doc" subtitle:@"Validación de tamaño/MIME en documentos"],
        [PatchItem itemWithTitle:@"77 SUPICIOUS LINK" key:@"patch_suspicious_link" subtitle:@"Alerta ante enlaces sospechosos o acortados"],
        [PatchItem itemWithTitle:@"SCREENSHOT FOTO (1VEZ)" key:@"patch_screenshot_1vez" subtitle:@"Alerta al detectar captura de pantalla"],
        [PatchItem itemWithTitle:@"IMMUNE VIDEO CRASH" key:@"patch_immune_video" subtitle:@"Validación de metadatos de video"]
    ];
}

@end

#pragma mark - Controlador Principal del Menú

@interface LockMenuViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIView *infoContainer;
@property (nonatomic, strong) UIStackView *tabBarStack;
@property (nonatomic, strong) UIButton *patchesTabBtn;
@property (nonatomic, strong) UIButton *configTabBtn;
@property (nonatomic, strong) UIButton *profileTabBtn;
@property (nonatomic, assign) NSInteger selectedTab;
@property (nonatomic, strong) NSArray<PatchItem *> *patches;
@end

@implementation LockMenuViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.patches = [PatchStore allPatches];
    self.selectedTab = 0;

    UIColor *bgDark = [UIColor colorWithRed:0.08 green:0.08 blue:0.09 alpha:0.98];
    UIColor *cardDark = [UIColor colorWithRed:0.13 green:0.13 blue:0.14 alpha:1.0];
    self.view.backgroundColor = bgDark;

    // Barra superior ("OK", icono central, "+")
    UIView *topBar = [[UIView alloc] init];
    topBar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:topBar];

    UIButton *okBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    okBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [okBtn setTitle:@"OK" forState:UIControlStateNormal];
    okBtn.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightMedium];
    [okBtn setTitleColor:[UIColor colorWithRed:0.35 green:0.65 blue:1.0 alpha:1.0] forState:UIControlStateNormal];
    [okBtn addTarget:self action:@selector(dismissMenu) forControlEvents:UIControlEventTouchUpInside];
    [topBar addSubview:okBtn];

    UIImageView *centerIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"scope"]];
    centerIcon.translatesAutoresizingMaskIntoConstraints = NO;
    centerIcon.tintColor = [UIColor lightGrayColor];
    [topBar addSubview:centerIcon];

    UIButton *addBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    addBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [addBtn setImage:[UIImage systemImageNamed:@"plus"] forState:UIControlStateNormal];
    addBtn.tintColor = [UIColor colorWithRed:0.35 green:0.65 blue:1.0 alpha:1.0];
    [addBtn addTarget:self action:@selector(resetAllPatches) forControlEvents:UIControlEventTouchUpInside];
    [topBar addSubview:addBtn];

    // Título grande "Patches"
    UILabel *headerTitle = [[UILabel alloc] init];
    headerTitle.translatesAutoresizingMaskIntoConstraints = NO;
    headerTitle.text = @"Patches";
    headerTitle.font = [UIFont systemFontOfSize:34 weight:UIFontWeightBold];
    headerTitle.textColor = [UIColor whiteColor];
    [self.view addSubview:headerTitle];

    // Tabla de patches
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.separatorColor = [UIColor colorWithWhite:1.0 alpha:0.08];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = 58.0;
    [self.view addSubview:self.tableView];

    // Contenedor secundario para Configuraciones / Perfil
    self.infoContainer = [[UIView alloc] init];
    self.infoContainer.translatesAutoresizingMaskIntoConstraints = NO;
    self.infoContainer.hidden = YES;
    [self.view addSubview:self.infoContainer];

    // Tab bar inferior (Patches / Configuraciones / Perfil)
    self.tabBarStack = [[UIStackView alloc] init];
    self.tabBarStack.translatesAutoresizingMaskIntoConstraints = NO;
    self.tabBarStack.axis = UILayoutConstraintAxisHorizontal;
    self.tabBarStack.distribution = UIStackViewDistributionFillEqually;
    self.tabBarStack.backgroundColor = cardDark;
    self.tabBarStack.layer.cornerRadius = 18;
    self.tabBarStack.layer.masksToBounds = YES;
    [self.view addSubview:self.tabBarStack];

    self.patchesTabBtn = [self makeTabButtonWithTitle:@"Patches" systemImage:@"wrench.and.screwdriver" tag:0];
    self.configTabBtn  = [self makeTabButtonWithTitle:@"Configuraciones" systemImage:@"gearshape" tag:1];
    self.profileTabBtn = [self makeTabButtonWithTitle:@"Perfil" systemImage:@"person.crop.circle" tag:2];

    [self.tabBarStack addArrangedSubview:self.patchesTabBtn];
    [self.tabBarStack addArrangedSubview:self.configTabBtn];
    [self.tabBarStack addArrangedSubview:self.profileTabBtn];

    [NSLayoutConstraint activateConstraints:@[
        [topBar.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:8],
        [topBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [topBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        [topBar.heightAnchor constraintEqualToConstant:36],

        [okBtn.leadingAnchor constraintEqualToAnchor:topBar.leadingAnchor],
        [okBtn.centerYAnchor constraintEqualToAnchor:topBar.centerYAnchor],

        [centerIcon.centerXAnchor constraintEqualToAnchor:topBar.centerXAnchor],
        [centerIcon.centerYAnchor constraintEqualToAnchor:topBar.centerYAnchor],
        [centerIcon.widthAnchor constraintEqualToConstant:22],
        [centerIcon.heightAnchor constraintEqualToConstant:22],

        [addBtn.trailingAnchor constraintEqualToAnchor:topBar.trailingAnchor],
        [addBtn.centerYAnchor constraintEqualToAnchor:topBar.centerYAnchor],

        [headerTitle.topAnchor constraintEqualToAnchor:topBar.bottomAnchor constant:10],
        [headerTitle.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:18],
        [headerTitle.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-18],

        [self.tableView.topAnchor constraintEqualToAnchor:headerTitle.bottomAnchor constant:12],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-12],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.tabBarStack.topAnchor constant:-12],

        [self.infoContainer.topAnchor constraintEqualToAnchor:headerTitle.bottomAnchor constant:16],
        [self.infoContainer.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:18],
        [self.infoContainer.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-18],
        [self.infoContainer.bottomAnchor constraintEqualToAnchor:self.tabBarStack.topAnchor constant:-16],

        [self.tabBarStack.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12],
        [self.tabBarStack.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-12],
        [self.tabBarStack.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-8],
        [self.tabBarStack.heightAnchor constraintEqualToConstant:62]
    ]];

    [self updateTabSelection];
}

- (UIButton *)makeTabButtonWithTitle:(NSString *)title systemImage:(NSString *)iconName tag:(NSInteger)tag {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.tag = tag;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightMedium];
    UIImage *img = [[UIImage systemImageNamed:iconName withConfiguration:cfg] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 3;
    stack.userInteractionEnabled = NO;
    stack.translatesAutoresizingMaskIntoConstraints = NO;

    UIImageView *iv = [[UIImageView alloc] initWithImage:img];
    iv.tag = 101;
    UILabel *lbl = [[UILabel alloc] init];
    lbl.tag = 102;
    lbl.text = title;
    lbl.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];

    [stack addArrangedSubview:iv];
    [stack addArrangedSubview:lbl];
    [btn addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [stack.centerXAnchor constraintEqualToAnchor:btn.centerXAnchor],
        [stack.centerYAnchor constraintEqualToAnchor:btn.centerYAnchor]
    ]];

    [btn addTarget:self action:@selector(tabTapped:) forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (void)tabTapped:(UIButton *)sender {
    self.selectedTab = sender.tag;
    [self updateTabSelection];
}

- (void)updateTabSelection {
    NSArray<UIButton *> *tabs = @[self.patchesTabBtn, self.configTabBtn, self.profileTabBtn];
    UIColor *activeColor = [UIColor colorWithRed:0.35 green:0.65 blue:1.0 alpha:1.0];
    UIColor *inactiveColor = [UIColor colorWithWhite:0.58 alpha:1.0];

    for (UIButton *btn in tabs) {
        BOOL active = (btn.tag == self.selectedTab);
        UIImageView *iv = [btn viewWithTag:101];
        UILabel *lbl = [btn viewWithTag:102];
        iv.tintColor = active ? activeColor : inactiveColor;
        lbl.textColor = active ? activeColor : inactiveColor;
    }

    self.tableView.hidden = (self.selectedTab != 0);
    self.infoContainer.hidden = (self.selectedTab == 0);

    for (UIView *sub in self.infoContainer.subviews) {
        [sub removeFromSuperview];
    }

    if (self.selectedTab == 1) {
        [self buildConfigView];
    } else if (self.selectedTab == 2) {
        [self buildProfileView];
    }
}

- (void)buildConfigView {
    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(0, 12, self.infoContainer.bounds.size.width, 140)];
    lbl.numberOfLines = 0;
    lbl.textColor = [UIColor lightGrayColor];
    lbl.font = [UIFont systemFontOfSize:15];
    NSInteger activeCount = 0;
    for (PatchItem *p in self.patches) {
        if ([PatchStore isEnabled:p.key]) activeCount++;
    }
    lbl.text = [NSString stringWithFormat:@"Estado de persistencia: NSUserDefaults activo\nDominio: %@\nPatches activos: %ld de %lu",
                kPatchDefaultsDomain, (long)activeCount, (unsigned long)self.patches.count];
    [self.infoContainer addSubview:lbl];
}

- (void)buildProfileView {
    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(0, 12, self.infoContainer.bounds.size.width, 120)];
    lbl.numberOfLines = 0;
    lbl.textColor = [UIColor lightGrayColor];
    lbl.font = [UIFont systemFontOfSize:15];
    lbl.text = @"Perfil: Local Session\nModo: Dylib Runtime\nAtajo de apertura: 3 dedos (2 toques)";
    [self.infoContainer addSubview:lbl];
}

- (void)resetAllPatches {
    for (PatchItem *item in self.patches) {
        [PatchStore setEnabled:NO forKey:item.key];
    }
    [self.tableView reloadData];
}

- (void)dismissMenu {
    [self dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - UITableViewDataSource

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.patches.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cellId = @"PatchCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellId];
    UISwitch *toggle = nil;

    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellId];
        cell.backgroundColor = [UIColor clearColor];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;

        UIImageView *puzzle = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"puzzlepiece.extension.fill"]];
        puzzle.tintColor = [UIColor colorWithRed:0.35 green:0.82 blue:0.45 alpha:1.0];
        puzzle.frame = CGRectMake(0, 0, 22, 22);
        puzzle.contentMode = UIViewContentModeScaleAspectFit;
        cell.imageView.image = puzzle.image;
        cell.imageView.tintColor = [UIColor colorWithRed:0.35 green:0.82 blue:0.45 alpha:1.0];

        cell.textLabel.textColor = [UIColor whiteColor];
        cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];

        cell.detailTextLabel.textColor = [UIColor colorWithWhite:0.55 alpha:1.0];
        cell.detailTextLabel.font = [UIFont systemFontOfSize:11];

        toggle = [[UISwitch alloc] init];
        toggle.onTintColor = [UIColor colorWithRed:0.20 green:0.78 blue:0.35 alpha:1.0];
        toggle.thumbTintColor = [UIColor whiteColor];
        [toggle addTarget:self action:@selector(switchToggled:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
    } else {
        toggle = (UISwitch *)cell.accessoryView;
    }

    PatchItem *item = self.patches[indexPath.row];
    cell.textLabel.text = [NSString stringWithFormat:@"• %@", item.title];
    cell.detailTextLabel.text = item.subtitle;
    toggle.tag = indexPath.row;
    toggle.on = [PatchStore isEnabled:item.key];

    return cell;
}

- (void)switchToggled:(UISwitch *)sender {
    PatchItem *item = self.patches[sender.tag];
    [PatchStore setEnabled:sender.isOn forKey:item.key];
}

@end

#pragma mark - Activador Real en Tiempo de Ejecución (Dylib Constructor)

static UIViewController *TopPresentedController(void) {
    UIWindow *keyWindow = nil;
    for (UIWindowScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (scene.activationState == UISceneActivationStateForegroundActive) {
            for (UIWindow *w in scene.windows) {
                if (w.isKeyWindow) {
                    keyWindow = w;
                    break;
                }
            }
        }
    }
    UIViewController *top = keyWindow.rootViewController;
    while (top.presentedViewController) {
        top = top.presentedViewController;
    }
    return top;
}

static void PresentLockMenu(void) {
    UIViewController *top = TopPresentedController();
    if (!top || [top isKindOfClass:[LockMenuViewController class]]) return;
    LockMenuViewController *vc = [[LockMenuViewController alloc] init];
    vc.modalPresentationStyle = UIModalPresentationPageSheet;
    [top presentViewController:vc animated:YES completion:nil];
}

__attribute__((constructor))
static void LockDylibInit(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        // Ejemplo real de iOS: detectar captura de pantalla cuando el patch está activo
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationUserDidTakeScreenshotNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification * _Nonnull note) {
            if ([PatchStore isEnabled:@"patch_screenshot_1vez"]) {
                UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"SCREENSHOT FOTO (1VEZ)"
                                                                                message:@"Se detectó una captura de pantalla con el patch activo."
                                                                         preferredStyle:UIAlertControllerStyleAlert];
                [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
                [TopPresentedController() presentViewController:alert animated:YES completion:nil];
            }
        }];
    });
}
