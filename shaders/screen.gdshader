shader_type canvas_item;
// Full-screen finish: warm sunlit grade, soft vignette, underwater tint and discovery flash.
uniform float vignette = 0.32;
uniform float underwater = 0.0;
uniform vec4 water_col : source_color = vec4(0.08, 0.36, 0.56, 1.0);
uniform float flash = 0.0;
uniform float warmth = 0.05;

void fragment() {
	vec2 uv = SCREEN_UV - 0.5;
	float v = smoothstep(0.34, 0.86, length(uv * vec2(1.12, 1.0)));
	float wob = sin(SCREEN_UV.y * 38.0 + TIME * 3.2) * 0.5 + 0.5;
	vec4 c = vec4(0.02, 0.015, 0.01, v * vignette);
	c = mix(c, vec4(1.0, 0.84, 0.58, warmth * (1.0 - v * 0.6)), warmth);
	c = mix(c, vec4(water_col.rgb, 0.36 + wob * 0.06), underwater);
	c = mix(c, vec4(1.0, 0.96, 0.84, 0.62), flash);
	COLOR = c;
}
