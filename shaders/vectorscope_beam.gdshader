shader_type canvas_item;
render_mode blend_add, unshaded;

// Vectorscope phosphor beam shader.
// Expects screen-space expanded line-segment quads built by VectorscopeRenderer:
//   UV.x = cumulative arc length (in virtual units) along the stroke
//   UV.y = signed normalized perpendicular coordinate (-1..+1 across quad width)
//   CUSTOM0.x = normalized draw progress along primitive/path (0..1)
//   CUSTOM0.y = dash density (0 = solid, >0 = dashes per unit)
//   CUSTOM0.z = half segment length / half quad width ratio (for round endcaps)
//   CUSTOM0.w = dash duty cycle (0..1, fraction lit)
//   CUSTOM1.x = trim_end cutoff for this primitive (0..1, -1 = use global)
//   CUSTOM1.y = beam width multiplier (for glow emphasis)
//   CUSTOM1.z = signed position along segment (-1..+1, used for round caps)
//   CUSTOM1.w = phase offset for marching dashes
//   COLOR = RGB beam color (can be >1.0 HDR), A = opacity (includes depth fade)

uniform float core_intensity : hint_range(0.2, 4.0) = 1.55;
uniform float halo_intensity : hint_range(0.0, 2.5) = 0.88;
uniform float core_sharpness : hint_range(1.0, 18.0) = 3.8;
uniform float halo_falloff : hint_range(1.0, 8.0) = 2.25;
uniform float hot_core_mix : hint_range(0.0, 1.0) = 0.62;
uniform float dash_softness : hint_range(0.01, 0.45) = 0.16;
uniform float flicker_amount : hint_range(0.0, 0.35) = 0.04;
uniform float time_sec = 0.0;
uniform float dash_scroll = 0.0;
uniform float global_intensity : hint_range(0.0, 3.0) = 1.0;
uniform float erase_mode = 0.0;
uniform float cool_shift_strength : hint_range(0.0, 1.0) = 0.52;
uniform float back_dim_strength : hint_range(0.0, 1.0) = 0.72;
uniform vec3 cool_tint : source_color = vec3(0.18, 0.24, 0.88);

varying vec4 v_custom0;
varying vec4 v_custom1;

void vertex() {
	v_custom0 = CUSTOM0;
	v_custom1 = CUSTOM1;
}

void fragment() {
	// v_custom0.x = progress along stroke (0..1)
	// v_custom1.x = per-primitive trim_end (0..1)
	float progress = v_custom0.x;
	float trim_end = v_custom1.x;

	float trim_mask = 1.0;
	float head_boost = 0.0;
	if (erase_mode > 0.5) {
		// Draw-through / forward erase: trim_end carries (1.0 - trim_start),
		// so as draw_t goes 1.0 -> 0.0, trim_start sweeps 0.0 -> 1.0 in the SAME direction!
		float trim_start = 1.0 - trim_end;
		if (trim_start > 0.001) {
			if (progress < trim_start) {
				discard;
			}
			float dist_to_head = progress - trim_start;
			head_boost = exp(-dist_to_head * 28.0) * 1.45;
			trim_mask = smoothstep(0.0, 0.025, dist_to_head + 0.01);
		}
	} else if (trim_end < 0.999) {
		if (progress > trim_end) {
			discard;
		}
		// Subtle bright phosphor "beam head" while drawing on!
		float dist_to_head = trim_end - progress;
		head_boost = exp(-dist_to_head * 28.0) * 1.45;
		trim_mask = smoothstep(0.0, 0.025, dist_to_head + 0.01);
	}

	// Distance from line centerline in quad space.
	// Using round endcaps at segment ends avoids harsh square joints.
	float perp = abs(UV.y);
	float cap_coord = max(abs(v_custom1.z) - 1.0, 0.0) * v_custom0.z;
	float d = sqrt(perp * perp + cap_coord * cap_coord);
	if (d > 1.0) {
		discard;
	}

	// Dash / dot pattern along arc length.
	float dash_mask = 1.0;
	float dash_freq = v_custom0.y;
	if (dash_freq > 0.001) {
		float duty = clamp(v_custom0.w, 0.05, 0.95);
		float phase = fract(UV.x * dash_freq + v_custom1.w + dash_scroll * dash_freq);
		// Soft edges on both ends of the lit dash
		float edge_in = smoothstep(0.0, dash_softness * duty, phase);
		float edge_out = 1.0 - smoothstep(duty - dash_softness * duty, duty, phase);
		dash_mask = edge_in * edge_out;
		if (dash_mask < 0.004) {
			discard;
		}
	}

	// Dual-lobe phosphor beam profile: crisp hot core + soft wide glow halo.
	float core = exp(-d * d * core_sharpness * core_sharpness * 0.55);
	float halo = pow(max(1.0 - d, 0.0), halo_falloff);

	// Subtle CRT phosphor flicker
	float flicker = 1.0 - flicker_amount * (0.5 + 0.5 * sin(time_sec * 41.0 + progress * 19.0 + UV.x * 2.3));

	vec3 base_col = COLOR.rgb;

	// Depth factor from renderer (0 = far/behind hologram, 1 = near/front)
	float depth_t = clamp(v_custom1.y, 0.0, 1.0);
	float back_amount = 1.0 - depth_t;

	// Shift back/occluded lines toward a cooler deep blue/indigo hue while keeping saturation rich
	float input_val = max(max(base_col.r, base_col.g), base_col.b);
	float input_luma = dot(base_col, vec3(0.2126, 0.7152, 0.0722));
	vec3 shifted_hue = mix(base_col, cool_tint * max(input_val, 0.15), back_amount * cool_shift_strength);

	// Respect input color luminance/value so deep blues & dark hues stay rich instead of blowing out to white!
	float brightness_scale = mix(0.22, 1.0, pow(clamp(input_val, 0.0, 1.0), 0.9));
	float depth_dim = mix(1.0, 1.0 - back_dim_strength, back_amount);

	// Hot white-core lift ONLY happens strongly on bright, near/front colors.
	// Dark/saturated colors and back-facing lines retain their true deep hue.
	float hot_gate = smoothstep(0.32, 0.98, input_luma * 0.55 + input_val * 0.45) * mix(0.25, 1.0, depth_t);
	vec3 hot_core = mix(shifted_hue, vec3(1.0, 0.98, 1.0), hot_core_mix * hot_gate * 0.65);

	float core_mix = clamp(core * 0.85 + head_boost * 0.55, 0.0, 1.0);
	vec3 beam_rgb = mix(shifted_hue, hot_core, core_mix);

	float energy = (core * core_intensity + halo * halo_intensity + head_boost * core)
		* dash_mask * trim_mask * flicker * global_intensity * brightness_scale * depth_dim;
	vec3 out_col = beam_rgb * energy * COLOR.a;

	COLOR = vec4(out_col, 1.0);
}
