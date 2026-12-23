#ifndef SNOW_PACKS_H
#define SNOW_PACKS_H

#include <stdbool.h>
#include <stddef.h>
#include "snow_hooks.h"

#ifdef __cplusplus
extern "C" {
#endif

#define SNOW_MAX_PACKS 32

typedef struct snow_pack {
    char name[48];
    snow_state state;
} snow_pack;

typedef struct snow_pack_list {
    snow_pack items[SNOW_MAX_PACKS];
    size_t count;
} snow_pack_list;

void snow_packs_load(void);
size_t snow_packs_count(void);
const snow_pack *snow_packs_get(size_t index);
const snow_pack *snow_packs_find(const char *name);
bool snow_packs_apply(const char *name);
void snow_packs_persist_state(void);
bool snow_packs_save_custom(const char *name, const snow_state *state);
bool snow_packs_delete_custom(const char *name);
size_t snow_packs_all(snow_pack_list *out);

#ifdef __cplusplus
}
#endif

#endif /* SNOW_PACKS_H */
