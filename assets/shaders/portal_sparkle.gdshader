shader_type spatial;
render_mode unshaded, fog_disabled, blend_add, depth_draw_never, cull_disabled;

uniform float hdr_boost : hint_range(0.5, 5.0) = 2.4;
uniform int sparkle_style : hint_range(0, 2) = 0;

uniform vec3 cutout_target_pos = vec3(0.0);
uniform vec3 cutout_camera_pos = vec3(0.0);
uniform float cutout_active = 0.0;
uniform float cutout_inner_radius = 1.10;
uniform float cutout_outer_radius = 1.45;

float compute_cutout_visibility(vec3 world_pos) {
	if (cutout_active <= 0.001) {
		return 1.0;
	}
	float base_vis = mix(1.0, 0.22, cutout_active);
	vec3 cam_to_target = cutout_target_pos - cutout_camera_pos;
	float cam_dist = length(cam_to_target);
	if (cam_dist <= 0.15) {
		return base_vis;
	}
	vec3 ray_dir = cam_to_target / cam_dist;
	float proj = dot(world_pos - cutout_camera_pos, ray_dir);
	if (proj <= 0.0 || proj >= cam_dist - 0.08) {
		return base_vis;
	}
	float depth_mask = 1.0 - smoothstep(cam_dist - 0.45, cam_dist - 0.10, proj);
	vec3 perp = (world_pos - cutout_camera_pos) - ray_dir * proj;
	float projected_dist = length(perp) * (cam_dist / max(proj, 0.35));
	float radial_mask = 1.0 - smoothstep(cutout_inner_radius, cutout_outer_radius, projected_dist);
	float circle_clear = depth_mask * radial_mask * cutout_active;
	return clamp(base_vis * (1.0 - circle_clear), 0.0, 1.0);
}

varying vec4 v_color;

void vertex() {
	vec3 p_scale = vec3(
		length(MODEL_MATRIX[0].xyz),
		length(MODEL_MATRIX[1].xyz),
		length(MODEL_MATRIX[2].xyz)
	);
	vec3 world_pos = MODEL_MATRIX[3].xyz;

	if (sparkle_style == 2) {
		// Axial velocity-aligned billboard (preserves particle_flag_align_y = true along MODEL_MATRIX[1])
		vec3 raw_axis = MODEL_MATRIX[1].xyz;
		vec3 axis = length(raw_axis) > 0.0001 ? normalize(raw_axis) : vec3(0.0, 1.0, 0.0);
		vec3 to_cam = CAMERA_POSITION_WORLD - world_pos;
		vec3 view_dir = length(to_cam) > 0.0001 ? normalize(to_cam) : vec3(0.0, 0.0, 1.0);
		vec3 right = cross(axis, view_dir);
		if (dot(right, right) < 0.0001) {
			right = cross(axis, vec3(0.0, 1.0, 0.0));
			if (dot(right, right) < 0.0001) {
				right = vec3(1.0, 0.0, 0.0);
			}
		}
		right = normalize(right);
		vec3 fwd = cross(right, axis);

		float w = max(p_scale.x, 0.001) * 0.42;
		float h = max(p_scale.y, 0.001) * 2.15;
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
			vec4(right * w, 0.0),
			vec4(axis * h, 0.0),
			vec4(fwd, 0.0),
			vec4(world_pos, 1.0)
		);
	} else {
		// Full camera-facing billboard preserving ParticleProcessMaterial scale
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
			INV_VIEW_MATRIX[0] * p_scale.x,
			INV_VIEW_MATRIX[1] * p_scale.y,
			INV_VIEW_MATRIX[2] * p_scale.z,
			MODEL_MATRIX[3]
		);
	}
	v_color = COLOR;
}

void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float r = length(p);
	float edge = smoothstep(0.98, 0.65, r);
	float mask = 0.0;

	if (sparkle_style == 0) {
		// 4-point glittering diamond star sparkle + luminous core
		float core = exp(-r * r * 14.0);
		float spike_h = exp(-abs(p.y) * 14.0) * smoothstep(0.95, 0.05, abs(p.x));
		float spike_v = exp(-abs(p.x) * 14.0) * smoothstep(0.95, 0.05, abs(p.y));
		float diag = exp(-(abs(p.x) + abs(p.y)) * 5.0) * 0.45;
		mask = clamp((core + (spike_h + spike_v) * 0.78 + diag) * edge, 0.0, 1.0);
	} else if (sparkle_style == 1) {
		// Soft glowing essence orb
		float orb = exp(-r * r * 5.2);
		float hot = exp(-r * r * 18.0) * 0.65;
		mask = clamp((orb + hot) * edge, 0.0, 1.0);
	} else {
		// Tapered velocity-aligned light streak with bright leading head
		float end_fade = smoothstep(0.98, 0.45, abs(p.y)) * smoothstep(0.98, 0.30, abs(p.x));
		vec2 ray_p = vec2(p.x * 3.8, p.y * 1.05);
		float body = exp(-dot(ray_p, ray_p) * 3.8);
		vec2 head_p = vec2(p.x * 3.2, (p.y - 0.35) * 2.1);
		float head = exp(-dot(head_p, head_p) * 5.5) * 0.85;
		mask = clamp((body + head) * end_fade, 0.0, 1.0);
	}

	float alpha = clamp(mask * v_color.a, 0.0, 1.0);
	vec3 world_pos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float vis = compute_cutout_visibility(world_pos);
	ALBEDO = v_color.rgb * hdr_boost * alpha * vis;
	ALPHA = alpha * vis;
}
