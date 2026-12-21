shader_type spatial;
render_mode fog_disabled;

uniform sampler2D albedo_tex : source_color;
uniform sampler2D normal_tex : hint_normal;
uniform sampler2D emission_tex : source_color;

uniform float face_brightness : hint_range(0.4, 1.5) = 0.95;
uniform vec3 rim_color : source_color = vec3(1.0, 0.52, 0.08);
uniform float rim_intensity : hint_range(0.5, 4.0) = 1.75;
uniform float ominous_intensity : hint_range(0.0, 1.0) = 0.0;
uniform float normal_strength : hint_range(0.0, 3.0) = 1.65;

void fragment() {
	vec3 albedo = texture(albedo_tex, UV).rgb;
	vec3 emission_map = texture(emission_tex, UV).rgb;

	NORMAL_MAP = texture(normal_tex, UV).rgb;
	NORMAL_MAP_DEPTH = normal_strength;

	// Compute sculpted view-space bas-relief shading so sunken sockets and teeth stay starkly carved.
	vec3 ts_n = texture(normal_tex, UV).rgb * 2.0 - 1.0;
	vec3 mapped_n = normalize(
		TANGENT * (ts_n.x * normal_strength)
		+ BINORMAL * (ts_n.y * normal_strength)
		+ NORMAL * ts_n.z
	);
	vec3 relief_light_dir = normalize(vec3(0.18, 0.36, 0.91));
	float ndl = clamp(dot(mapped_n, relief_light_dir), 0.0, 1.0);
	float relief_shade = mix(0.44, 1.04, ndl);

	vec3 face_lit = albedo * face_brightness * relief_shade
		+ emission_map * (0.16 + 0.14 * ominous_intensity);
	// Keep central face luminance below Godot's 1.15 HDR bloom threshold so teeth & eyes stay razor-sharp.
	face_lit = min(face_lit, vec3(1.04));

	// Animated pulsing molten Fresnel corona around the sphere silhouette.
	float fresnel = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.5);
	float turb_rate = 2.6 + ominous_intensity * 2.4;
	float plasma_wave = 0.76 + 0.24 * sin(UV.x * 26.0 + TIME * turb_rate) * cos(UV.y * 26.0 - TIME * turb_rate * 0.8);
	vec3 active_rim_color = mix(rim_color, vec3(1.0, 0.16, 0.02), ominous_intensity * 0.85);
	vec3 rim_glow = active_rim_color * rim_intensity * fresnel * plasma_wave * (1.0 + 0.42 * ominous_intensity);

	ALBEDO = albedo * 0.12;
	ROUGHNESS = 0.55;
	EMISSION = face_lit + rim_glow;
}
