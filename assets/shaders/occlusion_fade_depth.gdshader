shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, unshaded;

global uniform vec2 wind_direction;
global uniform float wind_strength;
global uniform float wind_speed;
global uniform sampler2D foliage_interactor_tex;
global uniform int foliage_interactor_count;

uniform float wind_sway_amount = 0.0;
uniform float wind_leaf_flutter = 0.0;
uniform float wind_height_scale = 4.6;
uniform bool use_vertex_wind_weights = false;
uniform float interaction_scale = 1.0;

uniform vec3 cutout_target_pos = vec3(0.0);
uniform vec3 cutout_camera_pos = vec3(0.0);
uniform float cutout_feet_y = 0.0;
uniform float cutout_active = 0.0;
uniform float cutout_inner_radius = 1.15;
uniform float cutout_outer_radius = 1.48;
uniform float object_fade_alpha : hint_range(0.0, 1.0) = 0.22;
uniform bool use_feet_mask = false;

varying vec3 v_world_pos;

#include "res://assets/shaders/tree_common.gdshaderinc"

void vertex() {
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
}

void fragment() {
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
	if (final_alpha <= 0.01) {
		discard;
	}

	ALBEDO = vec3(0.0);
	ALPHA = 0.0;
	DEPTH = FRAGCOORD.z * 0.9995;
}
