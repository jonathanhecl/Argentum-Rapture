shader_type canvas_item;

uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform vec3 outer_tint : source_color = vec3(0.08, 0.44, 1.0);
uniform vec3 core_tint : source_color = vec3(0.82, 0.96, 1.0);

float hash21(vec2 p) {
	vec2 q = fract(p * vec2(234.34, 435.345));
	q += dot(q, q + 34.23);
	return fract(q.x * q.y);
}

void fragment() {
	if (progress <= 0.001) {
		COLOR = vec4(0.0);
	} else {
		vec2 p = (UV - vec2(0.5)) * 2.0;
		float r = length(p);
		float angle = atan(p.y, p.x);

		// Smooth radial vignette + rotating stardust streaks (periodic via cos/sin)
		vec2 polar_dir = vec2(cos(angle + TIME * 1.8), sin(angle + TIME * 1.8));
		float rays = 0.5 + 0.5 * sin(polar_dir.x * 12.0 + r * 6.0 - TIME * 5.0)
			* cos(polar_dir.y * 10.0 - r * 4.0 + TIME * 3.5);
		float dust = smoothstep(0.82, 0.98, hash21(floor(polar_dir * 45.0 + vec2(r * 16.0 - TIME * 4.0))));

		float vignette = smoothstep(0.15, 1.25, r);
		float veil = mix(0.28, 0.92, vignette) * progress;
		vec3 col = mix(core_tint, outer_tint, clamp(vignette * 0.85, 0.0, 1.0));
		col += core_tint * (rays * 0.28 + dust * 0.75) * progress;

		// Soft dreamy peak (<= 0.58 alpha) so the transition never feels harsh or blinding
		float alpha = clamp(veil * 0.56 + dust * 0.14 * progress, 0.0, 0.58);
		COLOR = vec4(col, alpha);
	}
}
