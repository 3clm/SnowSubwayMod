#import "snow_packs.h"
#import "snow_gui.h"

#import <Foundation/Foundation.h>
#include <string.h>
#include <strings.h>

static snow_pack s_builtins[] = {
    {
        .name = "snow classic",
        .state = {
            .infinite_jump = true, .noclip = true, .invincible = true,
            .force_magnet = false, .force_jetpack = false,
            .force_super_sneakers = false, .force_score_multiplier = true,
            .unlock_all = true, .coins_max = true, .coins_amount = 999999,
            .time_scale = 1.0f, .hue_shift = 0.55f, .saturation = 1.15f,
            .tint_alpha = 0.0f, .recolor_materials = false,
            .menu_visible = true, .active_pack = "snow classic"
        }
    },
    {
        .name = "god mode",
        .state = {
            .infinite_jump = true, .noclip = true, .invincible = true,
            .force_magnet = true, .force_jetpack = true,
            .force_super_sneakers = true, .force_score_multiplier = true,
            .unlock_all = true, .coins_max = true, .coins_amount = 999999999,
            .time_scale = 1.0f, .hue_shift = 0.0f, .saturation = 1.0f,
            .tint_alpha = 0.0f, .recolor_materials = false,
            .menu_visible = true, .active_pack = "god mode"
        }
    },
    {
        .name = "hyper rush",
        .state = {
            .infinite_jump = true, .noclip = false, .invincible = true,
            .force_magnet = true, .force_jetpack = false,
            .force_super_sneakers = true, .force_score_multiplier = true,
            .unlock_all = true, .coins_max = true, .coins_amount = 999999,
            .time_scale = 2.5f, .hue_shift = 0.08f, .saturation = 1.45f,
            .tint_alpha = 0.08f, .recolor_materials = true,
            .menu_visible = true, .active_pack = "hyper rush"
        }
    },
    {
        .name = "zen slowmo",
        .state = {
            .infinite_jump = true, .noclip = true, .invincible = true,
            .force_magnet = false, .force_jetpack = false,
            .force_super_sneakers = false, .force_score_multiplier = true,
            .unlock_all = true, .coins_max = true, .coins_amount = 999999,
            .time_scale = 0.35f, .hue_shift = 0.82f, .saturation = 0.85f,
            .tint_alpha = 0.12f, .recolor_materials = false,
            .menu_visible = true, .active_pack = "zen slowmo"
        }
    },
    {
        .name = "neon night",
        .state = {
            .infinite_jump = true, .noclip = true, .invincible = false,
            .force_magnet = true, .force_jetpack = false,
            .force_super_sneakers = false, .force_score_multiplier = true,
            .unlock_all = true, .coins_max = true, .coins_amount = 999999,
            .time_scale = 1.4f, .hue_shift = 0.62f, .saturation = 1.6f,
            .tint_alpha = 0.14f, .recolor_materials = true,
            .menu_visible = true, .active_pack = "neon night"
        }
    },
    {
        .name = "chaos 3000",
        .state = {
            .infinite_jump = true, .noclip = true, .invincible = true,
            .force_magnet = true, .force_jetpack = true,
            .force_super_sneakers = true, .force_score_multiplier = true,
            .unlock_all = true, .coins_max = true, .coins_amount = 2147483647,
            .time_scale = 3.0f, .hue_shift = 0.31f, .saturation = 1.8f,
            .tint_alpha = 0.10f, .recolor_materials = true,
            .menu_visible = true, .active_pack = "chaos 3000"
        }
    }
};

static size_t s_builtin_count = sizeof(s_builtins) / sizeof(s_builtins[0]);
static snow_pack s_custom[SNOW_MAX_PACKS];
static size_t s_custom_count = 0;
static bool s_loaded = false;

static const char *SNOW_CUSTOM_KEY = "snow.custom_packs.v1";

static void snow_store_custom(void)
{
    NSMutableArray *arr = [NSMutableArray arrayWithCapacity:s_custom_count];
    for (size_t i = 0; i < s_custom_count; i++) {
        const snow_state *st = &s_custom[i].state;
        NSDictionary *d = @{
            @"name": @(s_custom[i].name),
            @"infinite_jump": @(st->infinite_jump),
            @"noclip": @(st->noclip),
            @"invincible": @(st->invincible),
            @"force_magnet": @(st->force_magnet),
            @"force_jetpack": @(st->force_jetpack),
            @"force_super_sneakers": @(st->force_super_sneakers),
            @"force_score_multiplier": @(st->force_score_multiplier),
            @"unlock_all": @(st->unlock_all),
            @"coins_max": @(st->coins_max),
            @"coins_amount": @(st->coins_amount),
            @"time_scale": @(st->time_scale),
            @"hue_shift": @(st->hue_shift),
            @"saturation": @(st->saturation),
            @"tint_alpha": @(st->tint_alpha),
            @"recolor_materials": @(st->recolor_materials)
        };
        [arr addObject:d];
    }
    [[NSUserDefaults standardUserDefaults] setObject:arr forKey:@(SNOW_CUSTOM_KEY)];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

static void snow_state_apply_dict(snow_state *st, NSDictionary *d)
{
    if (!d || ![d isKindOfClass:[NSDictionary class]]) return;
    if ([d[@"infinite_jump"] respondsToSelector:@selector(boolValue)]) st->infinite_jump = [d[@"infinite_jump"] boolValue];
    if ([d[@"noclip"] respondsToSelector:@selector(boolValue)]) st->noclip = [d[@"noclip"] boolValue];
    if ([d[@"invincible"] respondsToSelector:@selector(boolValue)]) st->invincible = [d[@"invincible"] boolValue];
    if ([d[@"force_magnet"] respondsToSelector:@selector(boolValue)]) st->force_magnet = [d[@"force_magnet"] boolValue];
    if ([d[@"force_jetpack"] respondsToSelector:@selector(boolValue)]) st->force_jetpack = [d[@"force_jetpack"] boolValue];
    if ([d[@"force_super_sneakers"] respondsToSelector:@selector(boolValue)]) st->force_super_sneakers = [d[@"force_super_sneakers"] boolValue];
    if ([d[@"force_score_multiplier"] respondsToSelector:@selector(boolValue)]) st->force_score_multiplier = [d[@"force_score_multiplier"] boolValue];
    if ([d[@"unlock_all"] respondsToSelector:@selector(boolValue)]) st->unlock_all = [d[@"unlock_all"] boolValue];
    if ([d[@"coins_max"] respondsToSelector:@selector(boolValue)]) st->coins_max = [d[@"coins_max"] boolValue];
    if ([d[@"coins_amount"] respondsToSelector:@selector(intValue)]) st->coins_amount = [d[@"coins_amount"] intValue];
    if ([d[@"time_scale"] respondsToSelector:@selector(floatValue)]) st->time_scale = [d[@"time_scale"] floatValue];
    if ([d[@"hue_shift"] respondsToSelector:@selector(floatValue)]) st->hue_shift = [d[@"hue_shift"] floatValue];
    if ([d[@"saturation"] respondsToSelector:@selector(floatValue)]) st->saturation = [d[@"saturation"] floatValue];
    if ([d[@"tint_alpha"] respondsToSelector:@selector(floatValue)]) st->tint_alpha = [d[@"tint_alpha"] floatValue];
    if ([d[@"recolor_materials"] respondsToSelector:@selector(boolValue)]) st->recolor_materials = [d[@"recolor_materials"] boolValue];
}

static void snow_load_bundle_json(void)
{
    NSString *path = [[NSBundle mainBundle] pathForResource:@"snow_packs" ofType:@"json"];
    if (!path) return;
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data) return;
    NSError *err = nil;
    id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:&err];
    if (!root || err) return;
    NSArray *packs = [root isKindOfClass:[NSArray class]] ? root : root[@"packs"];
    if (![packs isKindOfClass:[NSArray class]]) return;
    for (NSDictionary *entry in packs) {
        if (![entry isKindOfClass:[NSDictionary class]] || ![entry[@"name"] isKindOfClass:[NSString class]]) continue;
        const char *cname = [entry[@"name"] UTF8String];
        for (size_t i = 0; i < s_builtin_count; i++) {
            if (strcmp(s_builtins[i].name, cname) == 0) {
                snow_state_apply_dict(&s_builtins[i].state, entry);
                strncpy(s_builtins[i].state.active_pack, cname, sizeof(s_builtins[i].state.active_pack) - 1);
            }
        }
    }
}

void snow_packs_load(void)
{
    if (s_loaded) return;
    s_loaded = true;
    s_custom_count = 0;
    snow_load_bundle_json();

    NSArray *saved = [[NSUserDefaults standardUserDefaults] arrayForKey:@(SNOW_CUSTOM_KEY)];
    for (NSDictionary *entry in saved) {
        if (s_custom_count >= SNOW_MAX_PACKS) break;
        if (![entry isKindOfClass:[NSDictionary class]] || ![entry[@"name"] isKindOfClass:[NSString class]]) continue;
        snow_pack *p = &s_custom[s_custom_count++];
        memset(p, 0, sizeof(*p));
        strncpy(p->name, [entry[@"name"] UTF8String], sizeof(p->name) - 1);
        snow_state_apply_dict(&p->state, entry);
        strncpy(p->state.active_pack, p->name, sizeof(p->state.active_pack) - 1);
    }
}

size_t snow_packs_count(void)
{
    snow_packs_load();
    return s_builtin_count + s_custom_count;
}

const snow_pack *snow_packs_get(size_t index)
{
    snow_packs_load();
    if (index < s_builtin_count) return &s_builtins[index];
    if (index < s_builtin_count + s_custom_count) return &s_custom[index - s_builtin_count];
    return NULL;
}

const snow_pack *snow_packs_find(const char *name)
{
    snow_packs_load();
    if (!name) return NULL;
    for (size_t i = 0; i < s_builtin_count + s_custom_count; i++) {
        const snow_pack *p = snow_packs_get(i);
        if (p && strcasecmp(p->name, name) == 0) return p;
    }
    return NULL;
}

void snow_packs_persist_state(void)
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setBool:g_snow.infinite_jump forKey:@"infinite_jump"];
    [d setBool:g_snow.noclip forKey:@"noclip"];
    [d setBool:g_snow.invincible forKey:@"invincible"];
    [d setBool:g_snow.force_magnet forKey:@"force_magnet"];
    [d setBool:g_snow.force_jetpack forKey:@"force_jetpack"];
    [d setBool:g_snow.force_super_sneakers forKey:@"force_super_sneakers"];
    [d setBool:g_snow.force_score_multiplier forKey:@"force_score_multiplier"];
    [d setBool:g_snow.unlock_all forKey:@"unlock_all"];
    [d setBool:g_snow.coins_max forKey:@"coins_max"];
    [d setBool:g_snow.recolor_materials forKey:@"recolor_materials"];
    [d setInteger:g_snow.coins_amount forKey:@"snow.coins_amount"];
    [d setFloat:g_snow.time_scale forKey:@"snow.time_scale"];
    [d setFloat:g_snow.hue_shift forKey:@"snow.hue_shift"];
    [d setFloat:g_snow.saturation forKey:@"snow.saturation"];
    [d setFloat:g_snow.tint_alpha forKey:@"snow.tint_alpha"];
    [d synchronize];
}

bool snow_packs_apply(const char *name)
{
    const snow_pack *p = snow_packs_find(name);
    if (!p) return false;
    bool visible = g_snow.menu_visible;
    g_snow = p->state;
    g_snow.menu_visible = visible;
    strncpy(g_snow.active_pack, p->name, sizeof(g_snow.active_pack) - 1);
    g_snow.active_pack[sizeof(g_snow.active_pack) - 1] = '\0';
    snow_hooks_apply_all();
    snow_packs_persist_state();
    snow_gui_set_tint(g_snow.hue_shift, g_snow.saturation, g_snow.tint_alpha);
    snow_gui_refresh();
    return true;
}

bool snow_packs_save_custom(const char *name, const snow_state *state)
{
    snow_packs_load();
    if (!name || !*name || !state) return false;
    for (size_t i = 0; i < s_builtin_count; i++) {
        if (strcasecmp(s_builtins[i].name, name) == 0) return false;
    }
    snow_pack *dst = NULL;
    for (size_t i = 0; i < s_custom_count; i++) {
        if (strcasecmp(s_custom[i].name, name) == 0) { dst = &s_custom[i]; break; }
    }
    if (!dst) {
        if (s_custom_count >= SNOW_MAX_PACKS) return false;
        dst = &s_custom[s_custom_count++];
    }
    memset(dst, 0, sizeof(*dst));
    strncpy(dst->name, name, sizeof(dst->name) - 1);
    dst->state = *state;
    strncpy(dst->state.active_pack, dst->name, sizeof(dst->state.active_pack) - 1);
    snow_store_custom();
    return true;
}

bool snow_packs_delete_custom(const char *name)
{
    snow_packs_load();
    if (!name) return false;
    for (size_t i = 0; i < s_custom_count; i++) {
        if (strcasecmp(s_custom[i].name, name) == 0) {
            for (size_t j = i + 1; j < s_custom_count; j++) s_custom[j - 1] = s_custom[j];
            s_custom_count--;
            snow_store_custom();
            return true;
        }
    }
    return false;
}

size_t snow_packs_all(snow_pack_list *out)
{
    snow_packs_load();
    if (!out) return 0;
    out->count = 0;
    for (size_t i = 0; i < s_builtin_count + s_custom_count && out->count < SNOW_MAX_PACKS; i++) {
        const snow_pack *p = snow_packs_get(i);
        if (p) out->items[out->count++] = *p;
    }
    return out->count;
}
