shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, unshaded;

global uniform vec2 wind_direction;
global uniform float wind_strength;
global uniform float wind_speed;

uniform float wind_sway_amount = 0.0;
uniform float wind_leaf_flutter = 0.0;
uniform float wind_height_scale = 4.6;

uniform vec3 cutout_target_pos = vec3(0.0);
uniform vec3 cutout_camera_pos = vec3(0.0);
uniform float cutout_feet_y = 0.0;
uniform float cutout_active = 0.0;
uniform float cutout_inner_radius = 1.15;
uniform float cutout_outer_radius = 1.48;
uniform float object_fade_alpha : hint_range(0.0, 1.0) = 0.22;
uniform bool use_feet_mask = false;

varying vec3 v_world_pos;

void vertex() {
	if (wind_sway_amount > 0.001) {
		float h = clamp(VERTEX.y / max(wind_height_scale, 0.25), 0.0, 1.35);
		float bend = h * h;
		vec3 root_world = MODEL_MATRIX[3].xyz;
		vec2 wdir = normalize(wind_direction + vec2(0.0001, 0.0));
		vec2 perp_dir = vec2(-wdir.y, wdir.x);
		float phase = dot(root_world.xz, wdir) * 0.24;
		float primary = sin(TIME * wind_speed * 0.85 - phase) * 0.65
			+ sin(TIME * wind_speed * 1.48 - phase * 1.7 + root_world.z * 0.19) * 0.35;
		float gust_bias = 0.28 + 0.72 * primary;
		float cross_sway = sin(TIME * wind_speed * 0.62 + root_world.x * 0.43 + phase) * 0.24;
		vec2 world_disp = (wdir * gust_bias + perp_dir * cross_sway) * wind_strength * wind_sway_amount * bend;

		if (wind_leaf_flutter > 0.001) {
			vec3 vert_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
			float canopy_mask = smoothstep(0.22, 0.62, h);
			float flutter_a = sin(TIME * (wind_speed * 3.8 + 1.2) + vert_world.x * 2.9 + vert_world.y * 2.1);
			float flutter_b = cos(TIME * (wind_speed * 4.7 + 0.7) + vert_world.z * 3.2 - vert_world.y * 1.7);
			world_disp += (wdir * flutter_a + perp_dir * flutter_b) * wind_leaf_flutter * (0.45 + wind_strength * 0.85) * canopy_mask;
		}

		vec3 world_offset = vec3(world_disp.x, -length(world_disp) * 0.16, world_disp.y);
		vec3 local_disp = inverse(mat3(MODEL_MATRIX)) * world_offset;
		VERTEX += local_disp;
	}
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
