#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

#include "snow_il2cpp.h"
#include "snow_hooks.h"
#include "snow_packs.h"
#include "snow_gui.h"

static BOOL (*s_orig_didLaunch)(id, SEL, id, id);
static int s_boot_attempts = 0;

@interface SnowTicker : NSObject
@property (nonatomic, strong) CADisplayLink *link;
+ (instancetype)shared;
- (void)tick:(CADisplayLink *)link;
@end

@implementation SnowTicker
+ (instancetype)shared {
    static SnowTicker *t = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [[SnowTicker alloc] init]; });
    return t;
}
- (void)tick:(CADisplayLink *)link {
    (void)link;
    snow_hooks_tick();
}
@end

static void snow_restore_prefs(void)
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:@"infinite_jump"]) g_snow.infinite_jump = [d boolForKey:@"infinite_jump"];
    if ([d objectForKey:@"noclip"]) g_snow.noclip = [d boolForKey:@"noclip"];
    if ([d objectForKey:@"invincible"]) g_snow.invincible = [d boolForKey:@"invincible"];
    if ([d objectForKey:@"force_magnet"]) g_snow.force_magnet = [d boolForKey:@"force_magnet"];
    if ([d objectForKey:@"force_jetpack"]) g_snow.force_jetpack = [d boolForKey:@"force_jetpack"];
    if ([d objectForKey:@"force_super_sneakers"]) g_snow.force_super_sneakers = [d boolForKey:@"force_super_sneakers"];
    if ([d objectForKey:@"force_score_multiplier"]) g_snow.force_score_multiplier = [d boolForKey:@"force_score_multiplier"];
    if ([d objectForKey:@"unlock_all"]) g_snow.unlock_all = [d boolForKey:@"unlock_all"];
    if ([d objectForKey:@"coins_max"]) g_snow.coins_max = [d boolForKey:@"coins_max"];
    if ([d objectForKey:@"recolor_materials"]) g_snow.recolor_materials = [d boolForKey:@"recolor_materials"];
    if ([d objectForKey:@"snow.menu_visible"]) g_snow.menu_visible = [d boolForKey:@"snow.menu_visible"];
    if ([d objectForKey:@"snow.time_scale"]) {
        float v = [d floatForKey:@"snow.time_scale"];
        if (v >= 0.05f && v <= 5.0f) g_snow.time_scale = v;
    }
    if ([d objectForKey:@"snow.hue_shift"]) g_snow.hue_shift = [d floatForKey:@"snow.hue_shift"];
    if ([d objectForKey:@"snow.saturation"]) g_snow.saturation = [d floatForKey:@"snow.saturation"];
    if ([d objectForKey:@"snow.tint_alpha"]) g_snow.tint_alpha = [d floatForKey:@"snow.tint_alpha"];
    if ([d objectForKey:@"snow.coins_amount"]) {
        int v = [d intForKey:@"snow.coins_amount"];
        if (v > 0) g_snow.coins_amount = v;
    }
}

static void snow_boot(void)
{
    if (!snow_il2cpp_ready()) {
        snow_il2cpp_resolve();
        if (!snow_il2cpp_ready()) {
            if (++s_boot_attempts < 300) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{ snow_boot(); });
            }
            return;
        }
    }

    if (!snow_hooks_install()) {
        if (++s_boot_attempts < 300) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{ snow_boot(); });
        }
        return;
    }

    snow_packs_load();
    snow_restore_prefs();
    snow_hooks_apply_all();
    snow_gui_present();
    snow_gui_set_tint(g_snow.hue_shift, g_snow.saturation, g_snow.tint_alpha);

    SnowTicker *ticker = [SnowTicker shared];
    if (!ticker.link) {
        ticker.link = [CADisplayLink displayLinkWithTarget:ticker selector:@selector(tick:)];
        ticker.link.preferredFramesPerSecond = 30;
        [ticker.link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    }
}

static BOOL snow_didLaunch(id self, SEL _cmd, id application, id options)
{
    BOOL result = s_orig_didLaunch ? s_orig_didLaunch(self, _cmd, application, options) : YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ snow_boot(); });
    return result;
}

static void snow_hook_app_delegate(id delegate)
{
    if (!delegate) return;
    Class cls = object_getClass(delegate);
    SEL sel = @selector(application:didFinishLaunchingWithOptions:);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m || s_orig_didLaunch) return;
    const char *types = method_getTypeEncoding(m);
    s_orig_didLaunch = (BOOL (*)(id, SEL, id, id))method_getImplementation(m);
    class_replaceMethod(cls, sel, (IMP)snow_didLaunch, types);
}

static void (*s_orig_setDelegate)(id, SEL, id);

static void snow_setDelegate(id self, SEL _cmd, id delegate)
{
    if (s_orig_setDelegate) s_orig_setDelegate(self, _cmd, delegate);
    snow_hook_app_delegate(delegate);
}

static void snow_swizzle_setDelegate(void)
{
    Class cls = [UIApplication class];
    SEL sel = @selector(setDelegate:);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    s_orig_setDelegate = (void (*)(id, SEL, id))method_getImplementation(m);
    const char *types = method_getTypeEncoding(m);
    class_replaceMethod(cls, sel, (IMP)snow_setDelegate, types);
}

__attribute__((constructor)) static void snow_dylib_init(void)
{
    snow_swizzle_setDelegate();
    dispatch_async(dispatch_get_main_queue(), ^{ snow_boot(); });
}
