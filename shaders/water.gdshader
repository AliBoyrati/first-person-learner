shader_type spatial;
// Cheap river water: two scrolling normal maps, fresnel, depth fade.
// Flow goes along +Z (the river direction). No collision: it's only visual.
render_mode cull_back, depth_draw_opaque, specular_schlick_ggx;

uniform vec4 shallow_color : source_color = vec4(0.18, 0.55, 0.55, 0.55);
uniform vec4 deep_color : source_color = vec4(0.04, 0.22, 0.32, 0.90);
uniform sampler2D normal_a : hint_normal;
uniform sampler2D normal_b : hint_normal;
uniform vec2 flow_a = vec2(0.0, 0.06);   // UV units per second (V = along Z)
uniform vec2 flow_b = vec2(0.02, 0.10);
uniform vec2 tiling_a = vec2(2.0, 18.0); // plane is long and thin, tile more along V
uniform vec2 tiling_b = vec2(3.0, 27.0);
uniform float normal_strength : hint_range(0.0, 2.0) = 0.6;
uniform float depth_distance : hint_range(0.1, 5.0) = 1.2; // metres to reach "deep"
uniform float fresnel_power : hint_range(0.5, 8.0) = 4.0;
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;

void fragment() {
	// Two normal maps moving at different speeds = cheap flowing ripples.
	vec3 n1 = texture(normal_a, UV * tiling_a + flow_a * TIME).rgb;
	vec3 n2 = texture(normal_b, UV * tiling_b + flow_b * TIME).rgb;
	NORMAL_MAP = normalize(n1 + n2 - vec3(1.0)) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = normal_strength;

	// Depth fade: how much water is between the surface and what's behind it.
	float scene_depth = textureLod(depth_texture, SCREEN_UV, 0.0).r;
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, scene_depth);
	vec4 view = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	view.xyz /= view.w;
	float water_thickness = max(-view.z - (-VERTEX.z), 0.0);
	float depth_mix = clamp(water_thickness / depth_distance, 0.0, 1.0);

	vec4 col = mix(shallow_color, deep_color, depth_mix);
	// Fresnel: more opaque and brighter at grazing angles.
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), fresnel_power);

	ALBEDO = col.rgb + vec3(fres * 0.25);
	ALPHA = clamp(col.a + fres * 0.3, 0.0, 1.0);
	ROUGHNESS = 0.08;
	METALLIC = 0.0;
	SPECULAR = 0.6;
}
