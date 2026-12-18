shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque, specular_schlick_ggx;
// Stylized animated water with multi-wave ripples, caustics shimmer and crest foam.
uniform vec4 shallow : source_color = vec4(0.32, 0.78, 0.88, 0.54);
uniform vec4 deep : source_color = vec4(0.07, 0.26, 0.48, 0.86);
uniform vec4 foam_col : source_color = vec4(0.92, 0.98, 1.0, 0.9);
uniform float wave = 0.04;
varying vec3 wpos;
varying float top;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	top = step(0.5, NORMAL.y);
	float w = sin(wpos.x * 2.1 + TIME * 1.8) + cos(wpos.z * 1.7 + TIME * 1.4)
		+ sin((wpos.x + wpos.z) * 1.15 - TIME * 1.1) * 0.45;
	VERTEX.y += top * w * wave;
}

void fragment() {
	float t = TIME;
	float w1 = sin(wpos.x * 3.1 + t * 2.1 + sin(wpos.z * 1.4 + t * 0.5)) * 0.5 + 0.5;
	float w2 = sin(wpos.z * 2.9 - t * 1.7 + cos(wpos.x * 0.9 - t * 0.4)) * 0.5 + 0.5;
	float caustic = pow(clamp(w1 * w2 * 1.25, 0.0, 1.0), 5.0);
	vec3 wn = normalize(vec3((w1 - 0.5) * 0.4, 1.0, (w2 - 0.5) * 0.4));
	vec3 vn = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	NORMAL = normalize(mix(NORMAL, vn, top));
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	vec3 water_rgb = mix(deep.rgb, shallow.rgb, clamp(fres * 0.75 + w1 * w2 * 0.28, 0.0, 1.0));
	float crest = smoothstep(0.76, 0.96, w1 * w2) * top;
	water_rgb = mix(water_rgb, foam_col.rgb, crest * 0.42);
	ALBEDO = water_rgb;
	ALPHA = mix(deep.a, 0.94, fres);
	ROUGHNESS = 0.05;
	SPECULAR = 0.95;
	EMISSION = (shallow.rgb * caustic * 0.22 + vec3(pow(w1 * w2, 12.0)) * 0.4) * top;
}
