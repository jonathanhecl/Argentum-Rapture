shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

global uniform vec2 wind_direction;
global uniform float wind_speed;
global uniform float cloud_coverage;
global uniform float cloud_darkness;
global uniform float rain_intensity;
global uniform float rain_wetness;
global uniform float lightning_flash;
global uniform float snow_accumulation;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_tex : filter_linear_mipmap, repeat_enable;

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform float normal_scale : hint_range(0.0, 4.0) = 1.0;
uniform float roughness_val : hint_range(0.0, 1.0) = 1.0;
uniform float specular_val : hint_range(0.0, 1.0) = 0.5;
uniform bool has_roughness_tex = true;
uniform vec4 dry_rect = vec4(0.0, 0.0, 0.0, 0.0);

uniform vec2 basin_center = vec2(28.0, 3.5);
uniform vec2 basin_radii = vec2(10.6, 11.2);
uniform float cutout_wd = 1.2;

varying vec3 v_world_pos;

#include "res://assets/shaders/world_ground_common.gdshaderinc"

float get_water_distance(vec2 xz) {
	vec2 d = (xz - basin_center) / basin_radii;
	float base_dist = (length(d) - 1.0) * min(basin_radii.x, basin_radii.y);
	float undulation = 0.65 * sin(xz.y * 0.42) + 0.35 * cos(xz.y * 0.85);
	return base_dist + undulation;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float water_dist = get_water_distance(v_world_pos.xz);
	if (water_dist < cutout_wd) {
		discard;
	}

	float puddle_allow = smoothstep(3.6, 5.2, water_dist);

	vec3 out_alb;
	vec3 out_nrm;
	float out_nrm_depth;
	float out_rgh;
	float out_spec;
	vec3 out_emit;

	shade_world_ground(
		v_world_pos,
		albedo_color.rgb,
		albedo_tex,
		normal_tex,
		roughness_tex,
		has_roughness_tex,
		normal_scale,
		roughness_val,
		specular_val,
		dry_rect,
		puddle_allow,
		wind_direction,
		wind_speed,
		cloud_coverage,
		cloud_darkness,
		rain_intensity,
		rain_wetness,
		lightning_flash,
		snow_accumulation,
		CAMERA_POSITION_WORLD,
		out_alb,
		out_nrm,
		out_nrm_depth,
		out_rgh,
		out_spec,
		out_emit
	);

	ALBEDO = out_alb;
	NORMAL_MAP = out_nrm;
	NORMAL_MAP_DEPTH = out_nrm_depth;
	ROUGHNESS = out_rgh;
	SPECULAR = out_spec;
	METALLIC = 0.0;
	EMISSION = out_emit;
}
