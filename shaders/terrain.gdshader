shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
// Smooth organic terrain, textured triplanar in world space so nothing reads as blocks.
// UV2 = the triangle's two material layers (A, B); UV.x = weight of B at this vertex; COLOR = occlusion.
// Albedo alpha = 1 - glow (lava, embers). Normal map alpha = roughness.
uniform sampler2DArray albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);
uniform float normal_strength = 1.0;
uniform float glow_energy = 2.2;
uniform float tex_scale = 0.75;
uniform float detail = 1.0;          // close-up micro detail (0 = off)
// dig target: soft highlight and cracks painted on the surface
uniform vec3 target_pos = vec3(0.0, 9999.0, 0.0);
uniform float target_amt = 0.0;
uniform float crack_amt = 0.0;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

vec3 hash3(vec3 p) {
	p = vec3(dot(p, vec3(127.1, 311.7, 74.7)), dot(p, vec3(269.5, 183.3, 246.1)), dot(p, vec3(113.5, 271.9, 124.6)));
	return fract(sin(p) * 43758.5453);
}

float crack_lines(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	float f1 = 8.0;
	float f2 = 8.0;
	for (int z = -1; z <= 1; z++)
	for (int y = -1; y <= 1; y++)
	for (int x = -1; x <= 1; x++) {
		vec3 g = vec3(float(x), float(y), float(z));
		vec3 o = hash3(i + g);
		float d = length(g + o - f);
		if (d < f1) { f2 = f1; f1 = d; } else if (d < f2) { f2 = d; }
	}
	return f2 - f1;
}

vec4 tri_sample(sampler2DArray tex, vec2 ux, vec2 uy, vec2 uz, vec3 bw, float layer) {
	return texture(tex, vec3(ux, layer)) * bw.x + texture(tex, vec3(uy, layer)) * bw.y + texture(tex, vec3(uz, layer)) * bw.z;
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash3(i).x;
	float b = hash3(i + vec3(1, 0, 0)).x;
	float c = hash3(i + vec3(0, 1, 0)).x;
	float d = hash3(i + vec3(1, 1, 0)).x;
	float e = hash3(i + vec3(0, 0, 1)).x;
	float g = hash3(i + vec3(1, 0, 1)).x;
	float h = hash3(i + vec3(0, 1, 1)).x;
	float k = hash3(i + vec3(1, 1, 1)).x;
	return mix(mix(mix(a, b, f.x), mix(c, d, f.x), f.y), mix(mix(e, g, f.x), mix(h, k, f.x), f.y), f.z);
}

void fragment() {
	vec3 n = normalize(wnrm);
	vec3 bw = pow(abs(n), vec3(4.0));
	bw /= (bw.x + bw.y + bw.z);
	float layer = floor(UV2.x + 0.5);
	float layer_b = floor(UV2.y + 0.5);
	// organic border between two materials
	float wb = 0.0;
	if (layer_b != layer) {
		float nn = vnoise(wpos * 2.3) * 0.65 + vnoise(wpos * 6.1) * 0.35;
		wb = smoothstep(0.42, 0.58, UV.x + (nn - 0.5) * 0.7);
	}
	vec3 p = wpos * tex_scale;
	vec2 ux = vec2(p.z * sign(n.x), -p.y);
	vec2 uy = vec2(p.x, p.z * sign(n.y));
	vec2 uz = vec2(-p.x * sign(n.z), -p.y);
	vec4 ax = texture(albedo_tex, vec3(ux, layer));
	vec4 ay = texture(albedo_tex, vec3(uy, layer));
	vec4 az = texture(albedo_tex, vec3(uz, layer));
	vec4 a = ax * bw.x + ay * bw.y + az * bw.z;
	vec4 nbl = vec4(0.0);
	if (wb > 0.001) {
		a = mix(a, tri_sample(albedo_tex, ux, uy, uz, bw, layer_b), wb);
		nbl = tri_sample(normal_tex, ux, uy, uz, bw, layer_b);
	}
	vec4 nx = texture(normal_tex, vec3(ux, layer));
	vec4 ny = texture(normal_tex, vec3(uy, layer));
	vec4 nz = texture(normal_tex, vec3(uz, layer));
	if (wb > 0.001) {
		nx = mix(nx, nbl, wb);
		ny = mix(ny, nbl, wb);
		nz = mix(nz, nbl, wb);
	}
	vec3 tx = vec3((nx.rg * 2.0 - 1.0) * normal_strength, 1.0);
	vec3 ty = vec3((ny.rg * 2.0 - 1.0) * normal_strength, 1.0);
	vec3 tz = vec3((nz.rg * 2.0 - 1.0) * normal_strength, 1.0);
	// whiteout blend (tangent axes follow the projections above)
	vec3 wn = n
		+ bw.x * vec3(0.0, -tx.y, tx.x * sign(n.x))
		+ bw.y * vec3(ty.x, 0.0, ty.y * sign(n.y))
		+ bw.z * vec3(-tz.x * sign(n.z), -tz.y, 0.0);
	wn = normalize(wn);
	// micro detail: the same material at 4.3x, dominant projection only, faded out with distance
	// (gives grit and crumbs when the face is right in front of the claws)
	float near_k = detail * (1.0 - smoothstep(2.0, 7.0, length(wpos - CAMERA_POSITION_WORLD)));
	if (near_k > 0.01) {
		vec2 du = bw.x > bw.y && bw.x > bw.z ? ux : (bw.y > bw.z ? uy : uz);
		vec4 dn = texture(normal_tex, vec3(du * 4.3 + 0.37, layer));
		vec4 da = texture(albedo_tex, vec3(du * 4.3 + 0.37, layer));
		float dl = dot(da.rgb, vec3(0.33)) / max(dot(a.rgb, vec3(0.33)), 0.05);
		a.rgb *= mix(1.0, clamp(dl, 0.6, 1.4), 0.35 * near_k);
		vec3 dnv = vec3(dn.rg * 2.0 - 1.0, 0.0) * 0.6 * near_k;
		wn = normalize(wn + bw.x * vec3(0.0, -dnv.y, dnv.x) + bw.y * vec3(dnv.x, 0.0, dnv.y) + bw.z * vec3(-dnv.x, -dnv.y, 0.0));
	}
	// macro variation: broad patches of lighter, darker, warmer and cooler ground break the tiling
	float m1 = vnoise(wpos * 0.21 + 3.7);
	float m2 = vnoise(wpos * 0.73 + 11.1);
	float macro = m1 * 0.65 + m2 * 0.35;
	a.rgb *= mix(0.8, 1.14, macro);
	a.rgb = mix(a.rgb, a.rgb * vec3(1.06, 0.98, 0.9), smoothstep(0.55, 0.8, m2) * 0.6);
	vec3 col = a.rgb * COLOR.rgb * tint;
	float rough = nx.a * bw.x + ny.a * bw.y + nz.a * bw.z;
	vec3 q = abs(wpos - target_pos) - vec3(0.3);
	float d = length(max(q, vec3(0.0)));
	float mask = 1.0 - smoothstep(0.12, 0.42, d);
	// subtle subterranean moisture: deeper rock and earth catch warm lantern highlights
	float damp = smoothstep(-2.0, -22.0, wpos.y) * 0.32;
	rough = mix(rough, max(rough * 0.48, 0.2), damp);
	col *= mix(1.0, 0.88, damp);
	if (mask > 0.0) {
		col += vec3(0.09, 0.075, 0.045) * mask * target_amt;
		if (crack_amt > 0.0) {
			float e = crack_lines(wpos * 3.2);
			float line = 1.0 - smoothstep(0.02, 0.06 + 0.1 * crack_amt, e);
			float grow = smoothstep(0.0, 1.0, crack_amt * 1.4) * mask;
			col *= 1.0 - line * grow * 0.88;
		}
	}
	// seen from inside the ground (a camera brushing a wall): solid dark earth, never the sky
	// (judged by the terrain's own normal, not the triangle winding, so a flipped triangle is drawn normally)
	if (dot(n, CAMERA_POSITION_WORLD - wpos) < -0.02) {
		col = a.rgb * 0.08;
		wn = -n;
	}
	vec3 view_n = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	float rim = pow(1.0 - clamp(dot(view_n, VIEW), 0.0, 1.0), 3.4);
	col += col * rim * 0.18;
	ALBEDO = col;
	NORMAL = view_n;
	ROUGHNESS = rough;
	SPECULAR = 0.35;
	EMISSION = a.rgb * (1.0 - a.a) * glow_energy;
}
