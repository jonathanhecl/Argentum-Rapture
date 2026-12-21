shader_type spatial;
render_mode unshaded, depth_draw_opaque, cull_disabled;

uniform float emission_boost : hint_range(0.5, 6.0) = 2.6;
uniform float flow_speed : hint_range(0.0, 10.0) = 3.8;
uniform float wobble_strength : hint_range(0.0, 0.25) = 0.055;
uniform float noise_scale : hint_range(0.5, 10.0) = 3.2;
uniform float dissolve : hint_range(0.0, 1.0) = 0.0;

varying vec4 v_col;
varying vec3 v_obj_pos;

float hash31(vec3 p) {
	p = fract(p * vec3(443.8975, 397.2973, 491.1871));
	p += dot(p, p.yxz + 19.19);
	return fract((p.x + p.y) * p.z);
}

float value_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);

	float n000 = hash31(i + vec3(0.0, 0.0, 0.0));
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
	float nxy0 = mix(nx00, nx10, f.y);
	float nxy1 = mix(nx01, nx11, f.y);
	return mix(nxy0, nxy1, f.z);
}

float fbm(vec3 p) {
	float sum = 0.0;
	float amp = 0.55;
	for (int i = 0; i < 3; i++) {
		sum += amp * value_noise(p);
		p = p * 2.07 + vec3(13.1, -7.7, 5.3);
		amp *= 0.5;
	}
	return sum;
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
	float n = fbm(sample_p);
	float fres = pow(1.0 - clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0), 2.0);

	float heat = v_col.r + (n - 0.5) * (0.14 + 0.24 * v_col.g) + fres * 0.12 * v_col.r;
	heat = clamp(heat, 0.0, 1.0);

	vec3 fire_col = blackbody_fire(heat);
	float hdr = mix(0.65, emission_boost, smoothstep(0.18, 0.95, heat));
	ALBEDO = fire_col * hdr;

	if (dissolve > 0.001) {
		float cut = smoothstep(dissolve * 1.15 - 0.14, dissolve * 1.15 + 0.14, heat + n * 0.35);
		ALPHA = cut;
	} else {
		ALPHA = 1.0;
	}
	ALPHA_SCISSOR_THRESHOLD = 0.35;
}
