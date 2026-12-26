shader_type canvas_item;

uniform vec4 top_color : source_color = vec4(0.03, 0.04, 0.08, 1.0);
uniform vec4 mid_color : source_color = vec4(0.07, 0.08, 0.13, 1.0);
uniform vec4 horizon_color : source_color = vec4(0.24, 0.14, 0.06, 1.0);
uniform vec4 mist_color : source_color = vec4(0.68, 0.50, 0.24, 0.18);
uniform float speed : hint_range(0.0, 1.0) = 0.06;

float hash(vec2 p) {
	vec2 q = fract(p * vec2(123.34, 456.21));
	q += dot(q, q + 45.32);
	return fract(q.x * q.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	vec2 q = p;
	float v = 0.0;
	float amp = 0.5;
	mat2 rot = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	for (int i = 0; i < 4; i++) {
		v += amp * noise(q);
		q = rot * q * 2.03 + vec2(11.7, 5.3);
		amp *= 0.5;
	}
	return v;
}

void fragment() {
	vec2 uv = UV;
	float t = TIME * speed;

	// Base vertical obsidian-to-amber gradient
	float horizon_band = smoothstep(0.0, 0.62, uv.y) * smoothstep(1.05, 0.42, uv.y);
	vec3 col = mix(top_color.rgb, mid_color.rgb, smoothstep(0.0, 0.72, uv.y));
	col = mix(col, horizon_color.rgb, horizon_band * 0.72);

	// Soft drifting atmospheric mist
	vec2 mist_uv1 = vec2(uv.x * 3.2 + t, uv.y * 2.1 - t * 0.35);
	vec2 mist_uv2 = vec2(uv.x * 5.0 - t * 0.65, uv.y * 3.0 + t * 0.2);
	float m1 = fbm(mist_uv1);
	float m2 = fbm(mist_uv2);
	float mist = smoothstep(0.32, 0.86, m1 * 0.62 + m2 * 0.38);
	float mist_mask = smoothstep(0.08, 0.78, uv.y);
	col += mist_color.rgb * mist * mist_mask;

	// Warm central ember glow behind the title crest
	vec2 center = uv - vec2(0.5, 0.44);
	center.x *= 0.78;
	float glow = exp(-dot(center, center) * 6.5) * (0.85 + 0.15 * sin(TIME * 0.9));
	col += vec3(0.28, 0.16, 0.05) * glow;

	// Subtle cinematic vignette
	vec2 vig_uv = uv * 2.0 - 1.0;
	float vig = clamp(1.0 - dot(vig_uv * vec2(0.76, 0.92), vig_uv * vec2(0.76, 0.92)) * 0.52, 0.32, 1.0);
	col *= vig;

	COLOR = vec4(col, 1.0);
}
