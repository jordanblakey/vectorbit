shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_test_disabled, depth_draw_never, skip_vertex_transform;

// True GPU-instanced Vectorscope Phosphor Beam Shader (matches vectorscope_beam.gdshader).
// Renders thousands of 3D polyhedra in ONE MultiMesh draw call with:
//   - Screen-space expanded beam quads (consistent crisp thickness & round caps)
//   - Exact per-edge face-occlusion dimming (bright front/silhouette, deep saturated back edges)
//   - Dual-lobe SDF phosphor profile (hot white-tinted core + soft colored halo)
//   - Subtle phosphor flicker
//
// Vertex attribute encoding (built by SpaceWorld._build_unit_ico_beam_mesh):
//   VERTEX           = this edge endpoint (local space)
//   NORMAL           = other edge endpoint (local space)
//   TANGENT          = adjacent face normal #0 (local space)
//   BINORMAL / UV2   = adjacent face normal #1 exact raw floats: UV2 = (n1.x, n1.y), sign(n1.z) in tangent sign
//   UV               = (end_sign: -1/+1, perp_sign: -1/+1)
//   INSTANCE_CUSTOM  = (r, g, b, alpha) beam color per instance

uniform float core_intensity : hint_range(0.2, 4.0) = 2.5;
uniform float halo_intensity : hint_range(0.0, 2.5) = 0.5;
uniform float core_sharpness : hint_range(1.0, 18.0) = 3.8;
uniform float halo_falloff : hint_range(1.0, 8.0) = 2.25;
uniform float hot_core_mix : hint_range(0.0, 1.0) = 0.62;
uniform float flicker_amount : hint_range(0.0, 0.35) = 0.1;
uniform float occluded_brightness : hint_range(0.05, 1.0) = 0.26;
uniform float occluded_alpha : hint_range(0.1, 1.0) = 1.0;
uniform float min_px_atten : hint_range(0.05, 1.0) = 0.075;
uniform float dist_atten_scale : hint_range(0.0, 1.0) = 0.45;
uniform float base_line_width : hint_range(0.2, 4.0) = 0.5;
uniform float cap_scale : hint_range(0.0, 1.0) = 0.45;
uniform float pass_mode : hint_range(-1.0, 1.0) = 0.0; // -1 = back hemisphere, +1 = front hemisphere
uniform float res_scale : hint_range(0.25, 4.0) = 1.0;
uniform float time_sec = 0.0;

varying vec3 v_beam_col;
varying float v_beam_alpha;
varying float v_perp;
varying float v_cap_coord;
varying float v_cap_ratio;
varying float v_vis;
varying float v_seed;
varying float v_px_atten;

void vertex() {
	vec3 world_this = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 world_other = (MODEL_MATRIX * vec4(NORMAL, 1.0)).xyz;
	vec3 world_mid = 0.5 * (world_this + world_other);

	// Transform view-space positions
	vec4 vp_this = VIEW_MATRIX * vec4(world_this, 1.0);
	vec4 vp_other = VIEW_MATRIX * vec4(world_other, 1.0);

	// Discard edges entirely behind camera near plane
	float near_z = -1.2;
	if (vp_this.z > near_z && vp_other.z > near_z) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
		v_beam_alpha = 0.0;
		v_perp = 0.0;
		v_cap_coord = 0.0;
		v_cap_ratio = 1.0;
		v_vis = 0.0;
		v_beam_col = vec3(0.0);
		v_seed = 0.0;
		v_px_atten = 0.0;
	} else {
		// Simple near-plane clip for edges straddling the lens
		if (vp_this.z > near_z) {
			float t = (near_z - vp_this.z) / (vp_other.z - vp_this.z);
			vp_this = mix(vp_this, vp_other, clamp(t, 0.0, 1.0));
		} else if (vp_other.z > near_z) {
			float t = (near_z - vp_other.z) / (vp_this.z - vp_other.z);
			vp_other = mix(vp_other, vp_this, clamp(t, 0.0, 1.0));
		}

		vec4 clip_this = PROJECTION_MATRIX * vp_this;
		vec4 clip_other = PROJECTION_MATRIX * vp_other;

		vec2 ndc_this = clip_this.xy / max(clip_this.w, 0.0001);
		vec2 ndc_other = clip_other.xy / max(clip_other.w, 0.0001);

		vec2 vp_size = max(VIEWPORT_SIZE, vec2(1.0));
		vec2 px_this = ndc_this * vp_size * 0.5;
		vec2 px_other = ndc_other * vp_size * 0.5;

		// Consistent tangent direction from end 0 (-1) to end 1 (+1)
		float end_sign = UV.x;
		float perp_sign = UV.y;
		vec2 dir_px = (end_sign > 0.0) ? (px_this - px_other) : (px_other - px_this);
		float seg_len_px = length(dir_px);
		vec2 tangent = (seg_len_px > 0.001) ? (dir_px / seg_len_px) : vec2(1.0, 0.0);
		vec2 normal_px = vec2(-tangent.y, tangent.x);

		// Perspective width scaling matching VectorscopeRenderer (icosahedron width_mult = 0.85)
		float cam_dist = max(-vp_this.z, 6.0);
		float width_mult = 1.25;

		// Resolution-scaled additive-overlap attenuation: when all 30 edges of a distant
		// icosahedron collapse into a few pixels, conserve energy so they stay richly colored
		// instead of stacking into a white orb.
		float rs = max(res_scale, 0.25);
		float px_atten = smoothstep(2.0 * rs, 34.0 * rs, seg_len_px);
		float dist_atten = 1.0 - smoothstep(2500.0, 22000.0, cam_dist) * dist_atten_scale;
		float energy_comp = mix(min_px_atten, 1.0, px_atten) * dist_atten;

		// Exact face-occlusion check on the GPU (both normals are exact raw floats — no sRGB corruption!)
		// Note: in Godot 4 spatial shaders, cross(NORMAL, TANGENT) * tangent.w = BINORMAL, so recover sign from:
		vec3 n0 = normalize((MODEL_MATRIX * vec4(TANGENT, 0.0)).xyz);
		float n1_z_sign = (dot(cross(NORMAL, TANGENT), BINORMAL) < 0.0) ? -1.0 : 1.0;
		float n1_z = n1_z_sign * sqrt(max(1.0 - dot(UV2, UV2), 0.0));
		vec3 n1_local = vec3(UV2.x, UV2.y, n1_z);
		vec3 n1 = normalize((MODEL_MATRIX * vec4(n1_local, 0.0)).xyz);
		vec3 to_cam = CAMERA_POSITION_WORLD - world_mid;
		float ndv = max(dot(n0, to_cam), dot(n1, to_cam));
		float vis = smoothstep(-0.06, 0.14, ndv);
		width_mult *= mix(0.82, 1.0, vis);

		// Apply generous minimum phosphor width floor so blend_mix beams never turn sub-pixel thin
		float min_half_w = 2.6 * max(res_scale, 0.25);
		float raw_half_w = base_line_width * width_mult * clamp(28.0 / cam_dist, 0.85, 2.4) * max(res_scale, 0.25);
		float half_w = max(raw_half_w, min_half_w);

		// Slightly tighter endcap extension so edges meeting at a vertex
		// stay smoothly joined without flaring into harsh white pinpoints.
		vec2 offset_px = normal_px * (perp_sign * half_w) + tangent * (end_sign * half_w * cap_scale);
		vec2 offset_ndc = (offset_px / (vp_size * 0.5)) * clip_this.w;

		POSITION = vec4(clip_this.xy + offset_ndc, clip_this.z, clip_this.w);

		float cap_ratio = (seg_len_px * 0.5) / max(half_w, 0.001);
		v_cap_ratio = cap_ratio;
		v_cap_coord = end_sign * (1.0 + cap_scale / max(cap_ratio, 0.001));
		v_perp = perp_sign;
		v_vis = vis;
		v_beam_col = INSTANCE_CUSTOM.rgb;
		v_beam_alpha = INSTANCE_CUSTOM.a * energy_comp * mix(occluded_alpha, 1.0, vis);
		v_seed = world_mid.x * 0.13 + world_mid.y * 0.37 + world_mid.z * 0.21;
		v_px_atten = px_atten;
	}
}

void fragment() {
	if (v_beam_alpha <= 0.002) {
		discard;
	}
	// Two-pass painter sort (back pass drawn strictly before front pass — ZERO Z-fighting & ZERO shimmer!)
	if (pass_mode < -0.5 && v_vis > 0.5) {
		discard;
	}
	if (pass_mode > 0.5 && v_vis <= 0.5) {
		discard;
	}

	// Distance from line centerline (with round endcaps matching vectorscope_beam.gdshader)
	float perp = abs(v_perp);
	float cap = max(abs(v_cap_coord) - 1.0, 0.0) * v_cap_ratio;
	float d = sqrt(perp * perp + cap * cap);
	if (d > 1.0) {
		discard;
	}

	// Dual-lobe phosphor beam profile matching vectorscope_beam.gdshader
	float core = exp(-d * d * core_sharpness * core_sharpness * 0.55);
	float halo = pow(max(1.0 - d, 0.0), halo_falloff);
	float flicker = 1.0 - flicker_amount * (0.5 + 0.5 * sin(time_sec * 41.0 + v_seed * 19.0));

	// Smooth continuous horizon dimming (no binary > 0.5 pop!)
	vec3 base_col = mix(v_beam_col * occluded_brightness, v_beam_col, v_vis);
	float input_val = max(max(base_col.r, base_col.g), base_col.b);
	float input_luma = dot(base_col, vec3(0.2126, 0.7152, 0.0722));
	float brightness_scale = mix(0.22, 1.0, pow(clamp(input_val, 0.0, 1.0), 0.9));

	// Suppress white hot-core lift on tiny overlapping distant shapes so they stay pure saturated color
	float hot_gate = smoothstep(0.32, 0.98, input_luma * 0.55 + input_val * 0.45) * mix(0.25, 1.0, v_vis) * smoothstep(0.15, 0.85, v_px_atten);
	vec3 hot_core = mix(base_col, vec3(1.0, 0.98, 1.0), hot_core_mix * hot_gate * 0.65);
	vec3 beam_rgb = mix(base_col, hot_core, clamp(core * 0.85, 0.0, 1.0));

	// With blend_mix + hardware depth test, front beams cleanly occlude back beams with zero
	// additive intersection hotspots or vertex flare. Avoid double-multiplying v_beam_alpha so
	// both front and occluded back edges stay crisp and legible!
	float energy = (core * core_intensity + halo * halo_intensity) * flicker * brightness_scale;
	// Front pass core is fully opaque so dim back edges can NEVER bleed through or shimmer at crossings
	float core_alpha = (pass_mode > 0.5) ? smoothstep(0.08, 0.45, core) : core * 1.45;
	float out_alpha = clamp((core_alpha + halo * 0.55) * ((pass_mode > 0.5) ? 1.0 : v_beam_alpha), 0.0, 1.0);
	if (out_alpha < 0.02) {
		discard;
	}
	ALBEDO = beam_rgb * energy;
	ALPHA = out_alpha;
}
