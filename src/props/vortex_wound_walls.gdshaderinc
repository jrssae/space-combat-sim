// What becomes of the walls of a jump vortex that was shot down: they tear into a fine net of golden threads, wound tight round the
// throat and wide toward the mouth, along which small flashes run. Included by the funnel's shader, which has the spiral's coordinates.

// The threads' amber gold (they take a little of the walls' own color), the paler one a thread flashes to, and the light of the flash deep
// in the throat on what is near it.
uniform vec3 net_gold = vec3(0.92, 0.31, 0.07);
uniform vec3 net_flash = vec3(1.0, 0.52, 0.18);
uniform vec3 throat_light = vec3(1.0, 0.36, 0.6);

// The net's threads: borders between the rounded cells of a random pattern, `around` cells round the funnel (it closes on itself).
// Returns the distance from the nearest thread and that thread's own number.
vec2 wound_net(vec2 q, float around) {
	vec2 cell = floor(q);
	vec2 f = q - cell;
	vec2 near_at = vec2(0.0);
	vec2 near_step = vec2(0.0);
	float near_id = 0.0;
	float best = 9.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 step_to = vec2(float(i), float(j));
			vec2 id = vec2(mod(cell.x + step_to.x, around), cell.y + step_to.y);
			vec2 at = step_to + 0.1 + 0.8 * vec2(hash2(id + 3.1), hash2(id + 57.3)) - f;
			float d = dot(at, at);
			if (d < best) {
				best = d;
				near_at = at;
				near_step = step_to;
				near_id = hash2(id + 91.7);
			}
		}
	}
	// The borders are summed softly, so that the threads flow into each other where they meet.
	float sum = 0.0;
	float border = 9.0;
	float other_id = 0.0;
	for (int j = -2; j <= 2; j++) {
		for (int i = -2; i <= 2; i++) {
			vec2 step_to = near_step + vec2(float(i), float(j));
			vec2 id = vec2(mod(cell.x + step_to.x, around), cell.y + step_to.y);
			vec2 at = step_to + 0.1 + 0.8 * vec2(hash2(id + 3.1), hash2(id + 57.3)) - f;
			vec2 between = at - near_at;
			if (dot(between, between) > 1e-4) {
				float d = dot(0.5 * (near_at + at), normalize(between));
				sum += exp(-16.0 * d);
				if (d < border) {
					border = d;
					other_id = hash2(id + 91.7);
				}
			}
		}
	}
	return vec2(max(-log(sum) / 16.0, 0.0), fract(near_id + other_id));
}

// A thread's light at `d` from it: a thin bright line in a soft glow. One thinner than a pixel (`px`) gets dimmer instead.
float wound_thread(float d, float width, float px) {
	float drawn = max(width, 0.8 * px);
	float line = exp(-d * d / (drawn * drawn)) * min(width / drawn, 1.0);
	return line + 0.32 * exp(-d / (3.2 * drawn)) * min(2.0 * width / drawn, 1.0);
}

// The torn wall at the flat place `p`, spiral place `w` (turns), from its whole `c` and `a`. `px_turns` is how many turns round the
// funnel one pixel covers, `way` which way the spiral winds, `pale` the wall's highlight.
void wound_walls(vec2 p, float w, float px_turns, float way, vec3 pale, inout vec3 c, inout float a) {
	float x = vortex_wound.x;
	float t = vortex_wound.w;
	float r = max(length(p), 0.02);
	float lr = log(r);
	float age = wound_age(p);
	float burst = clamp(x - 1.0, 0.0, 1.0);
	// Rows of cells lie close at the throat and wide at the mouth, so the threads there run nearly in rings.
	float turns = w - way * 0.3 * lr;
	float row = 3.1 * lr - 0.85 * lr * lr;
	float row_rate = 3.1 - 1.7 * lr;
	vec2 bent = vec2(pnoise(vec2(turns * 14.0, row * 1.1), 14.0), pnoise(vec2(turns * 14.0 + 0.5, row * 1.1 + 17.0), 14.0)) - 0.5;
	vec2 wide_net = wound_net(vec2(turns * 11.0, row) + 1.1 * bent, 11.0);
	vec2 fine_net = wound_net(vec2(turns * 26.0 + 0.4, row * 2.3 + 5.0) + 1.5 * bent, 26.0);
	float px_row = px_turns * TAU * row_rate;
	float px_wide = 0.5 * (px_turns * 11.0 + px_row);
	float px_fine = 0.5 * (px_turns * 26.0 + 2.3 * px_row);
	float uneven = pnoise(vec2(turns * 9.0, row * 0.9 + 4.0), 9.0);
	// It tears first where the ball struck; the thin places sooner than the thick.
	float torn_for = age + 0.3 * smoothstep(0.55, 1.0, x) - 0.12 * uneven;
	float open = smoothstep(0.0, 0.26, torn_for);
	float gone = smoothstep(0.12, 0.6, torn_for);
	float wide_thread = wound_thread(wide_net.x, mix(0.035, 0.075, r) * mix(1.6, 1.0, open) * (0.7 + 0.6 * uneven), px_wide);
	float fine_thread = wound_thread(fine_net.x, 0.05, px_fine) * mix(0.75, 0.45, r);
	// In the burst the fine ones go first, then the wide ones, the throat's before the rim's, in uneven stretches.
	float stretch = pnoise(vec2(turns * 13.0, row * 1.7 + 21.0), 13.0);
	fine_thread *= 1.0 - smoothstep(0.05, 0.5, burst - 0.3 * stretch);
	wide_thread *= 1.0 - smoothstep(0.0, 0.32, burst - 0.12 - 0.4 * stretch - 0.32 * smoothstep(0.1, 0.7, r));
	float net = clamp(wide_thread + 0.7 * fine_thread, 0.0, 1.3);
	// Small flashes: now and then a thread brightens for an instant, and a glint runs along it.
	float beat = t * 13.0 + 7.0 * wide_net.y;
	float flash = step(0.84, hash2(vec2(wide_net.y * 53.0, floor(beat)))) * (1.0 - fract(beat));
	float glint = smoothstep(0.66, 0.9, pnoise(vec2(turns * 16.0, row * 1.6 - way * t * 6.0 + 9.0 * wide_net.y), 16.0));
	float alive = open * clamp(0.75 * flash + 0.6 * glint, 0.0, 1.0);
	vec3 gold = mix(pale, net_gold, 0.78) * mix(0.55, 1.05, uneven);
	gold = mix(gold, net_flash * 1.25, alive * 0.6);
	gold = mix(gold, net_gold * vec3(0.75, 0.5, 0.35), smoothstep(0.15, 0.75, burst));  // embers as it flies
	// Between the threads a dark veil is left, which goes too; the throat stays black behind them until the burst.
	c *= 1.0 - 0.6 * open;
	float veil = mix(1.0, 0.1, gone) * (1.0 - smoothstep(0.0, 0.2, burst));
	veil = max(veil, smoothstep(0.26, 0.14, r) * (1.0 - smoothstep(0.0, 0.08, burst)));
	float lit = clamp(net, 0.0, 1.0) * open;
	c = mix(c * veil, gold, clamp(lit / max(lit + veil * (1.0 - lit), 1e-3), 0.0, 1.0));
	a *= lit + veil * (1.0 - lit);
	// The flash deep in the throat lights the net from within.
	float throat = smoothstep(0.85, 1.0, x) * (1.0 - smoothstep(0.1, 0.55, burst));
	c += throat_light * throat * exp(-3.6 * r);
}
