shader_type sky;

global uniform vec2 wind_direction;
global uniform float wind_speed;
global uniform float cloud_coverage;
global uniform float cloud_darkness;
global uniform float lightning_flash;

uniform vec3 sky_top_color : source_color = vec3(0.14, 0.30, 0.58);
uniform vec3 sky_horizon_color : source_color = vec3(0.72, 0.68, 0.60);
uniform vec3 ground_bottom_color : source_color = vec3(0.08, 0.11, 0.07);
uniform vec3 ground_horizon_color : source_color = vec3(0.32, 0.36, 0.28);
uniform vec3 sun_tint : source_color = vec3(1.0, 0.90, 0.75);

float value_noise(vec2 p) {
	vec2 w = vec2(
		sin(p.y * 1.13 + cos(p.x * 0.91 + 1.7)),
		cos(p.x * 1.07 - sin(p.y * 0.89 - 2.3))
	);
	vec2 q = p + w * 0.65;
	float v1 = sin(q.x * 1.37 + q.y * 0.61) * cos(q.y * 1.29 - q.x * 0.73);
	float v2 = sin(q.x * 0.53 - q.y * 1.51 + 2.1) * cos(q.x * 1.19 + q.y * 0.83 - 1.4);
	return clamp(0.5 + (v1 * 0.55 + v2 * 0.45) * 0.58, 0.0, 1.0);
}

float cloud_fbm(vec2 p) {
	vec2 q = p;
	float v = 0.0;
	float a = 0.52;
	mat2 rot = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));
	for (int i = 0; i < 4; i++) {
		v += a * value_noise(q);
		q = rot * q * 2.04 + vec2(11.7, -7.3);
		a *= 0.50;
	}
	return v;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float up = dir.y;

	// Base atmospheric sky / horizon / ground gradient with smooth horizon blend
	float sky_t = pow(clamp(up, 0.0, 1.0), 0.52);
	vec3 sky_col = mix(sky_horizon_color, sky_top_color, sky_t);
	float gnd_t = pow(clamp(-up, 0.0, 1.0), 0.42);
	vec3 gnd_col = mix(ground_horizon_color, ground_bottom_color, gnd_t);
	vec3 col = mix(gnd_col, sky_col, smoothstep(-0.045, 0.025, up));

	// Skip expensive cloud FBM during IBL cubemap baking so sky radiance updates stay ultra-fast
	if (!AT_CUBEMAP_PASS && up > 0.015) {
		vec2 wdir = normalize(wind_direction + vec2(0.0001, 0.0));
		float scroll_t = TIME * (0.018 + wind_speed * 0.016);
		vec2 uv_plane = dir.xz / (up + 0.17);

		// Two parallax layers: main cumulus deck + high wispy cirrus veil
		vec2 uv_main = uv_plane * 0.62 - wdir * scroll_t;
		vec2 uv_high = uv_plane * 0.36 - wdir * (scroll_t * 0.48) + vec2(19.3, -11.7);

		float n_main = cloud_fbm(uv_main);
		float n_high = cloud_fbm(uv_high);
		float combined = n_main * 0.78 + n_high * 0.22;

		float cov = clamp(cloud_coverage, 0.0, 1.0);
		float threshold = mix(0.76, 0.24, cov);
		float softness = mix(0.20, 0.30, cov);
		float density = smoothstep(threshold, threshold + softness, combined);

		// Horizon fade so infinite open-world sky blends seamlessly
		float horizon_fade = smoothstep(0.015, 0.24, up);
		float cloud_alpha = density * horizon_fade * mix(0.78, 0.96, cov);

		if (cloud_alpha > 0.003) {
			// Single offset sample toward sun for fast directional top-rim lighting
			vec2 sun_off = normalize(LIGHT0_DIRECTION.xz + vec2(0.0001, 0.0)) * 0.26;
			float n_lit = cloud_fbm(uv_main + sun_off);
			float light_diff = clamp((n_main - n_lit) * 3.1 + 0.56, 0.0, 1.0);

			// Silver lining near sun disk
			float sun_align = max(dot(dir, normalize(LIGHT0_DIRECTION)), 0.0);
			float silver = pow(sun_align, 6.0) * (1.0 - cov * 0.55) * 0.48;

			vec3 bright_base = mix(vec3(0.95, 0.96, 0.98), sun_tint, 0.28);
			vec3 bright_storm = vec3(0.42, 0.46, 0.52);
			vec3 shadow_base = vec3(0.46, 0.52, 0.62);
			vec3 shadow_storm = vec3(0.11, 0.14, 0.19);

			vec3 lit_col = mix(bright_base, bright_storm, cloud_darkness);
			vec3 dark_col = mix(shadow_base, shadow_storm, cloud_darkness);
			vec3 cloud_col = mix(dark_col, lit_col, light_diff);
			cloud_col += sun_tint * silver * (1.0 - cloud_darkness * 0.72);

			// Dramatic internal storm glow on lightning flash
			if (lightning_flash > 0.001) {
				float bolt_glow = smoothstep(0.42, 0.85, n_main) * lightning_flash;
				cloud_col += vec3(0.62, 0.76, 1.0) * (bolt_glow * 1.15);
			}

			col = mix(col, cloud_col, cloud_alpha);
		}
	}

	// Subtle horizon haze glow around the sun direction
	if (!AT_CUBEMAP_PASS && up > -0.05) {
		float sun_haze = pow(max(dot(dir, normalize(LIGHT0_DIRECTION)), 0.0), 10.0) * (1.0 - cloud_darkness * 0.75);
		col += sun_tint * (sun_haze * 0.16 * smoothstep(-0.05, 0.25, up));
	}

	COLOR = col;
}
