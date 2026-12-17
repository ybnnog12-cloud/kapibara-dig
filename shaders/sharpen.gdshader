shader_type canvas_item;
// Final 3D pass: contrast-adaptive sharpening (recovers detail lost to the lower 3D render
// resolution) plus a gentle colour grade. Drawn under the HUD.
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float amount = 0.5;
uniform float radius = 1.25;
uniform float saturation = 1.08;
uniform float contrast = 1.04;

void fragment() {
	vec2 px = SCREEN_PIXEL_SIZE * radius;
	vec3 c = textureLod(screen_tex, SCREEN_UV, 0.0).rgb;
	vec3 a = textureLod(screen_tex, SCREEN_UV + vec2(0.0, -px.y), 0.0).rgb;
	vec3 b = textureLod(screen_tex, SCREEN_UV + vec2(-px.x, 0.0), 0.0).rgb;
	vec3 d = textureLod(screen_tex, SCREEN_UV + vec2(px.x, 0.0), 0.0).rgb;
	vec3 e = textureLod(screen_tex, SCREEN_UV + vec2(0.0, px.y), 0.0).rgb;
	// adaptive: sharpen less where local contrast is already high (no halos)
	vec3 mn = min(c, min(min(a, b), min(d, e)));
	vec3 mx = max(c, max(max(a, b), max(d, e)));
	vec3 w = sqrt(clamp(min(mn, 1.0 - mx) / max(mx, vec3(0.001)), 0.0, 1.0)) * amount;
	vec3 col = (c + (c * 4.0 - (a + b + d + e)) * w * 0.25);
	float l = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(vec3(l), col, saturation);
	col = (col - 0.5) * contrast + 0.5;
	COLOR = vec4(clamp(col, 0.0, 1.0), 1.0);
}
