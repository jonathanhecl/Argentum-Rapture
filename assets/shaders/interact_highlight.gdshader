shader_type spatial;
render_mode unshaded, blend_add, cull_back, depth_draw_never;

uniform vec3 glow_color : source_color = vec3(1.0, 0.84, 0.26);
uniform float rim_power = 2.0;
uniform float intensity = 0.65;

void fragment() {
	float fresnel = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), rim_power);
	float pulse = 0.78 + 0.22 * sin(TIME * 4.0);
	ALBEDO = glow_color * intensity * pulse * (0.25 + 0.75 * fresnel);
	ALPHA = clamp((0.18 + 0.82 * fresnel) * intensity * pulse, 0.0, 1.0);
}
