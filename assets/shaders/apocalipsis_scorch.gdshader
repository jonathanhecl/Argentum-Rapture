shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled;

uniform vec4 color_hot : source_color = vec4(1.45, 0.48, 0.05, 1.0);
uniform vec4 color_cool : source_color = vec4(0.08, 0.02, 0.01, 1.0);
uniform float cool_mix : hint_range(0.0, 1.0) = 0.0;
uniform float opacity : hint_range(0.0, 1.0) = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void fragment() {
	vec2 uv_c = UV * 2.0 - 1.0;
	float r = length(uv_c);
	float ang = atan(uv_c.y, uv_c.x);
	float n = noise2d(vec2(cos(ang) * 3.0, sin(ang) * 3.0) + r * 4.5 + vec2(TIME * 0.4, -TIME * 0.3));

	float r_noisy = r + (n - 0.5) * 0.14;
	float outer_fade = 1.0 - smoothstep(0.45, 0.90, r_noisy);
	float ring_band = smoothstep(0.22, 0.48, r_noisy) * (1.0 - smoothstep(0.55, 0.85, r_noisy));
	float core_char = 1.0 - smoothstep(0.0, 0.52, r_noisy);

	vec3 hot_col = mix(color_hot.rgb * 0.55, color_hot.rgb * 1.25, clamp(ring_band * 1.4 + n * 0.25, 0.0, 1.0));
	vec3 col = mix(hot_col, color_cool.rgb, cool_mix);

	float alpha = (core_char * 0.65 + ring_band * 0.95) * outer_fade * opacity;
	ALBEDO = col;
	ALPHA = clamp(alpha, 0.0, 1.0);
}
