shader_type spatial;
render_mode cull_disabled, specular_disabled;
// Interactive wind-swayed grass tufts that part softly as Kapi walks through them.
uniform vec3 base_col : source_color = vec3(0.17, 0.34, 0.12);
uniform vec3 tip_col : source_color = vec3(0.58, 0.82, 0.32);
uniform vec3 player_pos = vec3(0.0, -999.0, 0.0);
uniform float strength = 0.07;
varying float h;
varying vec3 tint;

void vertex() {
	h = clamp(VERTEX.y / 0.24, 0.0, 1.0);
	tint = COLOR.rgb;
	vec3 w = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float gust = sin(TIME * 0.8 + w.x * 0.1 + w.z * 0.07) * 0.5 + 0.5;
	VERTEX.x += sin(TIME * 2.2 + w.x * 0.55 + w.z * 0.35) * strength * h * h * (0.55 + gust);
	VERTEX.z += cos(TIME * 1.7 + w.x * 0.25 + w.z * 0.5) * strength * 0.65 * h * h;
	vec2 diff = w.xz - player_pos.xz;
	float dist = length(diff);
	float push = (1.0 - smoothstep(0.15, 0.95, dist)) * step(-0.5, player_pos.y) * step(player_pos.y, 1.6);
	vec2 dir = dist > 0.001 ? diff / dist : vec2(1.0, 0.0);
	VERTEX.xz += dir * push * 0.22 * h;
	VERTEX.y -= push * 0.08 * h;
}

void fragment() {
	ALBEDO = mix(base_col, tip_col, pow(h, 0.85)) * tint;
	ROUGHNESS = 0.88;
	BACKLIGHT = vec3(0.32, 0.44, 0.14) * h;
}
