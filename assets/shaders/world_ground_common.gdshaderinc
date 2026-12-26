// Shared world-space ground shading for open-world chunks and clearing basins.
// Provides dual-scale rotated anti-tiling, organic dirt/moss/meadow variation on flat terrain,
// scrolling cloud shadows, dynamic rain wetness, and reflective puddles with animated raindrop rings.

float wg_hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

vec2 wg_hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

float wg_noise(vec2 p) {
	vec2 w = vec2(
		sin(p.y * 1.13 + cos(p.x * 0.91 + 1.7)),
		cos(p.x * 1.07 - sin(p.y * 0.89 - 2.3))
	);
	vec2 q = p + w * 0.65;
	float v1 = sin(q.x * 1.37 + q.y * 0.61) * cos(q.y * 1.29 - q.x * 0.73);
	float v2 = sin(q.x * 0.53 - q.y * 1.51 + 2.1) * cos(q.x * 1.19 + q.y * 0.83 - 1.4);
	return clamp(0.5 + (v1 * 0.55 + v2 * 0.45) * 0.58, 0.0, 1.0);
}

float wg_fbm2(vec2 p) {
	mat2 rot = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));
	vec2 p2 = rot * p * 2.13 + vec2(7.3, -4.1);
	vec2 p3 = rot * p2 * 2.07 + vec2(-5.9, 11.2);
	return wg_noise(p) * 0.58 + wg_noise(p2) * 0.30 + wg_noise(p3) * 0.12;
}

vec2 wg_puddle_ripples(vec2 p, float t) {
	vec2 sp = p * 2.35;
	vec2 cell = floor(sp);
	vec2 local = fract(sp);
	vec2 grad = vec2(0.0);
	for (int dy = -1; dy <= 1; dy++) {
		for (int dx = -1; dx <= 1; dx++) {
			vec2 nb = vec2(float(dx), float(dy));
			vec2 id = cell + nb;
			vec2 rnd = wg_hash22(id);
			vec2 center = nb + mix(vec2(0.22), vec2(0.78), rnd) - local;
			float dist = length(center);
			float cycle = fract(t * 0.95 + wg_hash21(id));
			float radius = cycle * 0.56;
			float diff = dist - radius;
			float ring = sin(diff * 48.0) * exp(-abs(diff) * 19.0) * (1.0 - cycle);
			float fade = smoothstep(0.015, 0.06, dist) * smoothstep(0.68, 0.22, dist);
			grad += (center / max(dist, 0.001)) * ring * fade;
		}
	}
	return grad;
}

float wg_dry_rect_mask(vec2 xz, vec4 rect) {
	// rect = (center_x, center_z, half_x, half_z); disabled when half_x <= 0.0
	if (rect.z <= 0.001 || rect.w <= 0.001) {
		return 1.0;
	}
	vec2 d = abs(xz - rect.xy) - rect.zw;
	float sdf = max(d.x, d.y);
	return smoothstep(-0.15, 0.45, sdf);
}

void shade_world_ground(
	vec3 world_pos,
	vec3 albedo_tint,
	sampler2D p_albedo_tex,
	sampler2D p_normal_tex,
	sampler2D p_roughness_tex,
	bool p_has_roughness_tex,
	float p_normal_scale,
	float p_roughness_val,
	float p_specular_val,
	vec4 p_dry_rect,
	float puddle_mask_scale,
	vec2 g_wind_dir,
	float g_wind_speed,
	float g_cloud_cov,
	float g_cloud_dark,
	float g_rain_int,
	float g_wetness,
	float g_flash,
	float g_snow_acc,
	vec3 view_pos_world,
	out vec3 out_albedo,
	out vec3 out_normal_map,
	out float out_normal_depth,
	out float out_roughness,
	out float out_specular,
	out vec3 out_emission
) {
	vec2 xz = world_pos.xz;
	mat2 rot_macro = mat2(vec2(0.7986, -0.6018), vec2(0.6018, 0.7986));

	// 1. Dual-scale rotated anti-tiling in world space (zero seams across open-world chunks)
	vec2 uv_micro = xz * 0.42;
	vec2 uv_macro = (rot_macro * xz) * 0.135 + vec2(3.71, -2.19);
	float blend_macro = smoothstep(0.28, 0.74, wg_noise(xz * 0.11 + vec2(5.2, -3.8)));

	vec3 alb_a = texture(p_albedo_tex, uv_micro).rgb;
	vec3 alb_b = texture(p_albedo_tex, uv_macro).rgb;
	vec3 grass_col = mix(alb_a, alb_b, blend_macro * 0.56) * albedo_tint;

	vec3 nrm_a = texture(p_normal_tex, uv_micro).rgb;
	vec3 nrm_b = texture(p_normal_tex, uv_macro).rgb;
	vec3 nrm_map = mix(nrm_a, nrm_b, blend_macro * 0.48);

	float rgh_a = p_has_roughness_tex ? texture(p_roughness_tex, uv_micro).g : 1.0;
	float rgh_b = p_has_roughness_tex ? texture(p_roughness_tex, uv_macro).g : 1.0;
	float base_rgh = mix(rgh_a, rgh_b, blend_macro * 0.50) * p_roughness_val;

	// 2. Organic flat-ground variation (meadow lushness, earthy dirt pockets, woodland moss)
	float macro_var = wg_fbm2(xz * 0.085 + vec2(-1.4, 2.7));
	float patch_noise = wg_fbm2(xz * 0.21 + vec2(13.4, -8.2));
	float micro_grain = wg_noise(xz * 1.45 + vec2(2.1, -6.5));

	// Luminance-weighted height blend so grass blades feather organically over dirt patches
	float grass_lum = dot(grass_col, vec3(0.299, 0.587, 0.114));
	float dirt_mask = smoothstep(0.61, 0.80, patch_noise - grass_lum * 0.18);
	float moss_mask = smoothstep(0.56, 0.79, wg_noise(xz * 0.17 + vec2(-9.3, 6.1))) * (1.0 - dirt_mask);

	// Tonal breakup (slightly golden sun-kissed patches vs cooler damp green grass)
	vec3 warm_grass = grass_col * vec3(1.10, 1.03, 0.86);
	vec3 cool_grass = grass_col * vec3(0.84, 0.94, 0.82);
	vec3 col = mix(cool_grass, warm_grass, smoothstep(0.30, 0.74, macro_var));
	col *= mix(0.90, 1.08, micro_grain);

	vec3 dirt_col = mix(vec3(0.20, 0.15, 0.10), vec3(0.29, 0.22, 0.14), micro_grain) * (0.85 + grass_lum * 0.65);
	vec3 moss_col = grass_col * vec3(0.68, 0.82, 0.64);
	col = mix(col, moss_col, moss_mask * 0.58);
	col = mix(col, dirt_col, dirt_mask * 0.76);

	float nrm_depth = p_normal_scale * mix(1.08, 0.76, dirt_mask) * mix(0.90, 1.18, micro_grain);
	float rgh = clamp(mix(base_rgh, 0.94, dirt_mask * 0.55) * mix(0.92, 1.06, macro_var), 0.18, 1.0);
	float spec = p_specular_val;
	vec3 emit = vec3(0.0);

	// 3. Moving cloud shadows across the flat ground (synced with dynamic sky wind)
	float shadow_vis = clamp(1.0 - g_cloud_dark * 0.72, 0.0, 1.0) * smoothstep(0.18, 0.42, g_cloud_cov);
	if (shadow_vis > 0.01) {
		vec2 wdir = normalize(g_wind_dir + vec2(0.0001, 0.0));
		vec2 shadow_uv = xz * 0.032 - wdir * (TIME * (0.018 + g_wind_speed * 0.016) * 1.45);
		float cn = wg_fbm2(shadow_uv);
		float c_thresh = mix(0.74, 0.28, clamp(g_cloud_cov, 0.0, 1.0));
		float c_shadow = smoothstep(c_thresh, c_thresh + 0.24, cn);
		col *= 1.0 - c_shadow * shadow_vis * 0.28;
	}

	// 4. Dynamic rain wetness & reflective puddles (suppressed when snow freezes ground)
	float dry_factor = wg_dry_rect_mask(xz, p_dry_rect);
	float snow_cov = clamp(g_snow_acc, 0.0, 1.0);
	float eff_wetness = clamp(g_wetness, 0.0, 1.0) * dry_factor * (1.0 - smoothstep(0.05, 0.35, snow_cov));
	if (eff_wetness > 0.005) {
		// Porous darkening & subtle damp sheen across grass/dirt
		col *= mix(1.0, 0.56, eff_wetness);
		rgh = mix(rgh, 0.34, eff_wetness * 0.72);
		spec = mix(spec, 0.62, eff_wetness * 0.65);

		// Organic low-spot puddles biased slightly toward worn dirt areas
		float puddle_allow = clamp(puddle_mask_scale, 0.0, 1.0) * dry_factor;
		if (eff_wetness > 0.12 && puddle_allow > 0.01) {
			float p_noise = wg_fbm2(xz * 0.19 + vec2(3.1, -5.7)) * 0.72
				+ wg_noise(xz * 0.58 + vec2(-2.4, 7.9)) * 0.28;
			p_noise += dirt_mask * 0.13;
			float grow = smoothstep(0.12, 0.92, eff_wetness);
			float puddle_thresh = mix(0.84, 0.53, grow);
			float puddle = smoothstep(puddle_thresh, puddle_thresh + 0.085, p_noise) * puddle_allow;

			if (puddle > 0.005) {
				// Subtle darker rim around puddle edge
				float rim = smoothstep(puddle_thresh - 0.07, puddle_thresh + 0.01, p_noise) * (1.0 - puddle) * puddle_allow;
				col *= 1.0 - rim * 0.24 * grow;

				// Puddle surface normal (flattened water with animated raindrop rings when raining)
				vec2 rip = vec2(0.0);
				if (g_rain_int > 0.02 && puddle > 0.12) {
					rip = wg_puddle_ripples(xz, TIME) * (g_rain_int * 0.26 * puddle);
				}
				vec3 puddle_nrm_map = vec3(rip * 0.5 + 0.5, 1.0);
				nrm_map = mix(nrm_map, puddle_nrm_map, puddle);
				nrm_depth = mix(nrm_depth, 1.0, puddle);

				// Fresnel sky / storm / lightning reflection tint in puddles
				vec3 puddle_world_n = normalize(vec3(rip.x, 1.0, rip.y));
				vec3 view_dir = normalize(view_pos_world - world_pos);
				float ndotv = clamp(dot(puddle_world_n, view_dir), 0.0, 1.0);
				float fresnel = clamp(0.08 + 0.72 * pow(1.0 - ndotv, 3.6), 0.08, 0.80);

				vec3 sky_refl = mix(vec3(0.46, 0.56, 0.68), vec3(0.18, 0.22, 0.28), g_cloud_dark);
				sky_refl += vec3(0.55, 0.68, 0.92) * (g_flash * 1.15);

				col = mix(col, col * 0.42, puddle);
				emit = sky_refl * (fresnel * puddle * (0.48 + g_rain_int * 0.18));
				rgh = mix(rgh, 0.035, puddle);
				spec = mix(spec, 0.88, puddle);
			}
		}
	}

	// 5. Dynamic patchy snow blanket accumulating across flat open-world ground
	if (snow_cov > 0.005) {
		float sn_field = wg_fbm2(xz * 0.16 + vec2(4.2, -7.1)) * 0.66
			+ wg_noise(xz * 0.68 + vec2(-3.5, 9.2)) * 0.34;
		float sn_mask = smoothstep(mix(0.88, 0.08, snow_cov), mix(1.02, 0.34, snow_cov), sn_field)
			* smoothstep(0.005, 0.18, snow_cov) * dry_factor;
		if (sn_mask > 0.005) {
			vec3 sn_col = mix(vec3(0.82, 0.88, 0.96), vec3(0.94, 0.97, 1.0), sn_field);
			float spark = smoothstep(0.955, 0.996, wg_hash21(floor(xz * 26.0)));
			sn_col += vec3(0.14) * spark * sn_mask;
			col = mix(col, sn_col, sn_mask * 0.94);
			nrm_depth = mix(nrm_depth, 0.25, sn_mask);
			rgh = mix(rgh, 0.50, sn_mask);
			spec = mix(spec, 0.36, sn_mask);
			emit *= (1.0 - sn_mask);
		}
	}

	out_albedo = col;
	out_normal_map = nrm_map;
	out_normal_depth = nrm_depth;
	out_roughness = rgh;
	out_specular = spec;
	out_emission = emit;
}
