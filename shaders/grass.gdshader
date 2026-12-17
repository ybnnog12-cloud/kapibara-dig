shader_type spatial;
render_mode cull_disabled, specular_disabled;
// Grass tufts swaying in the wind (MultiMesh; COLOR carries per-tuft tint).
uniform vec3 base_col : source_color = vec3(0.20, 0.36, 0.14);
uniform vec3 tip_col : source_color = vec3(0.55, 0.78, 0.33);
uniform float strength = 0.06;
varying float h;
varying vec3 tint;

void vertex() {
	h = clamp(VERTEX.y / 0.24, 0.0, 1.0);
	tint = COLOR.rgb;
	vec3 w = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float gust = sin(TIME * 0.7 + w.x * 0.08) * 0.5 + 0.5;
	VERTEX.x += sin(TIME * 2.1 + w.x * 0.55 + w.z * 0.35) * strength * h * h * (0.6 + gust);
	VERTEX.z += cos(TIME * 1.6 + w.x * 0.25 + w.z * 0.5) * strength * 0.6 * h * h;
}

void fragment() {
	ALBEDO = mix(base_col, tip_col, h) * tint;
	ROUGHNESS = 0.9;
	BACKLIGHT = vec3(0.25, 0.35, 0.1) * h;
}
