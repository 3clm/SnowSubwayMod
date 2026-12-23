#include "snow_hooks.h"
#include "snow_il2cpp.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

snow_state g_snow = {
    .infinite_jump = true,
    .noclip = true,
    .invincible = true,
    .force_magnet = false,
    .force_jetpack = false,
    .force_super_sneakers = false,
    .force_score_multiplier = true,
    .unlock_all = true,
    .coins_max = true,
    .coins_amount = 999999,
    .time_scale = 1.0f,
    .hue_shift = 0.55f,
    .saturation = 1.15f,
    .tint_alpha = 0.0f,
    .recolor_materials = false,
    .menu_visible = true,
    .active_pack = "snow classic"
};

typedef struct {
    float r, g, b, a;
} snow_color;

#define SNOW_MAX_SAVED 256

/* Boxed IL2CPP value types carry the Il2CppObject header (klass, monitor). */
#define SNOW_UNBOX(p) ((void *)((uint8_t *)(p) + 2 * sizeof(void *)))

typedef struct {
    MethodInfo *method;
    Il2CppMethodPointer orig;
    char group[24];
} saved_method;

static saved_method s_saved[SNOW_MAX_SAVED];
static size_t s_saved_count = 0;
static bool s_installed = false;
static Il2CppObject *s_player_instance = NULL;
static uint32_t s_tick = 0;

static Il2CppMethodPointer orig_named(const char *name)
{
    for (size_t i = 0; i < s_saved_count; i++) {
        if (snow_api.method_get_name(s_saved[i].method) &&
            strcmp(snow_api.method_get_name(s_saved[i].method), name) == 0)
            return s_saved[i].orig;
    }
    return NULL;
}

static bool contains_ci(const char *haystack, const char *needle)
{
    if (!haystack || !needle || !*needle) return true;
    size_t n = strlen(needle);
    for (const char *p = haystack; *p; p++) {
        size_t i = 0;
        for (; i < n; i++) {
            char a = p[i], b = needle[i];
            if (!a) break;
            if (a >= 'A' && a <= 'Z') a = (char)(a + ('a' - 'A'));
            if (b >= 'A' && b <= 'Z') b = (char)(b + ('a' - 'A'));
            if (a != b) break;
        }
        if (i == n) return true;
    }
    return false;
}

static snow_color hsv_to_rgb(float h, float s, float v)
{
    h = fmodf(h, 1.0f);
    if (h < 0.0f) h += 1.0f;
    if (s < 0.0f) s = 0.0f;
    if (s > 2.0f) s = 2.0f;
    float i = floorf(h * 6.0f);
    float f = h * 6.0f - i;
    float p = v * (1.0f - s > 0.0f ? (1.0f - s) : 0.0f);
    float q = v * (1.0f - f * s > 0.0f ? (1.0f - f * s) : 0.0f);
    float t = v * (1.0f - (1.0f - f) * s > 0.0f ? (1.0f - (1.0f - f) * s) : 0.0f);
    snow_color c = { v, t, p, 1.0f };
    switch (((int)i) % 6) {
        case 0: c = (snow_color){ v, t, p, 1.0f }; break;
        case 1: c = (snow_color){ q, v, p, 1.0f }; break;
        case 2: c = (snow_color){ p, v, t, 1.0f }; break;
        case 3: c = (snow_color){ p, q, v, 1.0f }; break;
        case 4: c = (snow_color){ t, p, v, 1.0f }; break;
        default: c = (snow_color){ v, p, q, 1.0f }; break;
    }
    return c;
}

static void rgb_to_hsv(float r, float g, float b, float *h, float *s, float *v)
{
    float max = r > g ? (r > b ? r : b) : (g > b ? g : b);
    float min = r < g ? (r < b ? r : b) : (g < b ? g : b);
    float d = max - min;
    *v = max;
    *s = max > 0.0001f ? d / max : 0.0f;
    if (d < 0.0001f) { *h = 0.0f; return; }
    if (max == r) *h = fmodf((g - b) / d, 6.0f) / 6.0f;
    else if (max == g) *h = ((b - r) / d + 2.0f) / 6.0f;
    else *h = ((r - g) / d + 4.0f) / 6.0f;
    if (*h < 0) *h += 1.0f;
}

/* ------------------------------------------------------------------ hooks */

static void snow_clear_jump_fields(Il2CppObject *obj)
{
    if (!obj) return;
    const Il2CppClass *klass = snow_api.object_get_class(obj);
    if (!klass) return;
    void *iter = NULL;
    const FieldInfo *f;
    while ((f = snow_api.class_get_fields(klass, &iter)) != NULL) {
        if (snow_api.field_is_static(f)) continue;
        const char *name = snow_api.field_get_name(f);
        if (!name) continue;
        const Il2CppType *t = snow_api.field_get_type(f);
        const char *tname = t ? snow_api.type_get_name(t) : NULL;
        if (!tname) continue;
        if (strcmp(tname, "System.Int32") == 0 &&
            (contains_ci(name, "jumpcount") || contains_ci(name, "jumpmax") ||
             contains_ci(name, "airjump") || contains_ci(name, "jumpphase"))) {
            int32_t zero = 0;
            snow_api.field_set_value(obj, f, &zero);
        } else if (strcmp(tname, "System.Boolean") == 0 &&
                   (contains_ci(name, "canjump") || contains_ci(name, "isjumping") ||
                    contains_ci(name, "isgrounded"))) {
            bool val = contains_ci(name, "isgrounded") ? false : true;
            snow_api.field_set_value(obj, f, &val);
        }
        snow_api.il2cpp_free((void *)tname);
    }
}

static bool snow_hook_can_jump(void *self)
{
    return g_snow.infinite_jump ? true : false;
}

static void snow_hook_jump(void *self)
{
    s_player_instance = (Il2CppObject *)self;
    if (g_snow.infinite_jump) snow_clear_jump_fields(s_player_instance);
}

static void snow_hook_block(void *self)
{
    (void)self;
    /* Active only while noclip/invincible; deliberately suppresses the hit. */
}

static void snow_hook_set_timeScale(float value)
{
    Il2CppMethodPointer orig = orig_named("set_timeScale");
    if (orig) ((void (*)(float))orig)(value * g_snow.time_scale);
}

static float snow_hook_get_timeScale(void)
{
    Il2CppMethodPointer orig = orig_named("get_timeScale");
    float base = orig ? ((float (*)(void))orig)() : 1.0f;
    return base * g_snow.time_scale;
}

static bool key_is_coin(const char *k)
{
    return contains_ci(k, "coin") || contains_ci(k, "score") ||
           contains_ci(k, "highscore") || contains_ci(k, "best") ||
           contains_ci(k, "money") || contains_ci(k, "currency") ||
           contains_ci(k, "gem") || contains_ci(k, "key");
}

static bool key_is_unlock(const char *k)
{
    return contains_ci(k, "unlock") || contains_ci(k, "owned") ||
           contains_ci(k, "purchased") || contains_ci(k, "character") ||
           contains_ci(k, "board") || contains_ci(k, "powerup") ||
           contains_ci(k, "hover") || contains_ci(k, "skin") ||
           contains_ci(k, "secret") || contains_ci(k, "item");
}

static int32_t snow_hook_prefs_get_int(Il2CppString *key, int32_t def)
{
    char *k = snow_utf8_from_il2cpp(key);
    Il2CppMethodPointer orig = orig_named("GetInt");
    if (k) {
        if (g_snow.unlock_all && key_is_unlock(k)) { free(k); return 1; }
        if (g_snow.coins_max && key_is_coin(k)) { free(k); return g_snow.coins_amount; }
        free(k);
    }
    return orig ? ((int32_t (*)(Il2CppString *, int32_t))orig)(key, def) : def;
}

static void snow_hook_prefs_set_int(Il2CppString *key, int32_t value)
{
    char *k = snow_utf8_from_il2cpp(key);
    Il2CppMethodPointer orig = orig_named("SetInt");
    if (k) {
        if (g_snow.unlock_all && key_is_unlock(k)) value = 1;
        else if (g_snow.coins_max && key_is_coin(k)) value = g_snow.coins_amount;
        free(k);
    }
    if (orig) ((void (*)(Il2CppString *, int32_t))orig)(key, value);
}

static float snow_hook_prefs_get_float(Il2CppString *key, float def)
{
    char *k = snow_utf8_from_il2cpp(key);
    Il2CppMethodPointer orig = orig_named("GetFloat");
    if (k) {
        if (g_snow.unlock_all && key_is_unlock(k)) { free(k); return 1.0f; }
        if (g_snow.coins_max && key_is_coin(k)) { free(k); return (float)g_snow.coins_amount; }
        free(k);
    }
    return orig ? ((float (*)(Il2CppString *, float))orig)(key, def) : def;
}

static void snow_hook_prefs_set_float(Il2CppString *key, float value)
{
    char *k = snow_utf8_from_il2cpp(key);
    Il2CppMethodPointer orig = orig_named("SetFloat");
    if (k) {
        if (g_snow.unlock_all && key_is_unlock(k)) value = 1.0f;
        else if (g_snow.coins_max && key_is_coin(k)) value = (float)g_snow.coins_amount;
        free(k);
    }
    if (orig) ((void (*)(Il2CppString *, float))orig)(key, value);
}

static void snow_hook_add_coins(void *self, int32_t amount)
{
    (void)amount;
    MethodInfo *self_method = NULL;
    for (size_t i = 0; i < s_saved_count; i++) {
        if (strcmp(s_saved[i].group, "coins") == 0) {
            self_method = s_saved[i].method;
            break;
        }
    }
    const char *name = self_method ? snow_api.method_get_name(self_method) : NULL;
    Il2CppMethodPointer orig = name ? orig_named(name) : NULL;
    if (orig) ((void (*)(void *, int32_t))orig)(self, g_snow.coins_amount);
}

static bool snow_hook_is_unlocked(void *self)
{
    (void)self;
    return true;
}

static void snow_hook_buy_noop(void *self)
{
    (void)self;
}

/* ------------------------------------------------------------ collection */

typedef struct {
    const char *ns;
    const char *name;
    const Il2CppClass **out;
} class_find_ctx;

static bool find_class_by_full_name(const Il2CppClass *c, void *raw)
{
    class_find_ctx *ctx = (class_find_ctx *)raw;
    const char *name = snow_api.class_get_name(c);
    const char *ns = snow_api.class_get_namespace(c);
    if (name && ns && strcmp(name, ctx->name) == 0 && strcmp(ns, ctx->ns) == 0) {
        *ctx->out = c;
        return false;
    }
    return true;
}

static void save_method(MethodInfo *m, const char *group)
{
    if (!m || !m->methodPointer || s_saved_count >= SNOW_MAX_SAVED) return;
    for (size_t i = 0; i < s_saved_count; i++) {
        if (s_saved[i].method == m) return;
    }
    s_saved[s_saved_count].method = m;
    s_saved[s_saved_count].orig = m->methodPointer;
    strncpy(s_saved[s_saved_count].group, group, sizeof(s_saved[s_saved_count].group) - 1);
    s_saved[s_saved_count].group[sizeof(s_saved[s_saved_count].group) - 1] = '\0';
    s_saved_count++;
}

static bool collect_hooks_visitor(const Il2CppClass *klass, void *ctx)
{
    (void)ctx;
    const char *cname = snow_api.class_get_name(klass);
    const char *ns = snow_api.class_get_namespace(klass);
    if (!cname || !ns) return true;

    bool is_prefs = strcmp(cname, "PlayerPrefs") == 0 && strcmp(ns, "UnityEngine") == 0;
    bool is_time = strcmp(cname, "Time") == 0 && strcmp(ns, "UnityEngine") == 0;
    bool is_player = contains_ci(cname, "PlayerController") || contains_ci(cname, "Player");

    void *iter = NULL;
    const MethodInfo *m;
    while ((m = snow_api.class_get_methods(klass, &iter)) != NULL) {
        const char *name = snow_api.method_get_name(m);
        if (!name) continue;
        int params = (int)snow_api.method_get_param_count(m);

        if (is_prefs && params == 2) {
            if (strcmp(name, "GetInt") == 0) save_method((MethodInfo *)m, "prefs");
            else if (strcmp(name, "SetInt") == 0) save_method((MethodInfo *)m, "prefs");
            else if (strcmp(name, "GetFloat") == 0) save_method((MethodInfo *)m, "prefs");
            else if (strcmp(name, "SetFloat") == 0) save_method((MethodInfo *)m, "prefs");
        } else if (is_time && params <= 1) {
            if (strcmp(name, "set_timeScale") == 0) save_method((MethodInfo *)m, "time_set");
            else if (strcmp(name, "get_timeScale") == 0) save_method((MethodInfo *)m, "time_get");
        } else if (strcmp(name, "CanJump") == 0 || strcmp(name, "get_CanJump") == 0) {
            save_method((MethodInfo *)m, "jump");
        } else if ((strcmp(name, "Jump") == 0 || strcmp(name, "StartJump") == 0 ||
                    strcmp(name, "DoJump") == 0) && is_player) {
            save_method((MethodInfo *)m, "jump_action");
        } else if (strcmp(name, "HitObstacle") == 0 || strcmp(name, "OnHitObstacle") == 0 ||
                   strcmp(name, "Crash") == 0 || strcmp(name, "Die") == 0 ||
                   strcmp(name, "KillPlayer") == 0 || strcmp(name, "GameOver") == 0 ||
                   strcmp(name, "TakeDamage") == 0 ||
                   ((strcmp(name, "OnCollisionEnter") == 0 ||
                     strcmp(name, "OnTriggerEnter") == 0) && is_player)) {
            save_method((MethodInfo *)m, "block");
        } else if (strcmp(name, "SetCoins") == 0 || strcmp(name, "AddCoins") == 0 ||
                   strcmp(name, "CollectCoin") == 0) {
            if (params == 1) save_method((MethodInfo *)m, "coins");
        } else if (strcmp(name, "IsUnlocked") == 0 ||
                   strcmp(name, "IsCharacterUnlocked") == 0 ||
                   strcmp(name, "IsBoardUnlocked") == 0 ||
                   strcmp(name, "IsPurchased") == 0) {
            save_method((MethodInfo *)m, "is_unlocked");
        } else if (strcmp(name, "UnlockCharacter") == 0 ||
                   strcmp(name, "BuyCharacter") == 0 ||
                   strcmp(name, "UnlockBoard") == 0 ||
                   strcmp(name, "BuyBoard") == 0 ||
                   strcmp(name, "Purchase") == 0 ||
                   strcmp(name, "Unlock") == 0) {
            save_method((MethodInfo *)m, "buy");
        }
    }
    return true;
}

/* --------------------------------------------------------- patch control */

static void sync_patches(void)
{
    bool patch_jump = g_snow.infinite_jump;
    bool patch_block = g_snow.noclip || g_snow.invincible;
    bool patch_prefs = g_snow.unlock_all || g_snow.coins_max;
    bool patch_coins = g_snow.coins_max;
    bool patch_unlock = g_snow.unlock_all;

    for (size_t i = 0; i < s_saved_count; i++) {
        saved_method *s = &s_saved[i];
        const char *name = snow_api.method_get_name(s->method);
        void *replacement = NULL;
        bool active = false;

        if (strcmp(s->group, "jump") == 0) {
            active = patch_jump;
            replacement = snow_hook_can_jump;
        } else if (strcmp(s->group, "jump_action") == 0) {
            active = patch_jump;
            replacement = snow_hook_jump;
        } else if (strcmp(s->group, "block") == 0) {
            active = patch_block;
            replacement = snow_hook_block;
        } else if (strcmp(s->group, "time_set") == 0) {
            active = true;
            replacement = snow_hook_set_timeScale;
        } else if (strcmp(s->group, "time_get") == 0) {
            active = true;
            replacement = snow_hook_get_timeScale;
        } else if (strcmp(s->group, "prefs") == 0) {
            active = patch_prefs;
            if (strcmp(name, "GetInt") == 0) replacement = snow_hook_prefs_get_int;
            else if (strcmp(name, "SetInt") == 0) replacement = snow_hook_prefs_set_int;
            else if (strcmp(name, "GetFloat") == 0) replacement = snow_hook_prefs_get_float;
            else if (strcmp(name, "SetFloat") == 0) replacement = snow_hook_prefs_set_float;
        } else if (strcmp(s->group, "coins") == 0) {
            active = patch_coins;
            replacement = snow_hook_add_coins;
        } else if (strcmp(s->group, "is_unlocked") == 0) {
            active = patch_unlock;
            replacement = snow_hook_is_unlocked;
        } else if (strcmp(s->group, "buy") == 0) {
            active = patch_unlock;
            replacement = snow_hook_buy_noop;
        }

        s->method->methodPointer = (active && replacement)
                                       ? (Il2CppMethodPointer)replacement : s->orig;
    }
}

static void capture_player_instance(Il2CppObject *obj, const Il2CppClass *klass, void *ctx)
{
    (void)ctx;
    const char *name = snow_api.class_get_name(klass);
    if (!name || s_player_instance) return;
    if (contains_ci(name, "PlayerController") || contains_ci(name, "Player"))
        s_player_instance = obj;
}

/* --------------------------------------------------------------- public */

bool snow_hooks_install(void)
{
    if (!snow_il2cpp_ready()) return false;
    if (s_installed) { sync_patches(); return true; }
    s_saved_count = 0;
    snow_il2cpp_each_class(collect_hooks_visitor, NULL);
    s_installed = s_saved_count > 0;
    snow_il2cpp_each_unity_instance(capture_player_instance, NULL);
    sync_patches();
    snow_hooks_apply_all();
    return s_installed;
}

void snow_hooks_apply_time(void)
{
    if (!snow_il2cpp_ready()) return;
    MethodInfo *set_ts = snow_il2cpp_find_method("UnityEngine.Time", NULL, "set_timeScale", 1);
    if (!set_ts) return;
    Il2CppMethodPointer fn = set_ts->methodPointer;
    if (fn) ((void (*)(float))fn)(1.0f);
}

void snow_hooks_apply_colors(void)
{
    if (!snow_il2cpp_ready()) return;
    snow_color c = hsv_to_rgb(g_snow.hue_shift, g_snow.saturation, 1.0f);

    MethodInfo *set_ambient = snow_il2cpp_find_method("UnityEngine.RenderSettings", NULL,
                                                      "set_ambientLight", 1);
    if (set_ambient)
        snow_api.runtime_invoke(set_ambient, NULL, (void *[]){ &c }, NULL);

    MethodInfo *get_main = snow_il2cpp_find_method("UnityEngine.Camera", NULL, "get_main", 0);
    MethodInfo *set_bg = snow_il2cpp_find_method("UnityEngine.Camera", NULL,
                                                 "set_backgroundColor", 1);
    if (get_main && set_bg) {
        Il2CppObject *cam = (Il2CppObject *)snow_api.runtime_invoke(get_main, NULL, NULL, NULL);
        if (cam) snow_api.runtime_invoke(set_bg, cam, (void *[]){ &c }, NULL);
    }

    if (!g_snow.recolor_materials) return;

    MethodInfo *prop_to_id = snow_il2cpp_find_method("UnityEngine.Shader", NULL,
                                                     "PropertyToID", 1);
    MethodInfo *find_all = snow_il2cpp_find_method("UnityEngine.Resources", NULL,
                                                   "FindObjectsOfTypeAll", 1);
    MethodInfo *get_color = snow_il2cpp_find_method("UnityEngine.Material", NULL,
                                                    "get_color", 0);
    MethodInfo *set_color = snow_il2cpp_find_method("UnityEngine.Material", NULL,
                                                    "SetColor", 2);
    if (!prop_to_id || !find_all || !get_color || !set_color) return;

    Il2CppString *prop = snow_il2cpp_string("_Color");
    Il2CppObject *id_obj = snow_api.runtime_invoke(prop_to_id, NULL, (void *[]){ &prop }, NULL);
    if (!id_obj) return;
    int32_t color_id = *(int32_t *)SNOW_UNBOX(id_obj);

    const Il2CppClass *mat_class = NULL;
    class_find_ctx cf = { "UnityEngine", "Material", &mat_class };
    snow_il2cpp_each_class(find_class_by_full_name, &cf);
    if (!mat_class) return;

    Il2CppObject *mat_type = snow_api.type_get_object(snow_api.class_get_type(mat_class));
    if (!mat_type) return;
    Il2CppObject *mats = snow_api.runtime_invoke(find_all, NULL, (void *[]){ &mat_type }, NULL);
    if (!mats) return;

    Il2CppArray *arr = (Il2CppArray *)mats;
    il2cpp_array_size_t len = snow_api.array_length(arr);
    for (il2cpp_array_size_t i = 0; i < len; i++) {
        Il2CppObject *mat = (Il2CppObject *)snow_api.array_get_element(arr, i);
        if (!mat) continue;
        Il2CppObject *boxed = snow_api.runtime_invoke(get_color, mat, NULL, NULL);
        if (!boxed) continue;
        snow_color *cur = (snow_color *)SNOW_UNBOX(boxed);
        float h, s, v;
        rgb_to_hsv(cur->r, cur->g, cur->b, &h, &s, &v);
        snow_color shifted = hsv_to_rgb(h + g_snow.hue_shift,
                                        s * g_snow.saturation, v);
        snow_api.runtime_invoke(set_color, mat, (void *[]){ &color_id, &shifted }, NULL);
    }
}

static void apply_fields_to_instance(Il2CppObject *obj, const Il2CppClass *klass, void *raw)
{
    (void)raw;
    const char *cname = snow_api.class_get_name(klass);
    if (!cname) return;
    bool interesting = contains_ci(cname, "Character") || contains_ci(cname, "Board") ||
                       contains_ci(cname, "PowerUp") || contains_ci(cname, "Store") ||
                       contains_ci(cname, "Shop") || contains_ci(cname, "Inventory") ||
                       contains_ci(cname, "Player") || contains_ci(cname, "Progress") ||
                       contains_ci(cname, "Data") || contains_ci(cname, "Save") ||
                       contains_ci(cname, "Profile") || contains_ci(cname, "GameController");
    if (!interesting) return;

    void *iter = NULL;
    const FieldInfo *f;
    while ((f = snow_api.class_get_fields(klass, &iter)) != NULL) {
        const char *fname = snow_api.field_get_name(f);
        const Il2CppType *t = snow_api.field_get_type(f);
        const char *tname = t ? snow_api.type_get_name(t) : NULL;
        if (!fname || !tname) { snow_api.il2cpp_free((void *)tname); continue; }
        bool is_static = snow_api.field_is_static(f);

        if (g_snow.unlock_all && strcmp(tname, "System.Boolean") == 0 &&
            (contains_ci(fname, "unlock") || contains_ci(fname, "owned") ||
             contains_ci(fname, "purchased") || contains_ci(fname, "available") ||
             contains_ci(fname, "bought"))) {
            bool yes = true;
            if (is_static) snow_api.field_static_set_value(f, &yes);
            else snow_api.field_set_value(obj, f, &yes);
        } else if (g_snow.coins_max && strcmp(tname, "System.Int32") == 0 &&
                   (contains_ci(fname, "coin") || contains_ci(fname, "score") ||
                    contains_ci(fname, "gem") || contains_ci(fname, "money") ||
                    contains_ci(fname, "currency"))) {
            int32_t val = g_snow.coins_amount;
            if (is_static) snow_api.field_static_set_value(f, &val);
            else snow_api.field_set_value(obj, f, &val);
        } else if (g_snow.coins_max && strcmp(tname, "System.Int64") == 0 &&
                   (contains_ci(fname, "coin") || contains_ci(fname, "score"))) {
            int64_t val = g_snow.coins_amount;
            if (is_static) snow_api.field_static_set_value(f, &val);
            else snow_api.field_set_value(obj, f, &val);
        } else if (g_snow.force_score_multiplier && strcmp(tname, "System.Single") == 0 &&
                   contains_ci(fname, "multiplier")) {
            float val = 2.0f;
            if (is_static) snow_api.field_static_set_value(f, &val);
            else snow_api.field_set_value(obj, f, &val);
        }
        snow_api.il2cpp_free((void *)tname);
    }
}

void snow_hooks_apply_unlocks(void)
{
    if (!snow_il2cpp_ready() || (!g_snow.unlock_all && !g_snow.coins_max)) return;
    snow_il2cpp_each_unity_instance(apply_fields_to_instance, NULL);
}

static void invoke_named_on_player(const char *name, int param_count)
{
    MethodInfo *m = snow_il2cpp_find_method(NULL, NULL, name, param_count);
    if (!m) return;
    void *params[2] = { NULL, NULL };
    snow_api.runtime_invoke(m, s_player_instance, param_count > 0 ? params : NULL, NULL);
}

void snow_hooks_apply_powerups(void)
{
    if (!snow_il2cpp_ready()) return;
    if (g_snow.force_magnet) {
        invoke_named_on_player("ActivateMagnet", 0);
        invoke_named_on_player("StartMagnet", 0);
        invoke_named_on_player("ActivatePowerUp", 0);
    }
    if (g_snow.force_jetpack) {
        invoke_named_on_player("ActivateJetpack", 0);
        invoke_named_on_player("StartJetpack", 0);
        invoke_named_on_player("ActivatePowerUp", 0);
    }
    if (g_snow.force_super_sneakers) {
        invoke_named_on_player("ActivateSuperSneakers", 0);
        invoke_named_on_player("ActivatePowerUp", 0);
    }
    if (g_snow.force_score_multiplier) {
        invoke_named_on_player("ActivateScoreMultiplier", 0);
        invoke_named_on_player("StartDoubleScore", 0);
    }
}

void snow_hooks_trigger_jump(void)
{
    if (!snow_il2cpp_ready()) return;
    MethodInfo *jump = snow_il2cpp_find_method("Player", NULL, "Jump", -1);
    if (!jump) jump = snow_il2cpp_find_method(NULL, NULL, "Jump", 0);
    if (!jump) return;
    int n = (int)snow_api.method_get_param_count(jump);
    void *params[4] = { NULL, NULL, NULL, NULL };
    snow_api.runtime_invoke(jump, s_player_instance, n > 0 && n <= 4 ? params : NULL, NULL);
    snow_clear_jump_fields(s_player_instance);
}

void snow_hooks_apply_all(void)
{
    sync_patches();
    snow_hooks_apply_time();
    snow_hooks_apply_colors();
    snow_hooks_apply_unlocks();
    snow_hooks_apply_powerups();
}

void snow_hooks_tick(void)
{
    if (!snow_il2cpp_ready() || !s_installed) return;
    s_tick++;
    if (s_tick % 10 == 0) snow_hooks_apply_time();
    if (s_tick % 15 != 0) return;
    if (g_snow.unlock_all || g_snow.coins_max) snow_hooks_apply_unlocks();
    if (g_snow.force_magnet || g_snow.force_jetpack ||
        g_snow.force_super_sneakers || g_snow.force_score_multiplier)
        snow_hooks_apply_powerups();
    if (g_snow.recolor_materials) snow_hooks_apply_colors();
}
