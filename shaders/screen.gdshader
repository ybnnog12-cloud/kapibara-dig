shader_type canvas_item;
// Full-screen finish: vignette, underwater tint and a soft warm grade.
uniform float vignette = 0.35;
uniform float underwater = 0.0;
uniform vec4 water_col : source_color = vec4(0.1, 0.35, 0.55, 1.0);
uniform float flash = 0.0;

void fragment() {
	vec2 uv = SCREEN_UV - 0.5;
	float v = smoothstep(0.35, 0.85, length(uv * vec2(1.1, 1.0)));
	float wob = sin(SCREEN_UV.y * 40.0 + TIME * 3.0) * 0.5 + 0.5;
	vec4 c = vec4(0.0, 0.0, 0.0, v * vignette);
	c = mix(c, vec4(water_col.rgb, 0.35 + wob * 0.05), underwater);
	c = mix(c, vec4(1.0, 0.95, 0.8, 0.6), flash);
	COLOR = c;
}
