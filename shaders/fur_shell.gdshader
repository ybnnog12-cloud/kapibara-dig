shader_type spatial;
// Shell fur: the mesh is drawn several times, each shell pushed out along the normal
// (shell index in UV2.x, 0..1). Each texel of a fine grid is a strand that survives up to
// a random height and thins towards its tip. Base shells are darker (self-shadowing).
render_mode cull_back, depth_draw_opaque;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float fur_length = 0.012;
uniform float density = 140.0;
uniform vec3 comb = vec3(0.0, 0.0, 0.0);   // strands lean this way (object space)
uniform float roughness_v = 0.9;

varying float shell;

void vertex() {
	shell = UV2.x;
	VERTEX += (NORMAL + comb * shell) * fur_length * shell;
}

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 g = UV * vec2(density, density * 0.6);
	vec2 id = floor(g);
	float h = hash(id);
	vec2 local = fract(g) - 0.5 + (vec2(hash(id + 7.1), hash(id + 3.7)) - 0.5) * 0.5;
	float rad = 0.55 * (1.0 - shell / max(h, 0.05));
	if (shell > h || length(local) > rad) {
		discard;
	}
	vec3 base = texture(albedo_tex, UV).rgb * tint.rgb;
	ALBEDO = base * mix(0.55, 1.18, shell);
	ROUGHNESS = roughness_v;
	SPECULAR = 0.25;
	// soft rim so the silhouette glows a little like real fur against the light
	RIM = 0.35;
	RIM_TINT = 0.6;
}
