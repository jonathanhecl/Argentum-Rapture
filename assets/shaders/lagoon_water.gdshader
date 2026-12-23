shader_type spatial;
render_mode blend_mix, cull_disabled, specular_schlick_ggx;

uniform sampler2D normal_tex_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_texture : hint_depth_texture, filter_linear_mipmap;
uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;

uniform vec4 shallow_color : source_color = vec4(0.07, 0.32, 0.30, 1.0);
uniform vec4 deep_color : source_color = vec4(0.015, 0.10, 0.16, 1.0);
uniform vec4 foam_color : source_color = vec4(0.92, 0.96, 0.98, 1.0);
uniform vec3 sun_direction = vec3(-0.51, 0.53, 0.67);
uniform vec4 sun_color : source_color = vec4(1.0, 0.90, 0.72, 1.0);

global uniform vec2 wind_direction;
global uniform float wind_strength;
global uniform float wind_speed;
uniform float rain_intensity : hint_range(0.0, 1.0) = 0.0;

uniform float wave_scale : hint_range(0.02, 1.0) = 0.11;
uniform float wave_speed : hint_range(0.0, 2.0) = 0.40;
uniform float wave_height : hint_range(0.0, 0.15) = 0.016;
uniform float normal_strength : hint_range(0.0, 2.0) = 0.42;
uniform float refraction_strength : hint_range(0.0, 0.15) = 0.020;
uniform float depth_absorption : hint_range(0.2, 6.0) = 0.72;
uniform float caustic_intensity : hint_range(0.0, 2.0) = 0.44;
uniform float foam_width : hint_range(0.02, 1.0) = 0.18;

varying vec3 v_world_pos;
varying float v_shore_factor;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

// Procedural expanding concentric raindrop ripples across two offset cell layers
vec2 rain_ripples_layer(vec2 p, float t) {
	vec2 cell = floor(p);
	vec2 local = fract(p);
	vec2 grad = vec2(0.0);
	for (int dy = -1; dy <= 1; dy++) {
		for (int dx = -1; dx <= 1; dx++) {
			vec2 nb = vec2(float(dx), float(dy));
			vec2 id = cell + nb;
			vec2 rnd = hash22(id);
			vec2 center = nb + mix(vec2(0.22), vec2(0.78), rnd) - local;
			float dist = length(center);
			float cycle = fract(t * 0.92 + hash21(id));
			float radius = cycle * 0.62;
			float diff = dist - radius;
			float ring = sin(diff * 46.0) * exp(-abs(diff) * 18.0) * (1.0 - cycle);
			float fade = smoothstep(0.02, 0.08, dist) * smoothstep(0.72, 0.24, dist);
			grad += (center / max(dist, 0.001)) * ring * fade;
		}
	}
	return grad;
}

vec2 rain_ripples(vec2 p, float t) {
	return rain_ripples_layer(p * 1.95, t);
}

float wave_elevation(vec2 p, float t) {
	float w = 0.0;
	w += sin(dot(p, vec2(0.86, 0.51)) * 1.10 - t * 1.7) * 0.42;
	w += sin(dot(p, vec2(-0.62, 0.78)) * 1.65 - t * 2.2) * 0.28;
	w += sin(dot(p, vec2(0.95, -0.31)) * 2.45 - t * 2.9) * 0.18;
	w += sin(dot(p, vec2(-0.34, -0.94)) * 3.45 - t * 3.4) * 0.12;
	return w;
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// COLOR.r encodes shoreline damping (0 right at sand lip, 1 in deeper lagoon)
	float shore = clamp(COLOR.r, 0.0, 1.0);
	float damp = smoothstep(0.0, 0.55, shore);
	float dyn_height = wave_height * (0.75 + wind_strength * 0.75);
	float dyn_speed = wave_speed * (0.75 + wind_speed * 0.35);
	float disp = wave_elevation(wp.xz, TIME * (dyn_speed * 2.1)) * dyn_height * damp;
	VERTEX.y += disp;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_shore_factor = shore;
}

float caustic_pattern(vec2 p, float t) {
	vec2 uv1 = p * 1.15 + vec2(t * 0.14, -t * 0.09);
	vec2 uv2 = p * 1.52 - vec2(t * 0.11, t * 0.12);
	float n1 = texture(normal_tex_a, uv1).r;
	float n2 = texture(normal_tex_b, uv2).g;
	float c = abs(n1 - n2);
	return pow(clamp(1.0 - c * 3.4, 0.0, 1.0), 4.0);
}

// Reconstruct true vertical water depth and optical ray depth using Godot 4.7 Forward+ Reverse-Z
void sample_water_depth(
	vec2 uv,
	vec3 water_view_pos,
	float water_world_y,
	mat4 inv_proj,
	mat4 inv_view,
	out float vertical_depth,
	out float optical_depth
) {
	float raw_depth = texture(depth_texture, uv).r;
	if (raw_depth <= 0.00001) {
		vertical_depth = 3.0;
		optical_depth = 4.5;
		return;
	}
	vec4 view_pos = inv_proj * vec4(uv * 2.0 - 1.0, raw_depth, 1.0);
	if (abs(view_pos.w) < 0.0001) {
		vertical_depth = 3.0;
		optical_depth = 4.5;
		return;
	}
	view_pos.xyz /= view_pos.w;
	vec3 scene_world_pos = (inv_view * vec4(view_pos.xyz, 1.0)).xyz;
	vertical_depth = max(water_world_y - scene_world_pos.y, 0.0);
	optical_depth = clamp(length(view_pos.xyz - water_view_pos), 0.0, 8.0);
}

void fragment() {
	float t = TIME * wave_speed * (0.75 + wind_speed * 0.35);
	vec2 p = v_world_pos.xz;
	vec2 wdir = normalize(wind_direction + vec2(0.0001, 0.0));
	vec2 wperp = vec2(-wdir.y, wdir.x);

	// Subtle domain warp to keep wave patterns organic and non-repeating
	vec2 warp = vec2(
		sin(p.y * 0.22 + t * 0.35),
		cos(p.x * 0.19 - t * 0.30)
	) * 0.06;

	vec2 uv_a1 = p * wave_scale + warp + wdir * (t * 0.082);
	vec2 uv_a2 = p * (wave_scale * 1.91) - warp * 0.6 + (-wdir * 0.044 + wperp * 0.056) * t;
	vec2 uv_b = p * 0.16 + warp * 0.8 + (wdir * 0.052 - wperp * 0.042) * t;

	vec3 n_a1 = texture(normal_tex_a, uv_a1).rgb * 2.0 - 1.0;
	vec3 n_a2 = texture(normal_tex_a, uv_a2).rgb * 2.0 - 1.0;
	vec3 n_b = texture(normal_tex_b, uv_b).rgb * 2.0 - 1.0;

	float dyn_normal = normal_strength * (0.76 + wind_strength * 0.42);
	vec2 n_xy = (n_a1.xy * 0.52 + n_a2.xy * 0.26 + n_b.xy * 0.42) * dyn_normal;

	float vertical_depth = 0.0;
	float optical_depth = 0.0;
	sample_water_depth(SCREEN_UV, VERTEX, v_world_pos.y, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, vertical_depth, optical_depth);

	// Add expanding concentric raindrop ripples when raining
	if (rain_intensity > 0.01) {
		float rain_mask = smoothstep(0.02, 0.14, vertical_depth);
		n_xy += rain_ripples(p, TIME) * (rain_intensity * 0.48 * rain_mask);
	}

	vec3 wn = normalize(vec3(n_xy, 1.0));
	NORMAL_MAP = wn * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;

	// True horizontal-plane world normal for Fresnel and sky/treeline reflections
	vec3 world_n = normalize(vec3(wn.x, 1.0, wn.y));

	// Depth-validated refraction (prevents pulling dry boots/reeds/foreground pixels)
	float refract_fade = smoothstep(0.0, 0.22, vertical_depth);
	vec2 refr_uv = SCREEN_UV;
	float refr_vert = vertical_depth;
	float refr_optical = optical_depth;
	if (refract_fade >= 0.01) {
		vec2 refract_offset = wn.xy * refraction_strength * refract_fade;
		vec2 cand_uv = clamp(SCREEN_UV + refract_offset, vec2(0.001), vec2(0.999));
		float cand_vert = 0.0;
		float cand_optical = 0.0;
		sample_water_depth(cand_uv, VERTEX, v_world_pos.y, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, cand_vert, cand_optical);
		if (cand_vert > 0.002) {
			refr_uv = cand_uv;
			refr_vert = cand_vert;
			refr_optical = cand_optical;
		}
	}

	vec3 under_col = texture(screen_texture, refr_uv).rgb;

	// Crystal-clear Beer-Lambert absorption using vertical-biased depth so sand & fish stay visible from eye level
	float absorb_depth = mix(refr_vert, refr_optical, 0.28);
	vec3 transmittance = exp(-absorb_depth * vec3(0.85, 0.34, 0.22) * depth_absorption);
	vec3 scatter_col = mix(shallow_color.rgb, deep_color.rgb, 1.0 - exp(-refr_vert * 1.15));
	vec3 underwater = under_col * transmittance + scatter_col * (1.0 - transmittance);

	// Dancing sunlit caustics on shallow submerged sand bed (attenuated during overcast/rain)
	float sun_vis = 1.0 - rain_intensity * 0.70;
	float caustic_mask = smoothstep(0.02, 0.16, refr_vert) * exp(-refr_vert * 1.35);
	if (caustic_mask * sun_vis >= 0.01) {
		float caustics = caustic_pattern(p * 0.42 + wn.xy * 0.08, TIME * (wave_speed * 1.8));
		underwater += sun_color.rgb * caustics * caustic_mask * caustic_intensity * sun_vis;
	}

	// Tamed grazing Fresnel so shallow water stays transparent from player eye level
	vec3 view_dir_w = normalize(CAMERA_POSITION_WORLD - v_world_pos);
	float ndotv = clamp(dot(world_n, view_dir_w), 0.0, 1.0);
	float fresnel = clamp(0.02 + 0.50 * pow(1.0 - ndotv, 4.2), 0.02, 0.46) * smoothstep(0.03, 0.40, refr_vert);

	// Sky + distant forest treeline silhouette reflection matching active weather
	vec3 refl_dir = reflect(-view_dir_w, world_n);
	vec3 sky_horizon = vec3(0.52, 0.56, 0.54) * mix(1.0, 0.58, rain_intensity);
	vec3 sky_zenith = vec3(0.11, 0.26, 0.52) * mix(1.0, 0.58, rain_intensity);
	vec3 sky_refl = mix(sky_horizon, sky_zenith, clamp(refl_dir.y * 1.65, 0.0, 1.0));

	float tree_ang = atan(refl_dir.z, refl_dir.x);
	float tree_height = 0.075 + 0.045 * sin(tree_ang * 13.0) + 0.025 * cos(tree_ang * 29.0);
	float tree_mask = 1.0 - smoothstep(tree_height - 0.03, tree_height + 0.045, refl_dir.y);
	vec3 tree_col = vec3(0.06, 0.11, 0.08) * mix(1.0, 0.65, rain_intensity);
	vec3 refl_col = mix(sky_refl, tree_col, tree_mask * 0.70 * smoothstep(-0.08, 0.04, refl_dir.y));

	// Subtle backlit emerald subsurface scattering on wave crests
	vec3 sun_dir_w = normalize(sun_direction);
	float crest_sss = pow(clamp(dot(view_dir_w, -sun_dir_w + world_n * 0.55), 0.0, 1.0), 3.2);
	vec3 sss = vec3(0.04, 0.22, 0.19) * crest_sss * smoothstep(0.08, 0.45, refr_vert) * 0.12 * sun_vis;

	// Crisp sun sparkle glint on wave facets
	float sun_spec = pow(max(dot(refl_dir, sun_dir_w), 0.0), 260.0) * 1.10 * sun_vis;
	refl_col += sun_color.rgb * sun_spec;

	// Delicate shoreline lapping foam strictly near vertical_depth < foam_width
	float swash_phase = vertical_depth * 26.0 - TIME * (2.15 + wind_speed * 0.35) + (n_a1.x + n_b.y) * 2.2;
	float swash = sin(swash_phase) * 0.5 + 0.5;
	float edge_foam = smoothstep(foam_width, 0.015, vertical_depth);
	float lace_break = smoothstep(0.38, 0.84, swash * 0.72 + n_a2.x * 0.28 + n_b.y * 0.22);
	float lip_foam = smoothstep(0.042, 0.0, vertical_depth) * 0.64;
	float foam = clamp(max(edge_foam * lace_break * 0.58, lip_foam), 0.0, 1.0);

	// Emit already-lit underwater refraction + Fresnel reflection so Godot does not double-light it
	vec3 water_radiance = mix(underwater, refl_col, fresnel) + sss;
	EMISSION = water_radiance * (1.0 - foam * 0.78);
	// Foam lives in ALBEDO so it receives real directional sun & tree shadows
	ALBEDO = mix(vec3(0.01, 0.02, 0.03), foam_color.rgb, foam * 0.88);
	ROUGHNESS = mix(0.035, 0.42, foam);
	SPECULAR = 0.58;
	METALLIC = 0.0;
	// Feather the very 3.2cm waterline lip so water meets wet sand seamlessly
	ALPHA = smoothstep(0.0, 0.032, vertical_depth);
}
