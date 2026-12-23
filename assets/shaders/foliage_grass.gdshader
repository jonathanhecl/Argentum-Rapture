shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

global uniform vec2 wind_direction;
global uniform float wind_strength;
global uniform float wind_speed;
global uniform float snow_accumulation;
global uniform sampler2D foliage_interactor_tex;
global uniform int foliage_interactor_count;

uniform float wind_speed_scale : hint_range(0.1, 3.0) = 1.0;
uniform float wind_bend_scale : hint_range(0.0, 1.0) = 0.28;
uniform float wind_scale : hint_range(0.05, 1.0) = 0.22;
uniform float interaction_scale : hint_range(0.0, 2.0) = 0.65;
uniform vec4 tint_base : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 backlight_color : source_color = vec4(0.24, 0.34, 0.11, 1.0);

varying float v_height_t;
varying vec3 v_world_pos;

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
	vec3 world_offset = vec3(world_disp.x, -abs(gust) * bend * 0.18, world_disp.y);

	// Characters, horses, arrows & spells flatten and part nearby grass blades
	int count = min(foliage_interactor_count, 32);
	if (count > 0 && interaction_scale > 0.001 && v_height_t > 0.05) {
		vec3 push = vec3(0.0);
		for (int i = 0; i < count; i++) {
			vec4 p_r = texelFetch(foliage_interactor_tex, ivec2(i, 0), 0);
			float rad = p_r.w * 0.92;
			if (rad <= 0.001) {
				continue;
			}
			vec3 to_v = wp - p_r.xyz;
			// Only interact when actor/projectile is close vertically to grass height
			if (abs(to_v.y) > 1.8) {
				continue;
			}
			float d2 = dot(to_v.xz, to_v.xz);
			if (d2 >= rad * rad) {
				continue;
			}
			vec4 d_s = texelFetch(foliage_interactor_tex, ivec2(i, 1), 0);
			float dist = sqrt(max(d2, 0.0001));
			float f = 1.0 - smoothstep(0.0, rad, dist);
			vec2 rdir = to_v.xz / dist;
			push.xz += (rdir * 0.78 + d_s.xz * 0.45) * (f * f * abs(d_s.w));
			push.y -= f * f * 0.38 * abs(d_s.w);
		}
		world_offset += push * (v_height_t * v_height_t * interaction_scale);
	}

	VERTEX += inverse(mat3(MODEL_MATRIX)) * world_offset;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 alb = COLOR.rgb * tint_base.rgb;
	float rough = mix(0.72, 0.46, v_height_t);
	float spec = 0.28;
	float bl_fade = 1.0;

	if (snow_accumulation > 0.005) {
		float patch_n = fract(sin(dot(floor(v_world_pos.xz * 4.5), vec2(12.9898, 78.233))) * 43758.5453);
		float s_mask = smoothstep(0.10, 0.55, snow_accumulation * (0.65 + 0.35 * v_height_t) + (patch_n - 0.5) * 0.20) * smoothstep(0.005, 0.22, snow_accumulation);
		alb = mix(alb, vec3(0.89, 0.94, 0.99), s_mask * 0.88);
		rough = mix(rough, 0.52, s_mask);
		spec = mix(spec, 0.36, s_mask);
		bl_fade = 1.0 - s_mask * 0.75;
	}

	ALBEDO = alb;
	ROUGHNESS = rough;
	SPECULAR = spec;
	BACKLIGHT = backlight_color.rgb * mix(0.25, 1.0, v_height_t) * bl_fade;
}
