shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never, cull_disabled;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform float ring_progress : hint_range(0.0, 1.0) = 0.0;
uniform float refract_strength : hint_range(0.0, 0.08) = 0.026;
uniform float rim_intensity : hint_range(0.0, 2.5) = 0.95;
uniform vec3 rim_color : source_color = vec3(0.86, 0.95, 1.0);

void fragment() {
	vec2 d = (UV - vec2(0.5)) * 2.0;
	float r = length(d);
	vec2 rdir = d / max(r, 0.0001);

	float target_r = mix(0.18, 0.82, ring_progress);
	float band_w = mix(0.12, 0.075, ring_progress);
	float ring = exp(-pow((r - target_r) / band_w, 2.0));

	float ang = atan(d.y, d.x);
	float tear = 0.72 + 0.28 * sin(ang * 7.0 + TIME * 14.0) * cos(ang * 4.0 - TIME * 9.0);
	float border_fade = smoothstep(0.98, 0.78, r);
	float life_fade = (1.0 - smoothstep(0.55, 1.0, ring_progress)) * smoothstep(0.0, 0.08, ring_progress + 0.08);
	float mask = clamp(ring * tear * border_fade * life_fade, 0.0, 1.0);

	vec2 warp_uv = clamp(SCREEN_UV + rdir * refract_strength * mask * (1.0 - ring_progress * 0.5), vec2(0.001), vec2(0.999));
	vec3 refracted_bg = texture(screen_texture, warp_uv).rgb;

	ALBEDO = refracted_bg + rim_color * (mask * rim_intensity * (1.0 - ring_progress * 0.45));
	ALPHA = clamp(mask * 0.92, 0.0, 0.92);
}
