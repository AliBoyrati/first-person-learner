shader_type spatial;
// Shows a timber beam or plank bending under load.
//
// It copies the look of the piece's normal wood material (textures are
// handed in from script) and moves the vertices DOWN by
//     EXAGGERATION * (deflection * sin(PI * t) + drop)
// where t runs from 0 (one end) to 1 (other end) along the piece's local X.
// Real bending is tiny (a few millimetres), so we exaggerate it to make it
// visible. The HUD says how much.
//
// Per-piece numbers are "instance uniforms": one shared material, but every
// piece can have its own deflection / utilization / length.

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_texture : hint_roughness_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_texture : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform float roughness = 1.0;
uniform float normal_scale = 1.0;
// Copied from the glb's StandardMaterial3D (uv1_scale / uv1_offset).
uniform vec3 uv1_scale = vec3(1.0);
uniform vec3 uv1_offset = vec3(0.0);

// How many times bigger the bending is drawn than it really is.
uniform float EXAGGERATION = 20.0;
// 1.0 = colour the wood by stress (green -> yellow -> red).
uniform float stress_view = 0.0;

// Mid-span deflection in metres (from the solver).
instance uniform float deflection = 0.0;
// Extra drop in metres (planks follow the beams they lie on).
instance uniform float drop = 0.0;
// Length of the piece along its local X, metres.
instance uniform float member_length = 1.0;
// 0 = unstressed, 1 = at the strength limit.
instance uniform float utilization = 0.0;

void vertex() {
	float t = clamp((VERTEX.x + member_length * 0.5) / member_length, 0.0, 1.0);
	float down = EXAGGERATION * (deflection * sin(PI * t) + drop);
	// World "down" expressed in the piece's own axes (the piece may be rotated).
	vec3 down_local = normalize(transpose(mat3(MODEL_MATRIX)) * vec3(0.0, -1.0, 0.0));
	VERTEX += down_local * down;
	UV = UV * uv1_scale.xy + uv1_offset.xy;
}

vec3 stress_colour(float u) {
	u = clamp(u, 0.0, 1.0);
	vec3 green = vec3(0.2, 0.75, 0.2);
	vec3 yellow = vec3(0.95, 0.85, 0.15);
	vec3 red = vec3(0.9, 0.12, 0.1);
	if (u < 0.5) {
		return mix(green, yellow, u * 2.0);
	}
	return mix(yellow, red, (u - 0.5) * 2.0);
}

void fragment() {
	vec3 wood = texture(albedo_texture, UV).rgb * albedo_color.rgb;
	ALBEDO = mix(wood, stress_colour(utilization), stress_view * 0.7);
	ROUGHNESS = roughness * texture(roughness_texture, UV).r;
	NORMAL_MAP = texture(normal_texture, UV).rgb;
	NORMAL_MAP_DEPTH = normal_scale;
}
