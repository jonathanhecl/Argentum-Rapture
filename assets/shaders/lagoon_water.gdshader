shader_type spatial;
render_mode blend_mix, cull_disabled, specular_schlick_ggx;

uniform sampler2D normal_tex_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_texture : hint_depth_texture, filter_linear_mipmap;
uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;

uniform vec4 shallow_color : source_color = vec4(0.18, 0.46, 0.44, 1.0);
uniform vec4 deep_color : source_color = vec4(0.04, 0.14, 0.24, 1.0);
uniform vec4 foam_color : source_color = vec4(0.92, 0.96, 0.98, 1.0);
uniform vec3 sun_direction = vec3(-0.51, 0.53, 0.67);
uniform vec4 sun_color : source_color = vec4(1.0, 0.90, 0.72, 1.0);

uniform float wave_scale : hint_range(0.02, 1.0) = 0.16;
uniform float wave_speed : hint_range(0.0, 2.0) = 0.45;
uniform float wave_height : hint_range(0.0, 0.15) = 0.022;
uniform float normal_strength : hint_range(0.0, 2.0) = 0.62;
uniform float refraction_strength : hint_range(0.0, 0.15) = 0.028;
uniform float depth_absorption : hint_range(0.2, 6.0) = 1.65;
uniform float caustic_intensity : hint_range(0.0, 2.0) = 0.48;
uniform float foam_width : hint_range(0.02, 1.0) = 0.26;

varying vec3 v_world_pos;
varying float v_shore_factor;

float wave_elevation(vec2 p, float t) {
	float w = 0.0;
	w += sin(dot(p, vec2(0.86, 0.51)) * 1.15 - t * 1.9) * 0.42;
	w += sin(dot(p, vec2(-0.62, 0.78)) * 1.75 - t * 2.4) * 0.28;
	w += sin(dot(p, vec2(0.95, -0.31)) * 2.65 - t * 3.1) * 0.18;
	w += sin(dot(p, vec2(-0.34, -0.94)) * 3.85 - t * 3.7) * 0.12;
	return w;
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// COLOR.r encodes shoreline damping (0 right at sand lip, 1 in deeper lagoon)
	float shore = clamp(COLOR.r, 0.0, 1.0);
	float damp = smoothstep(0.0, 0.55, shore);
	float disp = wave_elevation(wp.xz, TIME * (wave_speed * 2.2)) * wave_height * damp;
	VERTEX.y += disp;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_shore_factor = shore;
}

float caustic_pattern(vec2 p, float t) {
	vec2 uv1 = p * 1.35 + vec2(t * 0.18, -t * 0.12);
	vec2 uv2 = p * 1.75 - vec2(t * 0.15, t * 0.14);
	float n1 = texture(normal_tex_a, uv1).r;
	float n2 = texture(normal_tex_b, uv2).g;
	float c = abs(n1 - n2);
	return pow(clamp(1.0 - c * 3.1, 0.0, 1.0), 4.0);
}

void fragment() {
	float t = TIME * wave_speed;
	vec2 base_uv = v_world_pos.xz * wave_scale;

	vec2 uv_a = base_uv + vec2(t * 0.095, t * 0.052);
	vec2 uv_b = base_uv * 1.42 + vec2(-t * 0.072, t * 0.088);
	vec3 n_a = texture(normal_tex_a, uv_a).rgb * 2.0 - 1.0;
	vec3 n_b = texture(normal_tex_b, uv_b).rgb * 2.0 - 1.0;

	// Combine tangent-space wave normals cleanly
	vec3 wn = normalize(vec3((n_a.xy + n_b.xy) * normal_strength, 1.0));
	NORMAL_MAP = wn * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;

	// True water column depth via depth_texture
	float raw_depth = texture(depth_texture, SCREEN_UV).r;
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, raw_depth);
	vec4 view_pos = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	view_pos.xyz /= max(view_pos.w, 0.0001);
	float scene_depth = -view_pos.z;
	float water_surface_depth = -VERTEX.z;
	float water_depth = max(scene_depth - water_surface_depth, 0.0);

	// Softly attenuated refraction near shallow shoreline
	float refract_fade = smoothstep(0.0, 0.35, water_depth);
	vec2 refract_offset = wn.xy * refraction_strength * refract_fade;
	vec2 refr_uv = clamp(SCREEN_UV + refract_offset, vec2(0.001), vec2(0.999));

	// Avoid pulling pixels from dry foreground objects
	float refr_raw_depth = texture(depth_texture, refr_uv).r;
	vec4 refr_view = INV_PROJECTION_MATRIX * vec4(vec3(refr_uv * 2.0 - 1.0, refr_raw_depth), 1.0);
	refr_view.xyz /= max(refr_view.w, 0.0001);
	float refr_depth = max((-refr_view.z) - water_surface_depth, 0.0);
	if (refr_depth <= 0.001) {
		refr_uv = SCREEN_UV;
		refr_depth = water_depth;
	}

	vec3 under_col = texture(screen_texture, refr_uv).rgb;

	// Beer-Lambert depth absorption into turquoise shallows -> deep slate-blue lagoon
	float absorption = 1.0 - exp(-refr_depth * depth_absorption);
	vec3 tint = mix(shallow_color.rgb, deep_color.rgb, smoothstep(0.18, 1.8, refr_depth));
	vec3 refracted = mix(under_col, tint, clamp(absorption * 0.92, 0.0, 0.94));

	// Sunlit animated caustics on shallow submerged sand bed
	float caustics = caustic_pattern(v_world_pos.xz * 0.38, TIME * (wave_speed * 2.0));
	float caustic_mask = exp(-refr_depth * 1.45) * smoothstep(0.015, 0.14, refr_depth);
	refracted += sun_color.rgb * caustics * caustic_mask * caustic_intensity;

	// Schlick Fresnel sky reflection
	vec3 world_n = normalize((INV_VIEW_MATRIX * vec4(normalize(NORMAL + vec3(wn.x, 0.0, wn.y) * 0.45), 0.0)).xyz);
	vec3 view_dir = normalize(VIEW);
	float ndotv = clamp(dot(normalize(NORMAL), view_dir), 0.0, 1.0);
	float fresnel = mix(0.04, 0.88, pow(1.0 - ndotv, 4.2));

	vec3 refl_dir = reflect(-normalize((INV_VIEW_MATRIX * vec4(view_dir, 0.0)).xyz), world_n);
	vec3 sky_horizon = vec3(0.68, 0.72, 0.68);
	vec3 sky_zenith = vec3(0.16, 0.34, 0.62);
	vec3 sky_refl = mix(sky_horizon, sky_zenith, clamp(refl_dir.y * 1.6, 0.0, 1.0));

	// Crisp sun sparkle highlight on wave crests
	vec3 sun_dir_w = normalize(sun_direction);
	float sun_spec = pow(max(dot(refl_dir, sun_dir_w), 0.0), 160.0) * 1.6;
	sky_refl += sun_color.rgb * sun_spec;

	// Rhythmic shoreline lapping foam
	float swash = sin(water_depth * 24.0 - TIME * 2.6 + (n_a.x + n_b.y) * 2.8) * 0.5 + 0.5;
	float edge_foam = smoothstep(foam_width, 0.015, water_depth);
	float foam_band = edge_foam * smoothstep(0.28, 0.78, swash * 0.78 + n_a.x * 0.35);
	float lip_foam = smoothstep(0.065, 0.0, water_depth) * 0.75;
	float foam = clamp(max(foam_band * 0.82, lip_foam), 0.0, 1.0);

	// Soft crest foam far from shore
	float crest_foam = smoothstep(0.58, 0.92, (n_a.z + n_b.z) * 0.5) * smoothstep(0.4, 1.2, refr_depth) * 0.06;
	foam = clamp(foam + crest_foam, 0.0, 1.0);

	vec3 final_col = mix(refracted, sky_refl, fresnel);
	final_col = mix(final_col, foam_color.rgb, foam * 0.86);

	ALBEDO = final_col;
	ROUGHNESS = mix(0.045, 0.38, foam);
	SPECULAR = 0.85;
	METALLIC = 0.0;
	// Feather the very 2.5cm waterline lip so water meets wet sand seamlessly
	ALPHA = smoothstep(0.0, 0.025, water_depth);
}
