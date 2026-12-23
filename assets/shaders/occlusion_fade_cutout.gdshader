shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx;

global uniform vec2 wind_direction;
global uniform float wind_strength;
global uniform float wind_speed;
global uniform float rain_wetness;
global uniform float snow_accumulation;
global uniform sampler2D foliage_interactor_tex;
global uniform int foliage_interactor_count;

uniform vec3 cutout_target_pos = vec3(0.0);
uniform vec3 cutout_camera_pos = vec3(0.0);
uniform float cutout_feet_y = 0.0;
uniform float cutout_active = 0.0;
uniform float cutout_inner_radius = 1.15;
uniform float cutout_outer_radius = 1.48;
uniform float object_fade_alpha : hint_range(0.0, 1.0) = 0.22;
uniform bool use_feet_mask = false;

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
	if (alb.a < alpha_scissor_threshold) {
		discard;
	}

	bool is_main_camera = (PROJECTION_MATRIX[3][3] < 0.5) && (distance(CAMERA_POSITION_WORLD, cutout_camera_pos) < 0.5);
	float base_alpha = is_main_camera ? mix(1.0, object_fade_alpha, cutout_active) : 1.0;
	float circle_clear = 0.0;

	if (is_main_camera && cutout_active > 0.001) {
		vec3 cam_to_target = cutout_target_pos - cutout_camera_pos;
		float cam_dist = length(cam_to_target);
		if (cam_dist > 0.15) {
			vec3 ray_dir = cam_to_target / cam_dist;
			float proj = dot(v_world_pos - cutout_camera_pos, ray_dir);
			if (proj > 0.0 && proj < cam_dist - 0.08) {
				float depth_mask = 1.0 - smoothstep(cam_dist - 0.45, cam_dist - 0.10, proj);
				float height_mask = use_feet_mask ? smoothstep(cutout_feet_y + 0.08, cutout_feet_y + 0.38, v_world_pos.y) : 1.0;
				vec3 perp = (v_world_pos - cutout_camera_pos) - ray_dir * proj;
				float projected_dist = length(perp) * (cam_dist / max(proj, 0.35));
				float radial_mask = 1.0 - smoothstep(cutout_inner_radius, cutout_outer_radius, projected_dist);
				circle_clear = depth_mask * height_mask * radial_mask * cutout_active;
			}
		}
	}

	float final_alpha = base_alpha * (1.0 - circle_clear);
	if (final_alpha <= 0.005) {
		discard;
	}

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

	ALPHA = final_alpha;
}
