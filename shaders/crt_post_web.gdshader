shader_type canvas_item;

// WebGL2-friendly CRT / Vectorscope post-process overlay.
// Avoids per-frame full-screen glGenerateMipmap stalls in fullscreen HiDPI browsers
// by using a tight artifact-free 9-tap Gaussian phosphor bloom with filter_linear.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float scanline_strength : hint_range(0.0, 0.35) = 0.045;
uniform float scanline_density : hint_range(120.0, 900.0) = 360.0;
uniform float aberration : hint_range(0.0, 0.006) = 0.0012;
uniform float vignette_strength : hint_range(0.0, 0.85) = 0.0;
uniform float grain_strength : hint_range(0.0, 0.08) = 0.012;
uniform float bloom_lift : hint_range(0.0, 0.8) = 0.34;
uniform float res_scale : hint_range(0.25, 8.0) = 1.0;
uniform float time_sec = 0.0;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 centered = uv - 0.5;
	float dist = length(centered);

	vec2 ab_off = centered * aberration * (0.35 + dist * 2.1);
	float r = texture(screen_tex, uv + ab_off).r;
	float g = texture(screen_tex, uv).g;
	float b = texture(screen_tex, uv - ab_off).b;
	vec3 col = vec3(r, g, b);

	if (bloom_lift > 0.001) {
		vec2 px = SCREEN_PIXEL_SIZE * max(res_scale, 0.5) * 1.15;
		vec3 bloom = col * 0.25;
		bloom += texture(screen_tex, uv + vec2( px.x,  0.0)).rgb * 0.125;
		bloom += texture(screen_tex, uv + vec2(-px.x,  0.0)).rgb * 0.125;
		bloom += texture(screen_tex, uv + vec2( 0.0,  px.y)).rgb * 0.125;
		bloom += texture(screen_tex, uv + vec2( 0.0, -px.y)).rgb * 0.125;
		bloom += texture(screen_tex, uv + vec2( px.x,  px.y)).rgb * 0.0625;
		bloom += texture(screen_tex, uv + vec2(-px.x,  px.y)).rgb * 0.0625;
		bloom += texture(screen_tex, uv + vec2( px.x, -px.y)).rgb * 0.0625;
		bloom += texture(screen_tex, uv + vec2(-px.x, -px.y)).rgb * 0.0625;
		float luma = dot(bloom, vec3(0.2126, 0.7152, 0.0722));
		col += bloom * bloom_lift * smoothstep(0.02, 0.35, luma);
	}

	float scan = sin(uv.y * scanline_density * 3.14159265) * 0.5 + 0.5;
	col *= 1.0 - scanline_strength * (1.0 - scan);

	float n = hash12(uv * vec2(1280.0, 720.0) + fract(time_sec * 17.3) * 193.7) - 0.5;
	col += n * grain_strength;

	float vig = smoothstep(0.95, 0.22, dist);
	col *= mix(1.0 - vignette_strength, 1.0, vig);

	COLOR = vec4(max(col, vec3(0.0)), 1.0);
}
