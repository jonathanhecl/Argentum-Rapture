shader_type spatial;
render_mode unshaded, fog_disabled, blend_add, depth_draw_never, cull_disabled;

uniform float surge : hint_range(0.0, 1.5) = 0.0;
uniform float proximity : hint_range(0.0, 1.0) = 0.0;
uniform float time_offset = 0.0;
uniform float intensity : hint_range(0.05, 3.0) = 0.85;
uniform vec3 rim_color : source_color = vec3(0.14, 0.62, 1.0);
uniform vec3 core_color : source_color = vec3(0.92, 0.98, 1.0);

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

varying vec3 v_obj_pos;

float hash31(vec3 p) {
	vec3 q = fract(p * vec3(443.8975, 397.2973, 491.1871));
	q += dot(q, q.yxz + 19.19);
	return fract((q.x + q.y) * q.z);
}

float noise3d(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = hash31(i);
	float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash31(i + vec3(1.0, 1.0, 1.0));
	float nx00 = mix(n000, n100, f.x);
	float nx10 = mix(n010, n110, f.x);
	float nx01 = mix(n001, n101, f.x);
	float nx11 = mix(n011, n111, f.x);
	return mix(mix(nx00, nx10, f.y), mix(nx01, nx11, f.y), f.z);
}

float fbm3(vec3 p) {
	vec3 q = p;
	float sum = 0.0;
	float amp = 0.55;
	for (int i = 0; i < 3; i++) {
		sum += amp * noise3d(q);
		q = q * 2.05 + vec3(7.1, -11.3, 5.7);
		amp *= 0.5;
	}
	return sum;
}

void vertex() {
	v_obj_pos = VERTEX;
	float t = TIME * (1.8 + surge * 1.1) + time_offset;
	float wave = sin(VERTEX.x * 7.0 + t * 2.3) * cos(VERTEX.z * 7.0 - t * 1.9)
		+ 0.5 * sin(VERTEX.y * 9.0 + t * 3.1);
	VERTEX += NORMAL * (wave * (0.018 + surge * 0.022));
}

void fragment() {
	float t = TIME * 1.45 + time_offset;
	float ndotv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float soft_tube = pow(ndotv, 1.35);

	float plasma = fbm3(v_obj_pos * 4.2 + vec3(sin(t * 0.7), cos(t * 0.9), t * 1.3));
	float hot = smoothstep(0.32, 0.85, plasma);

	vec3 col = mix(rim_color, core_color, hot * 0.72 + soft_tube * 0.28);
	float energy = intensity * (1.0 + surge * 0.95 + proximity * 0.25);
	float alpha = clamp(soft_tube * (0.38 + 0.62 * plasma) * energy, 0.0, 1.0);

	vec3 world_pos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float vis = compute_cutout_visibility(world_pos);
	ALBEDO = col * alpha * (1.25 + surge * 0.75) * vis;
	ALPHA = alpha * vis;
}
