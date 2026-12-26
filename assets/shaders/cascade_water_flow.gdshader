shader_type spatial;
render_mode blend_mix, cull_disabled;

float hash21(vec2 p) {
	vec2 q = fract(p * vec2(123.34, 456.21));
	q += dot(q, q + 45.32);
	return fract(q.x * q.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

void vertex() {
	float wave = sin(UV.y * 22.0 - TIME * 9.5 + UV.x * 6.0);
	VERTEX += NORMAL * (0.007 * wave);
}

void fragment() {
	// Dual-layer scrolling water streaks flowing downward along UV.y (0=top -> 1=bottom)
	vec2 uv_slow = vec2(UV.x * 7.0, UV.y * 2.4 - TIME * 1.45);
	vec2 uv_fast = vec2(UV.x * 13.0 + 0.35, UV.y * 4.2 - TIME * 2.20);

	float n1 = vnoise(uv_slow * vec2(1.0, 2.2));
	float n2 = vnoise(uv_fast * vec2(1.0, 2.6));
	float streak = n1 * 0.58 + n2 * 0.42;

	float ripple_band = 0.5 + 0.5 * sin(UV.y * 28.0 - TIME * 8.0 + n1 * 3.5);
	float foam = smoothstep(0.48, 0.86, streak * 0.78 + ripple_band * 0.28);
	float sparkle = smoothstep(0.76, 0.94, n2 * 0.7 + ripple_band * 0.3);

	float edge_fade = smoothstep(0.0, 0.22, UV.x) * smoothstep(1.0, 0.78, UV.x);
	float top_fade = smoothstep(0.0, 0.06, UV.y);
	float splash = smoothstep(0.76, 0.98, UV.y) * (0.65 + 0.35 * n2);

	vec3 water_col = vec3(0.20, 0.48, 0.76);
	vec3 cyan_col = vec3(0.45, 0.78, 0.96);
	vec3 foam_col = vec3(0.86, 0.95, 1.0);

	vec3 base_col = mix(water_col, cyan_col, streak * 0.65);
	float total_foam = clamp(foam * 0.62 + sparkle * 0.45 + splash * 0.85, 0.0, 1.0);
	vec3 col = mix(base_col, foam_col, total_foam);

	float fresnel = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.5);
	col = mix(col, foam_col, fresnel * 0.32);

	ALBEDO = col;
	ROUGHNESS = 0.08;
	SPECULAR = 0.85;
	EMISSION = foam_col * (foam * 0.16 + splash * 0.22 + sparkle * 0.14);
	ALPHA = clamp(edge_fade * top_fade * (0.58 + 0.34 * foam + 0.20 * splash), 0.0, 0.94);
}
