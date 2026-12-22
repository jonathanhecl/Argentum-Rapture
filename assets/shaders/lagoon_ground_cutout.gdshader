shader_type spatial;
render_mode cull_back;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_tex : filter_linear_mipmap, repeat_enable;

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform vec2 uv_scale = vec2(1.0);
uniform float normal_scale : hint_range(0.0, 4.0) = 1.0;
uniform float roughness_val : hint_range(0.0, 1.0) = 1.0;
uniform float specular_val : hint_range(0.0, 1.0) = 0.5;
uniform bool has_roughness_tex = true;

uniform vec2 basin_center = vec2(28.0, 3.5);
uniform vec2 basin_radii = vec2(10.6, 11.2);
uniform float cutout_wd = 1.2;

varying vec3 v_world_pos;

float get_water_distance(vec2 xz) {
	vec2 d = (xz - basin_center) / basin_radii;
	float base_dist = (length(d) - 1.0) * min(basin_radii.x, basin_radii.y);
	float undulation = 0.65 * sin(xz.y * 0.42) + 0.35 * cos(xz.y * 0.85);
	return base_dist + undulation;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (get_water_distance(v_world_pos.xz) < cutout_wd) {
		discard;
	}

	vec2 uv = UV * uv_scale;
	ALBEDO = texture(albedo_tex, uv).rgb * albedo_color.rgb;
	NORMAL_MAP = texture(normal_tex, uv).rgb;
	NORMAL_MAP_DEPTH = normal_scale;
	float rgh = has_roughness_tex ? texture(roughness_tex, uv).g : 1.0;
	ROUGHNESS = rgh * roughness_val;
	SPECULAR = specular_val;
	METALLIC = 0.0;
}
