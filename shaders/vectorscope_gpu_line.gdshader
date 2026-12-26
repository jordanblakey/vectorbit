shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_test_disabled;

// Lightweight GPU wireframe shader for comparing GPU-instanced MultiMesh & high-tri single meshes
// against the CPU-projected VectorscopeRenderer. Works cleanly in gl_compatibility / WebGL2.

uniform float intensity : hint_range(0.1, 4.0) = 1.6;
uniform vec4 tint_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);

void fragment() {
	vec3 col = COLOR.rgb * tint_color.rgb * intensity;
	ALBEDO = col;
	ALPHA = COLOR.a * tint_color.a;
}
