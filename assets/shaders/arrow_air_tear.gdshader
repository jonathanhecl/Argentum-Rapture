shader_type spatial;
render_mode unshaded, fog_disabled, blend_add, depth_draw_never, cull_disabled;

uniform vec3 core_color : source_color = vec3(0.95, 0.99, 1.0);
uniform vec3 wake_color : source_color = vec3(0.62, 0.86, 1.0);
uniform float flow_speed : hint_range(2.0, 40.0) = 19.0;
uniform float cone_length : hint_range(0.5, 4.0) = 1.95;
uniform float intensity : hint_range(0.1, 3.0) = 1.35;
uniform float charge_power : hint_range(0.3, 1.5) = 1.0;

varying float v_axial;
varying float v_angle;

float hash21(vec2 p) {
	vec2 q = fract(p * vec2(127.1, 311.7));
	q += dot(q, q + 34.45);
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
	float v = 0.0;
	float amp = 0.55;
	for (int i = 0; i < 3; i++) {
		v += amp * value_noise(q);
		q *= 2.1;
		amp *= 0.48;
	}
	return v;
}

void vertex() {
	v_axial = clamp(0.5 - VERTEX.y / max(cone_length, 0.01), 0.0, 1.0);
	v_angle = atan(VERTEX.z, VERTEX.x);
	float flutter = sin(v_axial * 12.0 - TIME * flow_speed * 0.9 + v_angle * 2.0) * 0.08 * v_axial;
	VERTEX.xz *= 1.0 + flutter;
}

void fragment() {
	float nose_fade = smoothstep(0.0, 0.08, v_axial);
	float tail_fade = smoothstep(1.0, 0.20, v_axial);
	float envelope = nose_fade * tail_fade;

	vec2 cyl_coord = vec2(cos(v_angle) * 2.4 + sin(v_angle) * 1.1, v_axial * 5.5 - TIME * flow_speed * 0.65);
	float streaks_a = fbm(cyl_coord);
	float streaks_b = fbm(vec2(sin(v_angle) * 3.8 - cos(v_angle) * 1.7, v_axial * 9.5 - TIME * flow_speed * 1.05));
	float streaks = smoothstep(0.24, 0.84, streaks_a * 0.58 + streaks_b * 0.42);

	float helix_a = pow(0.5 + 0.5 * sin(v_angle * 3.0 + v_axial * 15.0 - TIME * flow_speed), 3.2);
	float helix_b = pow(0.5 + 0.5 * sin(v_angle * 4.0 - v_axial * 19.0 - TIME * flow_speed * 1.25), 3.6);
	float mach_ring = exp(-pow((v_axial - 0.10) / 0.065, 2.0)) * 0.85;

	float fresnel = pow(1.0 - abs(dot(normalize(NORMAL), normalize(VIEW))), 1.25);
	float visibility_weight = mix(0.42, 1.15, fresnel);

	float energy = (0.20 + 0.72 * streaks + 0.75 * helix_a + 0.65 * helix_b + mach_ring) * envelope * visibility_weight;
	vec3 col = mix(wake_color, core_color, clamp(helix_a * 0.45 + mach_ring * 0.75 + streaks * 0.35, 0.0, 1.0));

	float alpha = clamp(energy * intensity * charge_power, 0.0, 1.0);
	ALBEDO = col * alpha;
	ALPHA = alpha;
}
