#ifndef SNOW_GUI_H
#define SNOW_GUI_H

#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

void snow_gui_present(void);
void snow_gui_set_visible(bool visible);
void snow_gui_refresh(void);
void snow_gui_set_tint(float hue, float saturation, float alpha);

#ifdef __cplusplus
}
#endif

#endif /* SNOW_GUI_H */
