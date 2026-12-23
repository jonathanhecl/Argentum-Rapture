shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

global uniform vec2 wind_direction;
global uniform float wind_strength;
global uniform float wind_speed;
global uniform float rain_wetness;
global uniform float snow_accumulation;
global uniform sampler2D foliage_interactor_tex;
global uniform int foliage_interactor_count;

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D albedo_texture : source_color, hint_default_white, filter_linear_mipmap, repeat_disable;
uniform float alpha_scissor_threshold : hint_range(0.0, 1.0) = 0.45;

uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform float specular : hint_range(0.0, 1.0) = 0.28;
uniform sampler2D metallic_texture : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform vec4 metallic_texture_channel = vec4(1.0, 0.0, 0.0, 0.0);

uniform float roughness : hint_range(0.0, 1.0) = 1.0;
uniform sampler2D roughness_texture : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform vec4 roughness_texture_channel = vec4(1.0, 0.0, 0.0, 0.0);

uniform bool use_normal_map = false;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap, repeat_disable;
uniform float normal_scale : hint_range(-16.0, 16.0) = 1.0;

uniform bool use_emission = false;
uniform bool has_emission_texture = false;
uniform int emission_operator = 0;
uniform vec3 emission_color : source_color = vec3(0.0);
uniform float emission_energy = 1.0;
uniform sampler2D emission_texture : source_color, hint_default_black, filter_linear_mipmap, repeat_disable;

uniform bool use_ao = false;
uniform sampler2D ao_texture : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform vec4 ao_texture_channel = vec4(1.0, 0.0, 0.0, 0.0);
uniform float ao_light_affect = 0.0;

uniform vec3 uv1_scale = vec3(1.0, 1.0, 1.0);
uniform vec3 uv1_offset = vec3(0.0, 0.0, 0.0);

uniform float wind_sway_amount = 0.24;
uniform float wind_leaf_flutter = 0.085;
uniform float wind_height_scale = 5.5;
uniform bool use_vertex_wind_weights = false;
uniform bool use_vertex_ao = false;
uniform bool is_foliage_surface = true;
uniform float interaction_scale = 1.0;
uniform float snow_receptivity = 1.0;
uniform float backlight_strength = 0.34;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying float v_ao;

#include "res://assets/shaders/tree_common.gdshaderinc"

void vertex() {
	UV = UV * uv1_scale.xy + uv1_offset.xy;
	VERTEX += compute_tree_local_offset(
		VERTEX,
		UV2,
		MODEL_MATRIX,
		use_vertex_wind_weights,
		wind_sway_amount,
		wind_leaf_flutter,
		wind_height_scale,
		interaction_scale,
		wind_direction,
		wind_strength,
		wind_speed,
		foliage_interactor_tex,
		foliage_interactor_count
	);
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_ao = use_vertex_ao ? COLOR.r : 1.0;
}

void fragment() {
	vec4 alb = texture(albedo_texture, UV) * albedo_color;
	ALPHA = alb.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor_threshold;

	vec3 out_alb = alb.rgb;
	float met_tex = dot(texture(metallic_texture, UV), metallic_texture_channel);
	METALLIC = met_tex * metallic;
	float out_spec = specular;

	float rough_tex = dot(texture(roughness_texture, UV), roughness_texture_channel);
	float out_rgh = rough_tex * roughness;
	float out_nrm_depth = normal_scale;
	float out_ao = use_ao ? dot(texture(ao_texture, UV), ao_texture_channel) : 1.0;
	float out_ao_affect = use_ao ? ao_light_affect : 0.0;
	vec3 out_backlight = vec3(0.0);

	apply_tree_weather_and_realism(
		v_world_pos,
		v_world_normal,
		FRONT_FACING,
		v_ao,
		is_foliage_surface,
		backlight_strength,
		snow_receptivity,
		rain_wetness,
		snow_accumulation,
		out_alb,
		out_rgh,
		out_spec,
		out_nrm_depth,
		out_ao,
		out_ao_affect,
		out_backlight
	);

	ALBEDO = out_alb;
	SPECULAR = out_spec;
	ROUGHNESS = out_rgh;
	AO = out_ao;
	AO_LIGHT_AFFECT = out_ao_affect;
	if (is_foliage_surface && backlight_strength > 0.001) {
		BACKLIGHT = out_backlight;
	}

	if (use_normal_map) {
		NORMAL_MAP = texture(normal_texture, UV).xyz;
		NORMAL_MAP_DEPTH = out_nrm_depth;
	}

	if (use_emission) {
		vec3 emit_tex = has_emission_texture ? texture(emission_texture, UV).rgb : vec3(0.0);
		if (emission_operator == 1 && has_emission_texture) {
			EMISSION = emission_color * emit_tex * emission_energy;
		} else {
			EMISSION = (emission_color + emit_tex) * emission_energy;
		}
	}
}
