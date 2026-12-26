shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never, cull_disabled;

uniform float surge : hint_range(0.0, 1.5) = 0.0;
uniform float proximity : hint_range(0.0, 1.0) = 0.0;
uniform float swirl_speed : hint_range(0.1, 5.0) = 1.35;
uniform float time_offset = 0.0;
uniform float opacity_scale : hint_range(0.0, 2.0) = 1.0;
uniform float hdr_scale : hint_range(0.1, 4.0) = 1.0;

uniform vec3 outer_color : source_color = vec3(0.04, 0.36, 1.0);
uniform vec3 mid_color : source_color = vec3(0.20, 0.72, 1.0);
uniform vec3 core_color : source_color = vec3(0.95, 0.99, 1.0);

float hash21(vec2 p) {
	vec2 q = fract(p * vec2(234.34, 435.345));
	q += dot(q, q + 34.23);
	return fract(q.x * q.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	vec2 q = p;
	float sum = 0.0;
	float amp = 0.52;
	mat2 rot = mat2(vec2(0.8, -0.6), vec2(0.6, 0.8));
	for (int i = 0; i < 4; i++) {
		sum += amp * value_noise(q);
		q = rot * q * 2.04 + vec2(17.3, -9.1);
		amp *= 0.5;
	}
	return sum;
}

vec2 rotate2d(vec2 v, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec2(v.x * c - v.y * s, v.x * s + v.y * c);
}

void fragment() {
	// Normalized coordinates in [-1, 1] on the upright oval quad
	vec2 p = (UV - vec2(0.5)) * 2.0;
	// Slightly pinch top/bottom for a graceful arcane rift silhouette
	vec2 oval_p = vec2(p.x * 1.12, p.y * 0.98);
	float r = length(oval_p);
	vec2 dir = oval_p / max(r, 0.0001);

	float t = TIME * swirl_speed + time_offset;
	float boost_speed = t * (1.0 + surge * 0.65 + proximity * 0.20);

	// Periodic polar direction vectors so noise never exhibits a branch-cut seam at +/-PI
	vec2 dir_cw = rotate2d(dir, -boost_speed * 0.55);
	vec2 dir_ccw = rotate2d(dir, boost_speed * 0.42);

	float edge_fbm_a = fbm(dir_cw * 3.1 + vec2(boost_speed * 0.35, -boost_speed * 0.25));
	float edge_fbm_b = fbm(dir_ccw * 5.8 + vec2(-boost_speed * 0.45, boost_speed * 0.30));
	float flame_wave = (edge_fbm_a - 0.5) * 0.17 + (edge_fbm_b - 0.5) * 0.09;

	float expand = 1.0 + surge * 0.075 + proximity * 0.025 + 0.014 * sin(t * 2.1);
	float r_wavy = (r / expand) + flame_wave;

	// Outer boundary strictly reaches 0 before quad edges (r ~ 0.96)
	float quad_fade = smoothstep(0.97, 0.80, r);
	float outer_mask = smoothstep(0.84, 0.57, r_wavy) * quad_fade;

	// Wispy electric-blue tendrils peeling radially/tangentially outward from the rim
	vec2 tendril_p1 = rotate2d(oval_p, -boost_speed * 0.38);
	vec2 tendril_p2 = rotate2d(oval_p, boost_speed * 0.24 + 1.1);
	float ang_harm_a = pow(max(0.0, sin(atan(tendril_p1.y, tendril_p1.x) * 3.0 + r * 6.5 - boost_speed * 1.4)), 14.0);
	float ang_harm_b = pow(max(0.0, cos(atan(tendril_p2.y, tendril_p2.x) * 4.0 - r * 5.5 + boost_speed * 1.1)), 16.0);
	float tendril_noise = smoothstep(0.42, 0.72, fbm(oval_p * 4.5 - dir * boost_speed * 0.8));
	float tendril_band = smoothstep(0.56, 0.68, r_wavy) * smoothstep(0.95, 0.72, r) * quad_fade;
	float tendrils = clamp((ang_harm_a + ang_harm_b * 0.85) * tendril_noise * tendril_band * (1.2 + surge * 1.1), 0.0, 1.0);

	// Logarithmic spiral domain-warped FBM inside the vortex
	float swirl_angle = -log(max(r, 0.06)) * 2.35 - boost_speed * 1.15;
	vec2 swirl_uv = rotate2d(oval_p, swirl_angle);
	float warp = fbm(swirl_uv * 2.8 + vec2(boost_speed * 0.22, -boost_speed * 0.18));
	float vortex_clouds = fbm(swirl_uv * 4.2 + vec2(warp * 1.6, -warp * 1.3));
	float fine_wisps = fbm(rotate2d(oval_p, boost_speed * 0.7) * 7.2 + vec2(vortex_clouds * 1.4));

	// Incandescent white inner oval ring around r_wavy ~ 0.54
	float ring_dist = abs(r_wavy - 0.53);
	float ring_core = exp(-pow(ring_dist / (0.062 + 0.015 * surge), 2.0));
	float ring_halo = exp(-pow(ring_dist / 0.135, 2.0));
	float ring_shimmer = 0.78 + 0.36 * vortex_clouds + 0.22 * fine_wisps;
	float white_ring = clamp(ring_core * ring_shimmer, 0.0, 1.25);

	// Translucent vortex interior (r_wavy < 0.50) with bright pulsing central spark
	float interior_mask = smoothstep(0.55, 0.36, r_wavy);
	float center_spark = exp(-pow(r / (0.14 + 0.03 * surge + 0.012 * sin(t * 3.4)), 2.0));
	float center_bloom = exp(-pow(r / 0.28, 2.0));

	// Compose arcane palette: deep cobalt outer flame -> sky cyan -> blazing icy-white ring & core
	vec3 col = outer_color * (0.85 + 0.55 * edge_fbm_a);
	col = mix(col, mid_color, smoothstep(0.76, 0.48, r_wavy) * (0.65 + 0.35 * vortex_clouds));
	col = mix(col, core_color, clamp(white_ring * 0.95 + ring_halo * 0.35, 0.0, 1.0));

	// Interior translucent swirling mist + bright white center singularity
	vec3 interior_col = mix(outer_color * 0.70, mid_color * 1.15, smoothstep(0.32, 0.76, vortex_clouds));
	interior_col = mix(interior_col, core_color, smoothstep(0.58, 0.88, fine_wisps) * 0.65);
	interior_col = mix(interior_col, core_color, clamp(center_bloom * 0.55 + center_spark * 0.95, 0.0, 1.0));
	col = mix(col, interior_col, interior_mask * 0.85);

	// Add electric tendrils and HDR boost for natural WorldEnvironment glow
	col += mix(outer_color, mid_color, 0.55) * tendrils * 1.55;
	float energy = 1.0 + surge * 0.95 + proximity * 0.25;
	float hdr = mix(1.05, 2.65 + surge * 1.35, clamp(white_ring + center_spark * 0.9, 0.0, 1.0));
	ALBEDO = col * hdr * energy * hdr_scale;

	// Translucent center windows so the world peeks softly through the vortex
	float interior_alpha = mix(0.42, 0.80, vortex_clouds) * interior_mask;
	float ring_alpha = clamp(outer_mask * 0.92 + ring_halo * 0.45, 0.0, 1.0);
	float alpha = max(interior_alpha, ring_alpha * (1.0 - interior_mask * 0.48));
	alpha = max(alpha, clamp(center_spark * 0.95 + tendrils * 0.85, 0.0, 1.0));
	ALPHA = clamp(alpha * opacity_scale, 0.0, 1.0);
}
