#import "snow_gui.h"
#import "snow_hooks.h"
#import "snow_packs.h"

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#include <strings.h>

@interface SnowAction : NSObject
@property (nonatomic, copy) void (^block)(id sender);
- (instancetype)initWithBlock:(void (^)(id sender))block;
- (void)invoke:(id)sender;
@end

@implementation SnowAction
- (instancetype)initWithBlock:(void (^)(id sender))block {
    self = [super init];
    if (self) _block = [block copy];
    return self;
}
- (void)invoke:(id)sender {
    if (self.block) self.block(sender);
}
@end

@interface SnowToggle : NSObject
@property (nonatomic, strong) UISwitch *control;
@property (nonatomic, copy) void (^changed)(BOOL);
@end
@implementation SnowToggle
@end

@interface SnowSlider : NSObject
@property (nonatomic, strong) UISlider *control;
@property (nonatomic, strong) UILabel *valueLabel;
@property (nonatomic, copy) void (^changed)(float);
@end
@implementation SnowSlider
@end

@interface SnowGUI : NSObject
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) UIView *tintView;
@property (nonatomic, strong) UIView *panel;
@property (nonatomic, strong) UIView *bubble;
@property (nonatomic, strong) UIStackView *packStack;
@property (nonatomic, strong) NSMutableArray<SnowAction *> *actions;
@property (nonatomic, strong) NSMutableArray<SnowToggle *> *toggles;
@property (nonatomic, strong) NSMutableArray<SnowSlider *> *sliders;
@property (nonatomic, strong) NSMutableArray<UIButton *> *packButtons;
@property (nonatomic, strong) UILabel *coinsLabel;
@property (nonatomic, strong) UILabel *packLabel;
@property (nonatomic, assign) BOOL updating;
+ (instancetype)shared;
- (void)present;
- (void)setVisible:(BOOL)visible;
- (void)refresh;
- (void)setTintHue:(float)hue saturation:(float)saturation alpha:(float)alpha;
@end

static CGFloat const kSnowPanelWidth = 320.0;

@implementation SnowGUI

+ (instancetype)shared {
    static SnowGUI *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[SnowGUI alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _actions = [NSMutableArray array];
        _toggles = [NSMutableArray array];
        _sliders = [NSMutableArray array];
        _packButtons = [NSMutableArray array];
    }
    return self;
}

- (SnowAction *)on:(UIControl *)control event:(UIControlEvents)event block:(void (^)(id sender))block {
    SnowAction *action = [[SnowAction alloc] initWithBlock:block];
    [control addTarget:action action:@selector(invoke:) forControlEvents:event];
    [self.actions addObject:action];
    return action;
}

- (UILabel *)label:(NSString *)text size:(CGFloat)size bold:(BOOL)bold {
    UILabel *l = [[UILabel alloc] init];
    l.text = text;
    l.font = bold ? [UIFont boldSystemFontOfSize:size] : [UIFont systemFontOfSize:size];
    l.textColor = [UIColor colorWithRed:0.90 green:0.95 blue:1.0 alpha:1.0];
    l.numberOfLines = 0;
    return l;
}

- (UIView *)section:(NSString *)title {
    UIView *box = [[UIView alloc] init];
    box.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.06];
    box.layer.cornerRadius = 10;

    UILabel *header = [self label:title size:12 bold:YES];
    header.textColor = [UIColor colorWithRed:0.48 green:0.78 blue:1.0 alpha:1.0];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    [box addSubview:header];
    [NSLayoutConstraint activateConstraints:@[
        [header.topAnchor constraintEqualToAnchor:box.topAnchor constant:8],
        [header.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:10],
        [header.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-10]
    ]];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 7;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [box addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:header.bottomAnchor constant:7],
        [stack.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:10],
        [stack.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-10],
        [stack.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-10]
    ]];
    objc_setAssociatedObject(box, @selector(sectionStack), stack, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return box;
}

- (UIStackView *)stackOfSection:(UIView *)section {
    return objc_getAssociatedObject(section, @selector(sectionStack));
}

- (void)addToggle:(NSString *)title key:(NSString *)key to:(UIStackView *)stack
         initial:(BOOL)initial changed:(void (^)(BOOL))changed {
    UIView *row = [[UIView alloc] init];
    UILabel *lbl = [self label:title size:13 bold:NO];
    UISwitch *sw = [[UISwitch alloc] init];
    sw.on = initial;
    sw.onTintColor = [UIColor colorWithRed:0.24 green:0.62 blue:1.0 alpha:1.0];
    lbl.translatesAutoresizingMaskIntoConstraints = NO;
    sw.translatesAutoresizingMaskIntoConstraints = NO;
    [row addSubview:lbl];
    [row addSubview:sw];
    [NSLayoutConstraint activateConstraints:@[
        [lbl.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
        [lbl.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [lbl.trailingAnchor constraintLessThanOrEqualToAnchor:sw.leadingAnchor constant:-8],
        [sw.trailingAnchor constraintEqualToAnchor:row.trailingAnchor],
        [sw.topAnchor constraintEqualToAnchor:row.topAnchor],
        [sw.bottomAnchor constraintEqualToAnchor:row.bottomAnchor],
        [row.heightAnchor constraintGreaterThanOrEqualToConstant:28]
    ]];
    SnowToggle *t = [[SnowToggle alloc] init];
    t.control = sw;
    t.changed = changed;
    objc_setAssociatedObject(sw, @selector(snowKey), key, OBJC_ASSOCIATION_COPY_NONATOMIC);
    [self.toggles addObject:t];
    [self on:sw event:UIControlEventValueChanged block:^(id sender) {
        if (self.updating) return;
        if (changed) changed(((UISwitch *)sender).isOn);
        g_snow.active_pack[0] = '\0';
        snow_hooks_apply_all();
        snow_packs_persist_state();
        [self refresh];
        [[NSUserDefaults standardUserDefaults] setBool:((UISwitch *)sender).isOn forKey:key];
    }];
    [stack addArrangedSubview:row];
}

- (void)addSlider:(NSString *)title key:(NSString *)key min:(float)min max:(float)max
            value:(float)value format:(NSString *)format to:(UIStackView *)stack
          changed:(void (^)(float))changed {
    UIView *row = [[UIView alloc] init];
    UILabel *lbl = [self label:title size:12 bold:NO];
    UILabel *val = [self label:@"" size:12 bold:YES];
    val.textAlignment = NSTextAlignmentRight;
    UISlider *sl = [[UISlider alloc] init];
    sl.minimumValue = min;
    sl.maximumValue = max;
    sl.value = value;
    sl.minimumTrackTintColor = [UIColor colorWithRed:0.24 green:0.62 blue:1.0 alpha:1.0];
    lbl.translatesAutoresizingMaskIntoConstraints = NO;
    val.translatesAutoresizingMaskIntoConstraints = NO;
    sl.translatesAutoresizingMaskIntoConstraints = NO;
    [row addSubview:lbl];
    [row addSubview:val];
    [row addSubview:sl];
    [NSLayoutConstraint activateConstraints:@[
        [lbl.topAnchor constraintEqualToAnchor:row.topAnchor],
        [lbl.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
        [val.topAnchor constraintEqualToAnchor:row.topAnchor],
        [val.trailingAnchor constraintEqualToAnchor:row.trailingAnchor],
        [val.leadingAnchor constraintGreaterThanOrEqualToAnchor:lbl.trailingAnchor constant:8],
        [sl.topAnchor constraintEqualToAnchor:lbl.bottomAnchor constant:2],
        [sl.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
        [sl.trailingAnchor constraintEqualToAnchor:row.trailingAnchor],
        [sl.bottomAnchor constraintEqualToAnchor:row.bottomAnchor]
    ]];
    val.text = [NSString stringWithFormat:format, value];

    SnowSlider *s = [[SnowSlider alloc] init];
    s.control = sl;
    s.valueLabel = val;
    s.changed = changed;
    objc_setAssociatedObject(sl, @selector(snowKey), key, OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(sl, @selector(snowFormat), format, OBJC_ASSOCIATION_COPY_NONATOMIC);
    [self.sliders addObject:s];
    [self on:sl event:UIControlEventValueChanged block:^(id sender) {
        if (self.updating) return;
        float v = ((UISlider *)sender).value;
        val.text = [NSString stringWithFormat:format, v];
        if (changed) changed(v);
        g_snow.active_pack[0] = '\0';
        snow_hooks_apply_all();
        snow_packs_persist_state();
        if ([key isEqualToString:@"hue_shift"] || [key isEqualToString:@"saturation"] ||
            [key isEqualToString:@"tint_alpha"]) {
            [self setTintHue:g_snow.hue_shift saturation:g_snow.saturation alpha:g_snow.tint_alpha];
        }
    }];
    [stack addArrangedSubview:row];
}

- (UIButton *)button:(NSString *)title to:(UIStackView *)stack height:(CGFloat)h
               block:(void (^)(id sender))block {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    b.backgroundColor = [[UIColor colorWithRed:0.24 green:0.62 blue:1.0 alpha:1.0] colorWithAlphaComponent:0.24];
    b.tintColor = [UIColor colorWithRed:0.85 green:0.94 blue:1.0 alpha:1.0];
    b.layer.cornerRadius = 7;
    b.translatesAutoresizingMaskIntoConstraints = NO;
    [self on:b event:UIControlEventTouchUpInside block:block];
    [stack addArrangedSubview:b];
    [NSLayoutConstraint activateConstraints:@[
        [b.heightAnchor constraintEqualToConstant:h]
    ]];
    return b;
}

- (void)present {
    if (self.window) {
        [self setVisible:g_snow.menu_visible];
        return;
    }

    UIWindowScene *scene = nil;
    for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
        if (s.activationState == UISceneActivationStateForegroundActive &&
            [s isKindOfClass:[UIWindowScene class]]) {
            scene = (UIWindowScene *)s;
            break;
        }
    }
    CGRect bounds = scene ? scene.coordinateSpace.bounds : [UIScreen mainScreen].bounds;
    if (scene) self.window = [[UIWindow alloc] initWithWindowScene:scene];
    else self.window = [[UIWindow alloc] initWithFrame:bounds];

    self.window.frame = bounds;
    self.window.windowLevel = UIWindowLevelAlert + 100;
    self.window.backgroundColor = [UIColor clearColor];
    self.window.userInteractionEnabled = YES;
    [self.window makeKeyAndVisible];

    self.tintView = [[UIView alloc] initWithFrame:bounds];
    self.tintView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tintView.userInteractionEnabled = NO;
    self.tintView.backgroundColor = [UIColor clearColor];
    [self.window addSubview:self.tintView];

    CGFloat panelHeight = MIN(bounds.size.height - 70.0, 640.0);
    CGFloat panelWidth = MIN(kSnowPanelWidth, bounds.size.width - 24.0);
    self.panel = [[UIView alloc] initWithFrame:CGRectMake((bounds.size.width - panelWidth) / 2,
                                                           (bounds.size.height - panelHeight) / 2,
                                                           panelWidth, panelHeight)];
    self.panel.layer.cornerRadius = 16;
    self.panel.clipsToBounds = YES;
    self.panel.layer.borderWidth = 1;
    self.panel.layer.borderColor = [UIColor colorWithRed:0.35 green:0.72 blue:1.0 alpha:0.55].CGColor;
    self.panel.backgroundColor = [[UIColor colorWithRed:0.05 green:0.09 blue:0.16 alpha:1.0] colorWithAlphaComponent:0.92];
    [self.window addSubview:self.panel];

    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleDark];
    UIVisualEffectView *blurView = [[UIVisualEffectView alloc] initWithEffect:blur];
    blurView.frame = self.panel.bounds;
    blurView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    blurView.userInteractionEnabled = NO;
    [self.panel insertSubview:blurView atIndex:0];

    UIView *header = [[UIView alloc] init];
    header.backgroundColor = [[UIColor colorWithRed:0.12 green:0.34 blue:0.62 alpha:1.0] colorWithAlphaComponent:0.65];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    [self.panel addSubview:header];

    UILabel *title = [self label:@"developed by snow" size:17 bold:YES];
    title.textColor = [UIColor whiteColor];
    UILabel *sub = [self label:@"subway surfers · il2cpp mod menu" size:10 bold:NO];
    sub.textColor = [[UIColor whiteColor] colorWithAlphaComponent:0.72];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    sub.translatesAutoresizingMaskIntoConstraints = NO;
    [header addSubview:title];
    [header addSubview:sub];

    UIButton *minBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [minBtn setTitle:@"—" forState:UIControlStateNormal];
    minBtn.titleLabel.font = [UIFont boldSystemFontOfSize:18];
    minBtn.tintColor = [UIColor whiteColor];
    minBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [header addSubview:minBtn];
    [self on:minBtn event:UIControlEventTouchUpInside block:^(id sender) {
        (void)sender;
        [self setVisible:NO];
    }];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragPanel:)];
    [header addGestureRecognizer:pan];

    [NSLayoutConstraint activateConstraints:@[
        [header.topAnchor constraintEqualToAnchor:self.panel.topAnchor],
        [header.leadingAnchor constraintEqualToAnchor:self.panel.leadingAnchor],
        [header.trailingAnchor constraintEqualToAnchor:self.panel.trailingAnchor],
        [header.heightAnchor constraintEqualToConstant:58],
        [title.topAnchor constraintEqualToAnchor:header.topAnchor constant:8],
        [title.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:12],
        [sub.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:1],
        [sub.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:12],
        [minBtn.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-8],
        [minBtn.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
        [minBtn.widthAnchor constraintEqualToConstant:34],
        [minBtn.heightAnchor constraintEqualToConstant:34]
    ]];

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.showsVerticalScrollIndicator = YES;
    [self.panel addSubview:scroll];

    UIStackView *root = [[UIStackView alloc] init];
    root.axis = UILayoutConstraintAxisVertical;
    root.spacing = 10;
    root.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:root];

    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:header.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.panel.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.panel.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.panel.bottomAnchor],
        [root.topAnchor constraintEqualToAnchor:scroll.topAnchor constant:10],
        [root.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor constant:10],
        [root.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor constant:-10],
        [root.bottomAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:-10],
        [root.widthAnchor constraintEqualToAnchor:scroll.widthAnchor constant:-20]
    ]];

    /* player */
    UIView *player = [self section:@"player"];
    UIStackView *ps = [self stackOfSection:player];
    [self addToggle:@"infinite jump" key:@"infinite_jump" to:ps initial:g_snow.infinite_jump
            changed:^(BOOL v) { g_snow.infinite_jump = v; }];
    [self addToggle:@"noclip" key:@"noclip" to:ps initial:g_snow.noclip
            changed:^(BOOL v) { g_snow.noclip = v; }];
    [self addToggle:@"invincible" key:@"invincible" to:ps initial:g_snow.invincible
            changed:^(BOOL v) { g_snow.invincible = v; }];
    [self addToggle:@"force magnet" key:@"force_magnet" to:ps initial:g_snow.force_magnet
            changed:^(BOOL v) { g_snow.force_magnet = v; }];
    [self addToggle:@"force jetpack" key:@"force_jetpack" to:ps initial:g_snow.force_jetpack
            changed:^(BOOL v) { g_snow.force_jetpack = v; }];
    [self addToggle:@"super sneakers" key:@"force_super_sneakers" to:ps initial:g_snow.force_super_sneakers
            changed:^(BOOL v) { g_snow.force_super_sneakers = v; }];
    [self addToggle:@"2x score" key:@"force_score_multiplier" to:ps initial:g_snow.force_score_multiplier
            changed:^(BOOL v) { g_snow.force_score_multiplier = v; }];
    [self button:@"jump now" to:ps height:28 block:^(id sender) {
        (void)sender;
        snow_hooks_trigger_jump();
    }];
    [root addArrangedSubview:player];

    /* economy / unlocks */
    UIView *econ = [self section:@"unlock all · economy"];
    UIStackView *es = [self stackOfSection:econ];
    [self addToggle:@"unlock all characters & boards" key:@"unlock_all" to:es initial:g_snow.unlock_all
            changed:^(BOOL v) { g_snow.unlock_all = v; }];
    [self addToggle:@"max coins & score" key:@"coins_max" to:es initial:g_snow.coins_max
            changed:^(BOOL v) { g_snow.coins_max = v; }];
    self.coinsLabel = [self label:@"" size:12 bold:YES];
    [es addArrangedSubview:self.coinsLabel];
    [self button:@"set coins" to:es height:28 block:^(id sender) {
        (void)sender;
        [self promptCoins];
    }];
    [self button:@"apply unlock all now" to:es height:28 block:^(id sender) {
        (void)sender;
        snow_hooks_apply_unlocks();
    }];
    [root addArrangedSubview:econ];

    /* time */
    UIView *time = [self section:@"time control"];
    UIStackView *ts = [self stackOfSection:time];
    [self addSlider:@"time scale" key:@"time_scale" min:0.05f max:5.0f value:g_snow.time_scale
             format:@"%.2fx" to:ts changed:^(float v) { g_snow.time_scale = v; }];
    UIStackView *quick = [[UIStackView alloc] init];
    quick.axis = UILayoutConstraintAxisHorizontal;
    quick.distribution = UIStackViewDistributionFillEqually;
    quick.spacing = 5;
    for (NSNumber *val in @[@0.25, @0.5, @1.0, @2.0, @4.0]) {
        float f = val.floatValue;
        UIButton *b = [self button:[NSString stringWithFormat:@"%.2gx", f] to:quick height:26 block:^(id sender) {
            (void)sender;
            g_snow.time_scale = f;
            g_snow.active_pack[0] = '\0';
            snow_hooks_apply_time();
            snow_packs_persist_state();
            [self refresh];
        }];
        (void)b;
    }
    [ts addArrangedSubview:quick];
    [root addArrangedSubview:time];

    /* packs */
    UIView *packs = [self section:@"mod packs"];
    UIStackView *ks = [self stackOfSection:packs];
    self.packLabel = [self label:@"" size:11 bold:NO];
    [ks addArrangedSubview:self.packLabel];
    self.packStack = [[UIStackView alloc] init];
    self.packStack.axis = UILayoutConstraintAxisVertical;
    self.packStack.spacing = 5;
    [ks addArrangedSubview:self.packStack];
    [self rebuildPackButtons];
    UIStackView *packActions = [[UIStackView alloc] init];
    packActions.axis = UILayoutConstraintAxisHorizontal;
    packActions.distribution = UIStackViewDistributionFillEqually;
    packActions.spacing = 5;
    [self button:@"save pack" to:packActions height:28 block:^(id sender) {
        (void)sender;
        [self promptSavePack];
    }];
    [self button:@"delete custom" to:packActions height:28 block:^(id sender) {
        (void)sender;
        [self promptDeletePack];
    }];
    [ks addArrangedSubview:packActions];
    [root addArrangedSubview:packs];

    /* colors */
    UIView *colors = [self section:@"game colors"];
    UIStackView *cs = [self stackOfSection:colors];
    NSArray *presets = @[
        @{ @"name": @"snow",  @"h": @0.56f, @"s": @0.45f, @"a": @0.05f },
        @{ @"name": @"neon",  @"h": @0.83f, @"s": @1.50f, @"a": @0.10f },
        @{ @"name": @"vapor", @"h": @0.90f, @"s": @1.10f, @"a": @0.12f },
        @{ @"name": @"mint",  @"h": @0.42f, @"s": @0.90f, @"a": @0.08f },
        @{ @"name": @"blood", @"h": @0.00f, @"s": @1.40f, @"a": @0.14f },
        @{ @"name": @"mono",  @"h": @0.60f, @"s": @0.00f, @"a": @0.10f }
    ];
    UIStackView *swatches = [[UIStackView alloc] init];
    swatches.axis = UILayoutConstraintAxisHorizontal;
    swatches.distribution = UIStackViewDistributionFillEqually;
    swatches.spacing = 4;
    for (NSDictionary *p in presets) {
        NSString *name = p[@"name"];
        UIColor *col = [UIColor colorWithHue:[p[@"h"] floatValue]
                                 saturation:MIN([p[@"s"] floatValue], 1.0f)
                                 brightness:1.0 alpha:1.0];
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        [b setTitle:name forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:10 weight:UIFontWeightSemibold];
        b.backgroundColor = [col colorWithAlphaComponent:0.35];
        b.tintColor = [UIColor whiteColor];
        b.layer.cornerRadius = 6;
        b.translatesAutoresizingMaskIntoConstraints = NO;
        [self on:b event:UIControlEventTouchUpInside block:^(id sender) {
            (void)sender;
            g_snow.hue_shift = [p[@"h"] floatValue];
            g_snow.saturation = [p[@"s"] floatValue];
            g_snow.tint_alpha = [p[@"a"] floatValue];
            g_snow.active_pack[0] = '\0';
            [self setTintHue:g_snow.hue_shift saturation:g_snow.saturation alpha:g_snow.tint_alpha];
            snow_hooks_apply_colors();
            snow_packs_persist_state();
            [self refresh];
        }];
        [swatches addArrangedSubview:b];
        [NSLayoutConstraint activateConstraints:@[[b.heightAnchor constraintEqualToConstant:26]]];
    }
    [cs addArrangedSubview:swatches];
    [self addSlider:@"hue shift" key:@"hue_shift" min:0.0f max:1.0f value:g_snow.hue_shift
             format:@"%.2f" to:cs changed:^(float v) {
        g_snow.hue_shift = v;
        [self setTintHue:g_snow.hue_shift saturation:g_snow.saturation alpha:g_snow.tint_alpha];
    }];
    [self addSlider:@"saturation" key:@"saturation" min:0.0f max:2.0f value:g_snow.saturation
             format:@"%.2f" to:cs changed:^(float v) {
        g_snow.saturation = v;
        [self setTintHue:g_snow.hue_shift saturation:g_snow.saturation alpha:g_snow.tint_alpha];
    }];
    [self addSlider:@"screen tint" key:@"tint_alpha" min:0.0f max:0.45f value:g_snow.tint_alpha
             format:@"%.2f" to:cs changed:^(float v) {
        g_snow.tint_alpha = v;
        [self setTintHue:g_snow.hue_shift saturation:g_snow.saturation alpha:g_snow.tint_alpha];
    }];
    [self addToggle:@"recolor unity materials" key:@"recolor_materials" to:cs
            initial:g_snow.recolor_materials changed:^(BOOL v) { g_snow.recolor_materials = v; }];
    [root addArrangedSubview:colors];

    self.bubble = [[UIView alloc] initWithFrame:CGRectMake(12, bounds.size.height - 70, 56, 56)];
    self.bubble.backgroundColor = [[UIColor colorWithRed:0.10 green:0.34 blue:0.66 alpha:0.92] colorWithAlphaComponent:0.92];
    self.bubble.layer.cornerRadius = 28;
    self.bubble.layer.borderWidth = 1;
    self.bubble.layer.borderColor = [UIColor colorWithRed:0.5 green:0.8 blue:1.0 alpha:0.8].CGColor;
    UILabel *bubbleText = [self label:@"snow" size:13 bold:YES];
    bubbleText.textAlignment = NSTextAlignmentCenter;
    bubbleText.frame = self.bubble.bounds;
    [self.bubble addSubview:bubbleText];
    UITapGestureRecognizer *bubbleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(showPanel)];
    bubbleTap.numberOfTapsRequired = 1;
    [self.bubble addGestureRecognizer:bubbleTap];
    UIPanGestureRecognizer *bubblePan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragBubble:)];
    [bubblePan requireGestureRecognizerToFail:bubbleTap];
    [self.bubble addGestureRecognizer:bubblePan];
    [self.window addSubview:self.bubble];

    [self setVisible:g_snow.menu_visible];
    [self refresh];
    [self setTintHue:g_snow.hue_shift saturation:g_snow.saturation alpha:g_snow.tint_alpha];
}

- (void)dragPanel:(UIPanGestureRecognizer *)gesture {
    CGPoint delta = [gesture translationInView:self.window];
    CGPoint center = self.panel.center;
    center.x += delta.x;
    center.y += delta.y;
    CGFloat halfW = self.panel.bounds.size.width / 2;
    CGFloat halfH = self.panel.bounds.size.height / 2;
    center.x = MAX(halfW + 4, MIN(self.window.bounds.size.width - halfW - 4, center.x));
    center.y = MAX(halfH + 4, MIN(self.window.bounds.size.height - halfH - 4, center.y));
    self.panel.center = center;
    [gesture setTranslation:CGPointZero inView:self.window];
}

- (void)dragBubble:(UIPanGestureRecognizer *)gesture {
    CGPoint delta = [gesture translationInView:self.window];
    CGPoint center = self.bubble.center;
    center.x += delta.x;
    center.y += delta.y;
    center.x = MAX(28, MIN(self.window.bounds.size.width - 28, center.x));
    center.y = MAX(28, MIN(self.window.bounds.size.height - 28, center.y));
    self.bubble.center = center;
    [gesture setTranslation:CGPointZero inView:self.window];
}

- (void)showPanel {
    [self setVisible:YES];
}

- (void)setVisible:(BOOL)visible {
    g_snow.menu_visible = visible;
    self.panel.hidden = !visible;
    self.bubble.hidden = visible;
    [[NSUserDefaults standardUserDefaults] setBool:visible forKey:@"snow.menu_visible"];
}

- (void)rebuildPackButtons {
    for (UIButton *b in self.packButtons) [b removeFromSuperview];
    [self.packButtons removeAllObjects];
    size_t count = snow_packs_count();
    for (size_t i = 0; i < count; i++) {
        const snow_pack *p = snow_packs_get(i);
        if (!p) continue;
        NSString *name = @(p->name);
        UIButton *b = [self button:name to:self.packStack height:26 block:^(id sender) {
            (void)sender;
            snow_packs_apply(name.UTF8String);
        }];
        [self.packButtons addObject:b];
    }
}

- (void)refresh {
    if (!self.window) return;
    self.updating = YES;
    for (SnowToggle *t in self.toggles) {
        NSString *key = objc_getAssociatedObject(t.control, @selector(snowKey));
        BOOL val = NO;
        if ([key isEqualToString:@"infinite_jump"]) val = g_snow.infinite_jump;
        else if ([key isEqualToString:@"noclip"]) val = g_snow.noclip;
        else if ([key isEqualToString:@"invincible"]) val = g_snow.invincible;
        else if ([key isEqualToString:@"force_magnet"]) val = g_snow.force_magnet;
        else if ([key isEqualToString:@"force_jetpack"]) val = g_snow.force_jetpack;
        else if ([key isEqualToString:@"force_super_sneakers"]) val = g_snow.force_super_sneakers;
        else if ([key isEqualToString:@"force_score_multiplier"]) val = g_snow.force_score_multiplier;
        else if ([key isEqualToString:@"unlock_all"]) val = g_snow.unlock_all;
        else if ([key isEqualToString:@"coins_max"]) val = g_snow.coins_max;
        else if ([key isEqualToString:@"recolor_materials"]) val = g_snow.recolor_materials;
        t.control.on = val;
    }
    for (SnowSlider *s in self.sliders) {
        NSString *key = objc_getAssociatedObject(s.control, @selector(snowKey));
        NSString *fmt = objc_getAssociatedObject(s.control, @selector(snowFormat));
        float val = 0;
        if ([key isEqualToString:@"time_scale"]) val = g_snow.time_scale;
        else if ([key isEqualToString:@"hue_shift"]) val = g_snow.hue_shift;
        else if ([key isEqualToString:@"saturation"]) val = g_snow.saturation;
        else if ([key isEqualToString:@"tint_alpha"]) val = g_snow.tint_alpha;
        s.control.value = val;
        s.valueLabel.text = [NSString stringWithFormat:fmt, val];
    }
    self.coinsLabel.text = [NSString stringWithFormat:@"coins target: %d", g_snow.coins_amount];
    self.packLabel.text = [NSString stringWithFormat:@"active pack: %@",
                           g_snow.active_pack[0] ? @(g_snow.active_pack) : @"custom"];
    for (UIButton *b in self.packButtons) {
        BOOL active = g_snow.active_pack[0] &&
                      strcasecmp([b.titleLabel.text UTF8String], g_snow.active_pack) == 0;
        b.backgroundColor = active
            ? [[UIColor colorWithRed:0.24 green:0.62 blue:1.0 alpha:1.0] colorWithAlphaComponent:0.6]
            : [[UIColor whiteColor] colorWithAlphaComponent:0.08];
    }
    self.updating = NO;
}

- (void)setTintHue:(float)hue saturation:(float)saturation alpha:(float)alpha {
    if (!self.tintView) return;
    self.tintView.backgroundColor = [UIColor colorWithHue:fmodf(hue, 1.0f)
                                                saturation:MIN(MAX(saturation, 0.0f), 1.0f)
                                                brightness:1.0 alpha:MIN(MAX(alpha, 0.0f), 0.6f)];
}

- (void)presentAlert:(NSString *)title message:(NSString *)message
             textField:(BOOL)textField handler:(void (^)(NSString *text))handler {
    UIViewController *root = nil;
    UIViewController *fallback = nil;
    for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
        if (![s isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)s).windows) {
            if (w == self.window || !w.rootViewController) continue;
            if (!fallback) fallback = w.rootViewController;
            if (w.isKeyWindow) { root = w.rootViewController; break; }
        }
        if (root) break;
    }
    if (!root) root = fallback;
    if (!root) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    if (textField) {
        [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
            tf.keyboardType = UIKeyboardTypeDefault;
            tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
            tf.placeholder = @"value";
        }];
    }
    [alert addAction:[UIAlertAction actionWithTitle:@"cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"ok" style:UIAlertActionStyleDefault
                                           handler:^(UIAlertAction *a) {
        (void)a;
        NSString *text = textField ? alert.textFields.firstObject.text : nil;
        if (handler) handler(text);
    }]];
    [root presentViewController:alert animated:YES completion:nil];
}

- (void)promptCoins {
    [self presentAlert:@"snow · coins" message:@"target coin / score value" textField:YES handler:^(NSString *text) {
        int v = [text intValue];
        if (v <= 0) return;
        g_snow.coins_amount = v;
        g_snow.coins_max = YES;
        snow_hooks_apply_all();
        snow_packs_persist_state();
        [self refresh];
    }];
}

- (void)promptSavePack {
    [self presentAlert:@"snow · save pack" message:@"custom pack name" textField:YES handler:^(NSString *text) {
        if (!text || text.length == 0) return;
        if (snow_packs_save_custom(text.UTF8String, &g_snow)) {
            strncpy(g_snow.active_pack, text.UTF8String, sizeof(g_snow.active_pack) - 1);
            [self rebuildPackButtons];
            [self refresh];
        }
    }];
}

- (void)promptDeletePack {
    [self presentAlert:@"snow · delete pack" message:@"custom pack name" textField:YES handler:^(NSString *text) {
        if (!text || text.length == 0) return;
        if (snow_packs_delete_custom(text.UTF8String)) {
            [self rebuildPackButtons];
            [self refresh];
        }
    }];
}

@end

void snow_gui_present(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[SnowGUI shared] present];
    });
}

void snow_gui_set_visible(bool visible) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[SnowGUI shared] setVisible:visible];
    });
}

void snow_gui_refresh(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[SnowGUI shared] refresh];
    });
}

void snow_gui_set_tint(float hue, float saturation, float alpha) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[SnowGUI shared] setTintHue:hue saturation:saturation alpha:alpha];
    });
}
