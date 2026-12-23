shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

global uniform float rain_wetness;
global uniform float snow_accumulation;

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D albedo_texture : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;

uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform float specular : hint_range(0.0, 1.0) = 0.45;
uniform float roughness : hint_range(0.0, 1.0) = 1.0;
uniform sampler2D roughness_texture : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 roughness_texture_channel = vec4(1.0, 0.0, 0.0, 0.0);

uniform bool use_normal_map = false;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float normal_scale : hint_range(-16.0, 16.0) = 1.0;

uniform vec3 uv1_scale = vec3(1.0, 1.0, 1.0);
uniform vec3 uv1_offset = vec3(0.0, 0.0, 0.0);

uniform bool use_vertex_ao = false;
uniform float snow_receptivity : hint_range(0.0, 1.5) = 1.0;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying float v_ao;

float rw_hash31(vec3 p_pos) {
	p_pos = fract(p_pos * vec3(0.1031, 0.1030, 0.0973));
	p_pos += dot(p_pos, p_pos.yxz + 33.33);
	return fract((p_pos.x + p_pos.y) * p_pos.z);
}

float rw_noise3(vec3 p_pos) {
	vec3 i = floor(p_pos);
	vec3 f = fract(p_pos);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = rw_hash31(i + vec3(0.0, 0.0, 0.0));
	float n100 = rw_hash31(i + vec3(1.0, 0.0, 0.0));
	float n010 = rw_hash31(i + vec3(0.0, 1.0, 0.0));
	float n110 = rw_hash31(i + vec3(1.0, 1.0, 0.0));
	float n001 = rw_hash31(i + vec3(0.0, 0.0, 1.0));
	float n101 = rw_hash31(i + vec3(1.0, 0.0, 1.0));
	float n011 = rw_hash31(i + vec3(0.0, 1.0, 1.0));
	float n111 = rw_hash31(i + vec3(1.0, 1.0, 1.0));
	float nx00 = mix(n000, n100, f.x);
	float nx10 = mix(n010, n110, f.x);
	float nx01 = mix(n001, n101, f.x);
	float nx11 = mix(n011, n111, f.x);
	float nxy0 = mix(nx00, nx10, f.y);
	float nxy1 = mix(nx01, nx11, f.y);
	return mix(nxy0, nxy1, f.z);
}

void vertex() {
	UV = UV * uv1_scale.xy + uv1_offset.xy;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_ao = use_vertex_ao ? COLOR.r : 1.0;
}

void fragment() {
	vec3 alb = texture(albedo_texture, UV).rgb * albedo_color.rgb;
	float rgh = dot(texture(roughness_texture, UV), roughness_texture_channel) * roughness;
	float spec = specular;
	float nrm_depth = normal_scale;

	float ao_val = clamp(v_ao, 0.42, 1.0);
	alb *= mix(0.62, 1.0, ao_val);

	vec3 wn = normalize(v_world_normal);
	float up_dot = clamp(wn.y, 0.0, 1.0);

	// Rain wetness darkens porous stone and lowers roughness on exposed faces
	float wet = clamp(rain_wetness, 0.0, 1.0) * (1.0 - clamp(snow_accumulation * 1.35, 0.0, 1.0));
	if (wet > 0.005) {
		float wet_mask = wet * mix(0.55, 1.0, up_dot);
		alb *= mix(1.0, 0.58, wet_mask);
		rgh = mix(rgh, 0.24, wet_mask * 0.72);
		spec = mix(spec, 0.65, wet_mask * 0.58);
	}

	// Dynamic organic snow settling on upward-facing rock ledges & crevices
	float eff_snow = clamp(snow_accumulation * snow_receptivity, 0.0, 1.0);
	if (eff_snow > 0.005) {
		float clump = rw_noise3(v_world_pos * 1.85) * 0.68 + rw_noise3(v_world_pos * 5.2 + vec3(2.3, -4.1, 1.7)) * 0.32;
		float field = up_dot * 0.92 + (1.0 - ao_val) * 0.16 + (clump - 0.5) * 0.26 - (1.0 - eff_snow) * 1.06;
		float s_mask = smoothstep(0.08, 0.34, field) * smoothstep(0.005, 0.18, eff_snow);

		vec3 snow_col = mix(vec3(0.84, 0.90, 0.97), vec3(0.95, 0.98, 1.0), clump);
		float glint = smoothstep(0.93, 0.996, rw_hash31(floor(v_world_pos * 32.0)));
		snow_col += vec3(0.14) * glint * s_mask;

		alb = mix(alb, snow_col, s_mask * 0.93);
		rgh = mix(rgh, 0.48, s_mask);
		spec = mix(spec, 0.38, s_mask);
		nrm_depth *= mix(1.0, 0.26, s_mask);
	}

	ALBEDO = alb;
	METALLIC = metallic;
	ROUGHNESS = rgh;
	SPECULAR = spec;
	AO = mix(0.45, 1.0, ao_val);
	AO_LIGHT_AFFECT = 0.55;

	if (use_normal_map) {
		NORMAL_MAP = texture(normal_texture, UV).xyz;
		NORMAL_MAP_DEPTH = nrm_depth;
	}
}
