shader_type spatial;
render_mode cull_back;

uniform bool is_top_pool = false;

float hash21(vec2 p) {
	vec2 q = fract(p * vec2(234.34, 435.345));
	q += dot(q, q + 34.23);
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

void fragment() {
	float angle = UV.x * 6.2831853;
	vec2 polar = vec2(cos(angle), sin(angle)) * (0.5 + UV.y * 2.5);

	float n_a = vnoise(polar * 2.8 - vec2(TIME * 0.45, TIME * 0.32));
	float n_b = vnoise(polar * 5.4 + vec2(TIME * 0.38, -TIME * 0.52));

	float radial_wave = 0.5 + 0.5 * sin(UV.y * 26.0 - TIME * 4.2 + n_a * 3.0);
	float surface = clamp(n_a * 0.45 + n_b * 0.30 + radial_wave * 0.25, 0.0, 1.0);

	float foam = smoothstep(0.68, 0.94, surface) * 0.45;

	if (!is_top_pool) {
		// 4 animated frothy white splash-foam blooms where the cardinal waterfalls hit the moat
		float splash_foam = 0.0;
		for (int k = 0; k < 4; k++) {
			float u_target = float(k) * 0.25;
			float du = abs(UV.x - u_target);
			du = min(du, 1.0 - du) / 0.070;
			float dv = (UV.y - 0.38) / 0.24;
			float d = sqrt(du * du + dv * dv);
			float ring = 0.5 + 0.5 * sin(d * 8.0 - TIME * 6.2 + n_b * 2.2);
			float bloom = exp(-d * d * 1.45) * (0.62 + 0.38 * ring);
			splash_foam = max(splash_foam, bloom);
		}
		foam = clamp(max(foam, splash_foam * 0.92), 0.0, 1.0);
	} else {
		// Gentle bubbling foam near center of brimming top dish
		float center_boil = exp(-UV.y * UV.y * 5.0) * (0.55 + 0.45 * sin(UV.y * 18.0 - TIME * 6.0 + n_b * 3.0));
		foam = clamp(max(foam, center_boil * 0.72), 0.0, 1.0);
	}

	vec3 deep_col = vec3(0.14, 0.34, 0.56);
	vec3 bright_col = vec3(0.32, 0.62, 0.88);
	vec3 foam_col = vec3(0.88, 0.96, 1.0);

	vec3 water_col = mix(deep_col, bright_col, surface);
	vec3 col = mix(water_col, foam_col, foam);

	float edge_ao = smoothstep(0.0, 0.08, UV.y) * smoothstep(1.0, 0.92, UV.y);
	if (!is_top_pool) {
		col *= mix(0.68, 1.0, edge_ao);
	}

	ALBEDO = col;
	ROUGHNESS = mix(0.08, 0.22, foam);
	SPECULAR = 0.88;
	EMISSION = foam_col * (foam * 0.12);
}
