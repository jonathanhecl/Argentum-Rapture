shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform float wind_strength : hint_range(0.0, 0.6) = 0.16;
uniform float wind_speed : hint_range(0.0, 4.0) = 1.45;
uniform float wind_scale : hint_range(0.05, 1.0) = 0.22;
uniform vec3 wind_dir = vec3(0.82, 0.0, 0.57);
uniform vec4 tint_base : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 backlight_color : source_color = vec4(0.24, 0.34, 0.11, 1.0);

varying float v_height_t;

void vertex() {
	v_height_t = clamp(UV.y, 0.0, 1.0);
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float wdir_phase = dot(wp.xz, normalize(wind_dir.xz)) * wind_scale;
	float gust = sin(wdir_phase * 2.2 - TIME * wind_speed) * 0.65
		+ sin(wdir_phase * 4.7 - TIME * (wind_speed * 1.65) + wp.z * 0.4) * 0.35;
	float bend = v_height_t * v_height_t * wind_strength;
	VERTEX.x += gust * wind_dir.x * bend;
	VERTEX.z += gust * wind_dir.z * bend;
	// Subtle vertical dip so bent blades preserve length
	VERTEX.y -= abs(gust) * bend * 0.18;
}

void fragment() {
	ALBEDO = COLOR.rgb * tint_base.rgb;
	ROUGHNESS = mix(0.72, 0.46, v_height_t);
	SPECULAR = 0.28;
	BACKLIGHT = backlight_color.rgb * mix(0.25, 1.0, v_height_t);
}
