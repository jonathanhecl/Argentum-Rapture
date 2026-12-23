shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

global uniform vec2 wind_direction;
global uniform float wind_strength;
global uniform float wind_speed;
uniform float wind_speed_scale : hint_range(0.1, 3.0) = 1.0;
uniform float wind_bend_scale : hint_range(0.0, 1.0) = 0.28;
uniform float wind_scale : hint_range(0.05, 1.0) = 0.22;
uniform vec4 tint_base : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 backlight_color : source_color = vec4(0.24, 0.34, 0.11, 1.0);

varying float v_height_t;

void vertex() {
	v_height_t = clamp(UV.y, 0.0, 1.0);
	float eff_speed = wind_speed * wind_speed_scale;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 wdir = normalize(wind_direction + vec2(0.0001, 0.0));
	float wdir_phase = dot(wp.xz, wdir) * wind_scale;
	float gust = sin(wdir_phase * 2.2 - TIME * eff_speed) * 0.65
		+ sin(wdir_phase * 4.7 - TIME * (eff_speed * 1.65) + wp.z * 0.4) * 0.35;
	float bend = v_height_t * v_height_t * wind_strength * wind_bend_scale;
	vec2 world_disp = wdir * (0.22 + gust * 0.92) * bend;
	// Subtle vertical dip so bent blades preserve length
	vec3 world_offset = vec3(world_disp.x, -abs(gust) * bend * 0.18, world_disp.y);
	// Transform into instance local space so randomly rotated MultiMesh instances sway coherently
	VERTEX += inverse(mat3(MODEL_MATRIX)) * world_offset;
}

void fragment() {
	ALBEDO = COLOR.rgb * tint_base.rgb;
	ROUGHNESS = mix(0.72, 0.46, v_height_t);
	SPECULAR = 0.28;
	BACKLIGHT = backlight_color.rgb * mix(0.25, 1.0, v_height_t);
}
