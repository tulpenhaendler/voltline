// See-through wireframe: lines only, additive, no depth write.
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

#define SEE_THROUGH
#include "wire.gdshaderinc"
