// See-through wireframe (lines only, additive) with a brightness pulse.
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

#define SEE_THROUGH
#include "wire_pulse.gdshaderinc"
