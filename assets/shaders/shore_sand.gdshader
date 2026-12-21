shader_type spatial;
render_mode blend_mix, depth_prepass_alpha, cull_back;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_tex : filter_linear_mipmap, repeat_enable;

uniform float uv_scale : hint_range(0.05, 2.0) = 0.38;
uniform float normal_strength : hint_range(0.0, 2.0) = 0.85;
uniform vec4 dry_tint : source_color = vec4(1.0, 0.97, 0.90, 1.0);
uniform vec4 wet_tint : source_color = vec4(0.46, 0.40, 0.32, 1.0);

varying vec3 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 wuv = v_world_pos.xz * uv_scale;
	vec3 alb = texture(albedo_tex, wuv).rgb * dry_tint.rgb;
	vec3 nrm = texture(normal_tex, wuv).rgb;
	float rgh = texture(roughness_tex, wuv).r;

	// Subtle large-scale tonal variation to eliminate visible tiling
	float macro = sin(v_world_pos.x * 0.27 + v_world_pos.z * 0.19) * 0.5 + 0.5;
	alb *= mix(0.92, 1.06, macro);

	// COLOR.r = grass-to-sand blend alpha, COLOR.g = shoreline wetness mask
	float sand_alpha = smoothstep(0.02, 0.94, COLOR.r);
	float swash = sin(TIME * 1.45 - v_world_pos.x * 0.65 + v_world_pos.z * 0.25) * 0.08;
	float wetness = clamp(COLOR.g + swash * smoothstep(0.15, 0.65, COLOR.g), 0.0, 1.0);

	ALBEDO = mix(alb, alb * wet_tint.rgb, wetness);
	NORMAL_MAP = nrm;
	NORMAL_MAP_DEPTH = mix(normal_strength, normal_strength * 0.45, wetness);
	ROUGHNESS = mix(rgh, 0.16, wetness);
	SPECULAR = mix(0.28, 0.68, wetness);
	ALPHA = sand_alpha;
}
