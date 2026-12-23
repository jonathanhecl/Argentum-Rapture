// Shared botanical vertex deformation (hierarchical wind + real-time character/arrow/spell
// interaction) and fragment realism (baked AO, sunlit backlight translucency, rain wetness,
// and organic top-surface snow accumulation).
//
// Parameter naming rule (Godot 4.7): prefix all parameters with p_ so they never shadow
// uniforms declared in the including shader.

float tc_hash31(vec3 p_pos) {
	p_pos = fract(p_pos * vec3(0.1031, 0.1030, 0.0973));
	p_pos += dot(p_pos, p_pos.yxz + 33.33);
	return fract((p_pos.x + p_pos.y) * p_pos.z);
}

float tc_noise3(vec3 p_pos) {
	vec3 i = floor(p_pos);
	vec3 f = fract(p_pos);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = tc_hash31(i + vec3(0.0, 0.0, 0.0));
	float n100 = tc_hash31(i + vec3(1.0, 0.0, 0.0));
	float n010 = tc_hash31(i + vec3(0.0, 1.0, 0.0));
	float n110 = tc_hash31(i + vec3(1.0, 1.0, 0.0));
	float n001 = tc_hash31(i + vec3(0.0, 0.0, 1.0));
	float n101 = tc_hash31(i + vec3(1.0, 0.0, 1.0));
	float n011 = tc_hash31(i + vec3(0.0, 1.0, 1.0));
	float n111 = tc_hash31(i + vec3(1.0, 1.0, 1.0));
	float nx00 = mix(n000, n100, f.x);
	float nx10 = mix(n010, n110, f.x);
	float nx01 = mix(n001, n101, f.x);
	float nx11 = mix(n011, n111, f.x);
	float nxy0 = mix(nx00, nx10, f.y);
	float nxy1 = mix(nx01, nx11, f.y);
	return mix(nxy0, nxy1, f.z);
}

vec3 compute_tree_local_offset(
	vec3 p_local_vertex,
	vec2 p_uv2,
	mat4 p_model_matrix,
	bool p_use_vertex_weights,
	float p_sway_amount,
	float p_flutter_amount,
	float p_height_scale,
	float p_interaction_scale,
	vec2 p_wind_dir,
	float p_wind_strength,
	float p_wind_speed,
	sampler2D p_interactor_tex,
	int p_interactor_count
) {
	float h = clamp(p_local_vertex.y / max(p_height_scale, 0.25), 0.0, 1.35);
	float flutter_w = p_use_vertex_weights ? clamp(p_uv2.x, 0.0, 1.0) : smoothstep(0.22, 0.68, h);
	// glTF flips UV/UV2 V axis on export, so branch_flex is stored as (1.0 - p_uv2.y) in TEXCOORD_1
	float branch_flex = p_use_vertex_weights ? clamp(1.0 - p_uv2.y, 0.0, 1.0) : (h * h * 0.85);

	vec3 root_world = p_model_matrix[3].xyz;
	vec3 vert_world = (p_model_matrix * vec4(p_local_vertex, 1.0)).xyz;
	vec3 world_offset = vec3(0.0);

	// 1. Hierarchical wind: trunk gust wave -> secondary branch/twig sway -> leaf-tip flutter
	if (p_sway_amount > 0.001 || p_flutter_amount > 0.001) {
		vec2 wdir = normalize(p_wind_dir + vec2(0.0001, 0.0));
		vec2 perp_dir = vec2(-wdir.y, wdir.x);
		float phase = dot(root_world.xz, wdir) * 0.24;

		float gust_wave = sin(TIME * p_wind_speed * 0.85 - phase) * 0.64
			+ sin(TIME * p_wind_speed * 1.48 - phase * 1.7 + root_world.z * 0.19) * 0.36;
		float gust_bias = 0.26 + 0.74 * gust_wave;
		float cross_sway = sin(TIME * p_wind_speed * 0.62 + root_world.x * 0.43 + phase) * 0.26;
		vec2 world_disp = (wdir * gust_bias + perp_dir * cross_sway) * p_wind_strength * p_sway_amount * branch_flex;

		// Secondary small-branch / hanging-curtain harmonic whip
		float branch_phase = dot(vert_world, vec3(0.85, 0.62, 0.74)) + phase * 1.6;
		float branch_osc = sin(TIME * (p_wind_speed * 1.92) + branch_phase) * 0.62
			+ cos(TIME * (p_wind_speed * 2.55) - branch_phase * 0.73) * 0.38;
		float branch_mask = smoothstep(0.18, 0.72, branch_flex);
		world_disp += (wdir * branch_osc + perp_dir * (branch_osc * 0.55)) * p_wind_strength * (p_sway_amount * 0.42) * branch_mask;

		// High-frequency individual leaf & fine twig-tip flutter
		float vert_bob = 0.0;
		if (p_flutter_amount > 0.001 && flutter_w > 0.001) {
			float f_amp = p_flutter_amount * (0.40 + p_wind_strength * 0.95) * flutter_w;
			float fa = sin(TIME * (p_wind_speed * 4.35 + 1.45) + vert_world.x * 2.85 + vert_world.y * 2.25);
			float fb = cos(TIME * (p_wind_speed * 5.20 + 0.85) + vert_world.z * 3.15 - vert_world.y * 1.80);
			float fc = sin(TIME * (p_wind_speed * 3.65 + 2.10) + dot(vert_world, vec3(1.9, 2.4, -1.7)));
			world_disp += (wdir * fa + perp_dir * fb) * f_amp;
			vert_bob = fc * f_amp * 0.42;
		}

		// Arc-length preservation: subtle downward dip as branches bend sideways
		world_offset += vec3(world_disp.x, vert_bob - min(dot(world_disp, world_disp) * 0.24, 0.35), world_disp.y);
	}

	// 2. Real-time interactor bending (characters, horses, arrows, spells, explosions)
	float interact_flex = clamp(branch_flex * 0.72 + flutter_w * 0.65, 0.0, 1.15);
	int count = min(p_interactor_count, 32);
	if (count > 0 && p_interaction_scale > 0.001 && interact_flex > 0.005) {
		vec3 push_acc = vec3(0.0);
		for (int i = 0; i < count; i++) {
			vec4 p_r = texelFetch(p_interactor_tex, ivec2(i, 0), 0);
			float rad = p_r.w;
			if (rad <= 0.001) {
				continue;
			}
			vec3 to_v = vert_world - p_r.xyz;
			float d2 = dot(to_v, to_v);
			if (d2 >= rad * rad) {
				continue;
			}
			vec4 d_s = texelFetch(p_interactor_tex, ivec2(i, 1), 0);
			float strength = d_s.w;
			if (abs(strength) <= 0.001) {
				continue;
			}
			float dist = sqrt(max(d2, 0.0001));
			float inv_f = 1.0 - smoothstep(0.0, rad, dist);
			float falloff = inv_f * inv_f;
			vec3 radial_dir = to_v / dist;
			vec3 bend_dir = radial_dir * 0.72 + d_s.xyz * 0.88;
			// High-frequency disturbed leaf rustle right where objects slice through
			float rustle = 1.0 + sin(TIME * 24.0 + dist * 7.0 + dot(vert_world, vec3(3.1, 2.7, 3.5))) * (0.28 * flutter_w);
			push_acc += bend_dir * (falloff * strength * rustle);
		}
		push_acc *= p_interaction_scale * interact_flex;
		float push_len = length(push_acc);
		if (push_len > 1.15) {
			push_acc *= 1.15 / push_len;
		}
		world_offset += push_acc;
	}

	return inverse(mat3(p_model_matrix)) * world_offset;
}

void apply_tree_weather_and_realism(
	vec3 p_world_pos,
	vec3 p_world_normal,
	bool p_front_facing,
	float p_ao_val,
	bool p_is_foliage,
	float p_backlight_strength,
	float p_snow_mult,
	float p_wetness,
	float p_snow_acc,
	inout vec3 io_albedo,
	inout float io_roughness,
	inout float io_specular,
	inout float io_normal_depth,
	inout float io_ao,
	inout float io_ao_light_affect,
	inout vec3 io_backlight
) {
	float ao_clamped = clamp(p_ao_val, 0.42, 1.0);
	// Subtle baked botanical AO darkening deep interior crown crevices
	io_albedo *= mix(0.66, 1.0, ao_clamped);
	io_ao = min(io_ao, mix(0.48, 1.0, ao_clamped));
	io_ao_light_affect = max(io_ao_light_affect, 0.52);

	vec3 wn = normalize(p_world_normal);
	float raw_up = dot(wn, vec3(0.0, 1.0, 0.0));
	// Double-sided leaf cards collect snow best on sky-facing upper sides; bark strictly on top face
	float up_dot = p_is_foliage
		? (abs(raw_up) * (p_front_facing ? 1.0 : 0.38))
		: clamp(raw_up, 0.0, 1.0);

	// Rain wetness sheen (darkens porous bark & gives subtle glossy sheen to wet leaves)
	float wet = clamp(p_wetness, 0.0, 1.0) * (1.0 - clamp(p_snow_acc * 1.4, 0.0, 1.0));
	if (wet > 0.005) {
		float exp_w = mix(0.45, 1.0, ao_clamped);
		if (p_is_foliage) {
			io_albedo *= mix(1.0, 0.84, wet * exp_w);
			io_roughness = mix(io_roughness, 0.24, wet * 0.55);
			io_specular = mix(io_specular, 0.62, wet * 0.5);
		} else {
			io_albedo *= mix(1.0, 0.64, wet * mix(0.55, 1.0, up_dot));
			io_roughness = mix(io_roughness, 0.34, wet * 0.65);
			io_specular = mix(io_specular, 0.58, wet * 0.45);
		}
	}

	// Dynamic organic snow accumulation settling on upper-facing branches & leaves
	float eff_snow = clamp(p_snow_acc * p_snow_mult, 0.0, 1.0);
	float snow_mask = 0.0;
	if (eff_snow > 0.005) {
		float clump = tc_noise3(p_world_pos * 1.65) * 0.68 + tc_noise3(p_world_pos * 4.8 + vec3(3.1, -1.7, 5.4)) * 0.32;
		float exposure = up_dot * (p_is_foliage ? 0.68 : 0.88) + ao_clamped * (p_is_foliage ? 0.38 : 0.16);
		float field = exposure + (clump - 0.5) * 0.28 - (1.0 - eff_snow) * 1.08;
		snow_mask = smoothstep(0.06, 0.34, field) * smoothstep(0.005, 0.18, eff_snow);

		vec3 snow_col = mix(vec3(0.84, 0.90, 0.97), vec3(0.95, 0.98, 1.0), clump);
		// Subtle crystalline sparkle glint on bright snow
		float glint = smoothstep(0.92, 0.995, tc_hash31(floor(p_world_pos * 34.0)));
		snow_col += vec3(0.14) * glint * snow_mask * (0.4 + 0.6 * ao_clamped);

		io_albedo = mix(io_albedo, snow_col, snow_mask * 0.92);
		io_roughness = mix(io_roughness, 0.48, snow_mask);
		io_specular = mix(io_specular, 0.38, snow_mask);
		io_normal_depth *= mix(1.0, 0.28, snow_mask);
	}

	// Sunlit foliage translucency (dimmed where snow blankets the leaf)
	if (p_is_foliage && p_backlight_strength > 0.001) {
		io_backlight = io_albedo * p_backlight_strength * mix(0.32, 1.0, ao_clamped) * (1.0 - snow_mask * 0.78);
	}
}
