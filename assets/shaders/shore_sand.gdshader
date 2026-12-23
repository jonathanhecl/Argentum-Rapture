shader_type spatial;
render_mode blend_mix, depth_prepass_alpha, cull_back;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_tex : filter_linear_mipmap, repeat_enable;

global uniform float rain_wetness;

uniform float uv_scale : hint_range(0.05, 2.0) = 0.34;
uniform float normal_strength : hint_range(0.0, 2.0) = 0.72;
uniform vec4 dry_tint : source_color = vec4(1.0, 0.97, 0.90, 1.0);
uniform vec4 wet_tint : source_color = vec4(0.42, 0.36, 0.29, 1.0);

varying vec3 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 wuv_micro = v_world_pos.xz * uv_scale;
	vec2 wuv_macro = v_world_pos.xz * (uv_scale * 0.27) + vec2(3.7, -1.9);

	vec3 alb_micro = texture(albedo_tex, wuv_micro).rgb;
	vec3 alb_macro = texture(albedo_tex, wuv_macro).rgb;
	vec3 alb = mix(alb_micro, alb_macro, 0.34) * dry_tint.rgb;

	vec3 nrm_micro = texture(normal_tex, wuv_micro).rgb;
	vec3 nrm_macro = texture(normal_tex, wuv_macro).rgb;
	vec3 nrm = mix(nrm_micro, nrm_macro, 0.25);

	float rgh_micro = texture(roughness_tex, wuv_micro).r;
	float rgh_macro = texture(roughness_tex, wuv_macro).r;
	float rgh = mix(rgh_micro, rgh_macro, 0.30);

	// Subtle large-scale tonal variation matching shore_seabed.gdshader
	float macro = sin(v_world_pos.x * 0.23 + v_world_pos.z * 0.17) * 0.5 + 0.5;
	alb *= mix(0.92, 1.06, macro);

	// COLOR.r = grass-to-sand blend alpha, COLOR.g = shoreline wetness mask
	float sand_alpha = smoothstep(0.02, 0.94, COLOR.r);
	float swash = sin(TIME * 1.45 - v_world_pos.x * 0.65 + v_world_pos.z * 0.25) * 0.08;
	float wetness = clamp(COLOR.g + swash * smoothstep(0.15, 0.65, COLOR.g) + rain_wetness * 0.55, 0.0, 1.0);

	ALBEDO = mix(alb, alb * wet_tint.rgb, wetness);
	NORMAL_MAP = nrm;
	NORMAL_MAP_DEPTH = mix(normal_strength, normal_strength * 0.42, wetness);
	ROUGHNESS = mix(rgh, 0.14, wetness);
	SPECULAR = mix(0.28, 0.68, wetness);
	METALLIC = 0.0;
	ALPHA = sand_alpha;
}
