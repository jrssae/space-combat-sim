// A jump vortex that was shot down (`VortexRuin`), as its walls and the arcs over them see it, so that the arcs lie on the walls
// whatever these do. Both draw in the funnel's unit frame: x and y shares of the mouth's half axes, z of the depth.
//
// x how far the ruin has come (0 none; 1 the collapse; on to 2 its shreds fly apart), y and z the place of the hit, w seconds since it.
instance uniform vec4 vortex_wound = vec4(0.0);
// How wide the well is (`VortexParts.WELL`).
uniform float well = 0.55;

float hash2(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

// Value noise that repeats every `period` cells in x, so a pattern laid round the funnel closes on itself with no seam.
float pnoise(vec2 p, float period) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float x0 = mod(i.x, period);
	float x1 = mod(i.x + 1.0, period);
	return mix(mix(hash2(vec2(x0, i.y)), hash2(vec2(x1, i.y)), f.x),
			mix(hash2(vec2(x0, i.y + 1.0)), hash2(vec2(x1, i.y + 1.0)), f.x), f.y);
}

// Depth behind the mouth (0 at the rim, 1 at the centre) at radius `r`: a rounded base and gently curving walls.
float profile_z(float r) {
	float e = exp(-1.0 / (well * well));
	return (exp(-r * r / (well * well)) - e) / (1.0 - e);
}

// How far from the hit the current has run over the walls, in mouth radii.
float wound_reach() {
	float x = clamp(vortex_wound.x / 0.62, 0.0, 1.0);
	return 0.12 + 1.75 * x * (0.55 + 0.45 * x);
}

// How long ago it came by `p`, as a share of the time from the hit to the collapse; negative before it has.
float wound_age(vec2 p) {
	return (wound_reach() - distance(p, vortex_wound.yz)) * 0.36;
}

// How far along the burst is: the front loaded way of what it throws, 0 to 1, never back.
float burst_way() {
	float b = clamp(vortex_wound.x - 1.0, 0.0, 1.0);
	return (1.0 - exp(-2.3 * b)) / (1.0 - exp(-2.3));
}

// Where the wall's point `p` is now. The hit rings through the walls, which buckle where it has passed; the funnel keeps its size, and
// strains outward at the end. In the burst they are blown out and forward through the mouth, in tongues of uneven speed. `across` is the
// mouth's half height against the depth.
vec3 wound_bend(vec3 p, float across) {
	float x = vortex_wound.x;
	if (x <= 0.0) {
		return p;
	}
	float t = vortex_wound.w;
	float r = length(p.xy);
	float a = atan(p.y, p.x);
	float turns = a / TAU + 0.5;
	float away = distance(p.xy, vortex_wound.yz);
	float hurt = smoothstep(0.0, 0.3, wound_age(p.xy));
	float ring = sin(15.0 * away - 17.0 * t) * exp(-2.2 * away) * smoothstep(0.0, 0.08, wound_age(p.xy)) * (1.0 - smoothstep(0.3, 0.8, x));
	float lobes = 0.5 * sin(3.0 * a + 4.1 * t + 5.0 * r) + 0.32 * sin(5.0 * a - 6.3 * t + 1.7) + 0.24 * sin(8.0 * a + 7.9 * t - 7.0 * r);
	float deep = hurt * mix(0.03, 0.1, smoothstep(0.15, 0.9, x)) * smoothstep(0.05, 0.5, r);
	float strain = smoothstep(0.6, 1.0, x);
	strain *= strain;
	float scale = 1.0 + deep * lobes + 0.05 * ring + strain * (0.1 + 0.08 * lobes) * smoothstep(0.0, 0.6, r);
	float z = p.z + deep * 0.5 * lobes * (1.0 - p.z) + 0.07 * ring - 0.06 * strain * (1.0 - p.z);
	float out_way = burst_way();
	float tongue = mix(pnoise(vec2(turns * 6.0, r * 2.0 + 3.0), 6.0), pnoise(vec2(turns * 15.0, r * 4.0 + 9.0), 15.0), 0.4);
	float speed = mix(0.3, 1.0, smoothstep(0.05, 0.75, r)) * (0.5 + 1.0 * tongue);
	float turned = a + 0.45 * out_way * (1.2 - r);
	return vec3(vec2(cos(turned), sin(turned)) * (r * scale + 1.35 * out_way * speed), z - out_way * across * (0.7 + 1.9 * speed));
}
