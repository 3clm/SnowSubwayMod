#ifndef SNOW_HOOKS_H
#define SNOW_HOOKS_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct snow_state {
    bool infinite_jump;
    bool noclip;
    bool invincible;
    bool force_magnet;
    bool force_jetpack;
    bool force_super_sneakers;
    bool force_score_multiplier;
    bool unlock_all;
    bool coins_max;
    int32_t coins_amount;
    float time_scale;          /* 0.05 .. 5.0 */
    float hue_shift;           /* 0.0 .. 1.0 */
    float saturation;          /* 0.0 .. 2.0 */
    float tint_alpha;          /* 0.0 .. 1.0 */
    bool recolor_materials;
    bool menu_visible;
    char active_pack[64];
} snow_state;

extern snow_state g_snow;

bool snow_hooks_install(void);
void snow_hooks_tick(void);
void snow_hooks_apply_all(void);
void snow_hooks_apply_time(void);
void snow_hooks_apply_colors(void);
void snow_hooks_apply_unlocks(void);
void snow_hooks_apply_powerups(void);
void snow_hooks_trigger_jump(void);

#ifdef __cplusplus
}
#endif

#endif /* SNOW_HOOKS_H */
