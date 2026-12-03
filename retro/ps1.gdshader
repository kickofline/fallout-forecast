shader_type spatial;
// PS1-style surface with a coarse screen grid, nearest sampling and optional
// affine UVs. RetroScreen uses this for dry props, actors and viewmodels.
render_mode diffuse_lambert, specular_schlick_ggx;

#include "res://retro/ps1_surface.gdshaderinc"
