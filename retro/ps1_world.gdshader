shader_type spatial;
// Desktop exterior surfaces share the PS1 projection and add storm shading.
render_mode diffuse_lambert, specular_schlick_ggx;

#define PS1_STORM_SURFACE
#include "res://retro/ps1_surface.gdshaderinc"
