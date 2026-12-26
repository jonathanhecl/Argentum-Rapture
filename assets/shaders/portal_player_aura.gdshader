shader_type spatial;
render_mode unshaded, fog_disabled, blend_add, depth_draw_never;

uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform float dissolve_wave : hint_range(0.0, 1.0) = 0.0;
uniform vec3 aura_color : source_color = vec3(0.24, 0.76, 1.0);
uniform vec3 spark_color : source_color = vec3(0.95, 0.99, 1.0);

varying vec3 v_obj_pos;

float hash31(vec3 p) {
	vec3 q = fract(p * vec3(443.8975, 397.2973, 491.1871));
	q += dot(q, q.yxz + 19.19);
	return fract((q.x + q.y) * q.z);
}

void vertex() {
	v_obj_pos = VERTEX;
}

void fragment() {
	float fresnel = pow(1.0 - clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0), 2.1);
	float bands = 0.5 + 0.5 * sin(v_obj_pos.y * 14.0 - TIME * 9.5 + dissolve_wave * 6.283);
	float shimmer = hash31(floor(v_obj_pos * 26.0 + vec3(0.0, -TIME * 8.0, 0.0)));
	float sparkles = smoothstep(0.84, 0.98, shimmer);

	vec3 col = mix(aura_color, spark_color, clamp(fresnel * 0.65 + sparkles * 0.85, 0.0, 1.0));
	float glow = (fresnel * 0.88 + bands * 0.28 + sparkles * 0.72) * intensity;

	ALBEDO = col * glow * 2.2;
	ALPHA = clamp(glow, 0.0, 1.0);
}
