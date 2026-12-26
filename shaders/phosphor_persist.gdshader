shader_type canvas_item;
render_mode unshaded, blend_disabled;

// Authentic CRT phosphor persistence pass.
// Takes max(current_frame, previous_frame * decay) so stationary lines stay at exact
// brightness (never blowing out) while moving beams leave crisp exponentially decaying trails.

uniform sampler2D current_tex : filter_linear;
uniform sampler2D prev_tex : filter_linear;
uniform float decay : hint_range(0.0, 0.99) = 0.0;

void fragment() {
	vec3 cur = texture(current_tex, UV).rgb;
	vec3 prev = texture(prev_tex, UV).rgb;
	vec3 decayed = prev * decay;
	// Subtle threshold cuts invisible dark residue so trails fade completely to pure black
	decayed *= step(vec3(0.003), decayed);
	vec3 out_col = max(cur, decayed);
	COLOR = vec4(out_col, 1.0);
}
