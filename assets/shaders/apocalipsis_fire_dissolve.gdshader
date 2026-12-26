shader_type spatial;
render_mode unshaded, depth_draw_opaque, cull_disabled;

uniform float emission_boost : hint_range(0.5, 6.0) = 2.6;
uniform float flow_speed : hint_range(0.0, 10.0) = 3.8;
uniform float wobble_strength : hint_range(0.0, 0.25) = 0.055;
uniform float noise_scale : hint_range(0.5, 10.0) = 3.2;
uniform float dissolve : hint_range(0.0, 1.0) = 0.0;

varying vec4 v_col;
varying vec3 v_obj_pos;

float fast_fire_noise(vec3 p) {
	vec3 q = p * 1.85;
	float n1 = dot(sin(q), cos(q.yzx));
	q = q * 2.07 + vec3(1.7, -2.3, 1.1);
	float n2 = dot(sin(q), cos(q.yzx));
	return clamp(0.5 + (n1 * 0.65 + n2 * 0.35) * 0.32, 0.0, 1.0);
}

vec3 blackbody_fire(float h) {
	vec3 c_char = vec3(0.06, 0.006, 0.002);
	vec3 c_crim = vec3(0.66, 0.06, 0.005);
	vec3 c_orng = vec3(1.00, 0.28, 0.01);
	vec3 c_gold = vec3(1.00, 0.72, 0.06);
	vec3 c_hot  = vec3(1.00, 0.96, 0.58);

	vec3 col = mix(c_char, c_crim, smoothstep(0.00, 0.26, h));
	col = mix(col, c_orng, smoothstep(0.26, 0.54, h));
	col = mix(col, c_gold, smoothstep(0.54, 0.78, h));
	col = mix(col, c_hot,  smoothstep(0.78, 0.96, h));
	return col;
}

void vertex() {
	v_col = COLOR;
	v_obj_pos = VERTEX;
	float phase = COLOR.b * 6.283185;
	float mask = COLOR.g;
	float t = TIME * flow_speed;
	float wx = sin(VERTEX.y * 5.5 - t * 1.8 + phase) * cos(VERTEX.z * 4.5 + t * 1.1);
	float wy = sin(VERTEX.x * 5.0 - t * 2.2 + phase) * 0.65;
	float wz = cos(VERTEX.y * 5.0 - t * 1.6 + phase) * sin(VERTEX.x * 4.5 - t);
	VERTEX += vec3(wx, wy, wz) * (wobble_strength * mask);
}

void fragment() {
	vec3 sample_p = v_obj_pos * noise_scale + vec3(0.0, -TIME * flow_speed * 0.85, v_col.b * 3.7);
	float n = fast_fire_noise(sample_p);
	float inv_fres = 1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);
	float fres = inv_fres * inv_fres;

	float heat = v_col.r + (n - 0.5) * (0.14 + 0.24 * v_col.g) + fres * 0.12 * v_col.r;
	heat = clamp(heat, 0.0, 1.0);

	vec3 fire_col = blackbody_fire(heat);
	float hdr = mix(0.65, emission_boost, smoothstep(0.18, 0.95, heat));
	ALBEDO = fire_col * hdr;

	float cut = smoothstep(dissolve * 1.15 - 0.14, dissolve * 1.15 + 0.14, heat + n * 0.35);
	ALPHA = cut;
	ALPHA_SCISSOR_THRESHOLD = 0.35;
}
