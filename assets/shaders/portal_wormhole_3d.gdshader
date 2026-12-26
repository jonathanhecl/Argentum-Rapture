shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never, cull_disabled;

uniform float surge : hint_range(0.0, 1.5) = 0.0;
uniform float proximity : hint_range(0.0, 1.0) = 0.0;
uniform float time_offset = 0.0;
uniform float flow_speed : hint_range(0.2, 5.0) = 1.65;

uniform vec3 outer_color : source_color = vec3(0.04, 0.36, 1.0);
uniform vec3 mid_color : source_color = vec3(0.20, 0.74, 1.0);
uniform vec3 core_color : source_color = vec3(0.95, 0.99, 1.0);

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

varying float v_axial;
varying float v_angle;

float hash21(vec2 p) {
	vec2 q = fract(p * vec2(234.34, 435.345));
	q += dot(q, q + 34.23);
	return fract(q.x * q.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	vec2 q = p;
	float sum = 0.0;
	float amp = 0.52;
	mat2 rot = mat2(vec2(0.8, -0.6), vec2(0.6, 0.8));
	for (int i = 0; i < 4; i++) {
		sum += amp * value_noise(q);
		q = rot * q * 2.03 + vec2(13.7, -8.9);
		amp *= 0.5;
	}
	return sum;
}

void vertex() {
	float t = TIME * flow_speed + time_offset;
	float a = UV.x * 6.2831853;
	float u_ax = UV.y;
	v_axial = u_ax;
	v_angle = a;

	// Living gravitational stretch on the pulled side (UV.y > 0.42 -> +Z toward twin portal)
	float pull_u = clamp((u_ax - 0.42) / 0.58, 0.0, 1.0);
	float pull_pulse = 1.0 + 0.14 * sin(t * 2.1) + 0.25 * proximity + 0.55 * surge;
	VERTEX.z += pow(pull_u, 1.35) * (0.20 * pull_pulse);

	// Rhythmic elastic tip sway & gravitational pinch
	float sway_amp = pow(pull_u, 1.6) * (0.038 + 0.03 * surge);
	VERTEX.x += sin(t * 2.6 + u_ax * 4.0) * sway_amp;
	VERTEX.y += cos(t * 2.2 + u_ax * 3.5) * sway_amp * 0.7;
	VERTEX.xy *= mix(1.0, 0.88 - 0.10 * proximity - 0.14 * surge, smoothstep(0.42, 1.0, u_ax));

	// Helical plasma ripples flowing from suction mouth (0.0) into pulled cone (1.0)
	float wave = sin(a * 3.0 + u_ax * 9.0 - t * 3.6) * cos(a * 2.0 - u_ax * 6.0 + t * 2.3);
	float arch_mask = sin(u_ax * 3.14159265);
	VERTEX += NORMAL * (wave * (0.036 + 0.028 * surge) * arch_mask);
}

void fragment() {
	float t = TIME * flow_speed + time_offset;
	float boost = 1.0 + surge * 0.85 + proximity * 0.25;

	// Helical twist spiraling IN from suction mouth -> waist -> whipped OUT toward twin portal
	float a_twist = v_angle + v_axial * 4.6 - t * (1.45 + surge * 0.55);
	vec2 ring_dir = vec2(cos(a_twist), sin(a_twist));
	vec2 ring_dir_fast = vec2(cos(a_twist * 2.0 - t * 0.8), sin(a_twist * 2.0 - t * 0.8));

	float flow_v = v_axial * 3.8 - t * 1.55;
	float n_main = fbm(ring_dir * 2.3 + vec2(0.0, flow_v));
	float n_fine = fbm(ring_dir_fast * 3.6 + vec2(n_main * 1.4, flow_v * 1.35));

	// Sharp helical energy filaments racing from -Z into throat and out along +Z nose
	float filament_wave = 0.5 + 0.5 * sin(a_twist * 5.0 + n_main * 3.8);
	float filaments = pow(filament_wave, 3.2) * (0.55 + 0.75 * n_fine);

	// Blazing incandescent white oval throat at UV.y = 0.42
	float throat_dist = abs(v_axial - 0.42);
	float throat_core = exp(-pow(throat_dist / (0.105 + 0.02 * surge), 2.0));
	float throat_halo = exp(-pow(throat_dist / 0.22, 2.0));
	float throat_glow = clamp(throat_core * (0.90 + 0.38 * n_fine), 0.0, 1.35);

	// Suction intake streaks (UV.y < 0.42) & pulled gravitational nose (UV.y > 0.42)
	float suction_band = smoothstep(0.44, 0.08, v_axial);
	float pulled_band = smoothstep(0.40, 0.90, v_axial);

	// Soft feathering at open suction rim and pulled tip + smooth silhouette edges
	float end_fade = smoothstep(0.03, 0.28, v_axial) * smoothstep(0.98, 0.74, v_axial);
	float ndotv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float side_feather = mix(pow(ndotv, 1.45), 1.0, throat_core * 0.72);

	// Compose blue-to-icy-white palette
	vec3 col = outer_color * (0.82 + 0.58 * n_main);
	col = mix(col, mid_color, clamp(throat_halo * 0.78 + filaments * 0.65 + pulled_band * 0.28, 0.0, 1.0));
	col = mix(col, core_color, clamp(throat_glow * 0.95 + filaments * pulled_band * 0.48, 0.0, 1.0));

	float hdr = mix(1.05, 2.75 + surge * 1.35, clamp(throat_glow + filaments * 0.42, 0.0, 1.0));
	ALBEDO = col * hdr * boost;

	float density = (0.34 + 0.54 * n_main) * (suction_band * 0.78 + pulled_band * 0.92 + throat_halo * 0.85);
	float alpha = clamp((density + filaments * 0.48 + throat_core * 0.82) * end_fade * side_feather, 0.0, 0.94);
	vec3 world_pos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float vis = compute_cutout_visibility(world_pos);
	ALPHA = alpha * vis;
}
