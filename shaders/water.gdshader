shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque, specular_schlick_ggx;
// Animated water for pools, the river and flooded tunnels.
uniform vec4 shallow : source_color = vec4(0.36, 0.72, 0.86, 0.5);
uniform vec4 deep : source_color = vec4(0.10, 0.30, 0.52, 0.82);
uniform float wave = 0.03;
varying vec3 wpos;
varying float top;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	top = step(0.5, NORMAL.y);
	VERTEX.y += top * (sin(wpos.x * 2.1 + TIME * 1.7) + cos(wpos.z * 1.7 + TIME * 1.3)) * wave;
}

void fragment() {
	float w1 = sin(wpos.x * 3.1 + TIME * 2.0 + sin(wpos.z * 1.3)) * 0.5 + 0.5;
	float w2 = sin(wpos.z * 2.7 - TIME * 1.6 + wpos.x * 0.7) * 0.5 + 0.5;
	vec3 wn = normalize(vec3((w1 - 0.5) * 0.35, 1.0, (w2 - 0.5) * 0.35));
	vec3 vn = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	NORMAL = normalize(mix(NORMAL, vn, top));
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = mix(deep.rgb, shallow.rgb, clamp(fres * 0.7 + w1 * w2 * 0.25, 0.0, 1.0));
	ALPHA = mix(deep.a, 0.92, fres);
	ROUGHNESS = 0.06;
	SPECULAR = 0.9;
	EMISSION = vec3(pow(w1 * w2, 14.0)) * 0.35 * top;
}
