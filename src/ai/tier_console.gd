class_name TierConsole
extends RefCounted
## The low-attention tier's console (architecture §6.4, §17.14): provider `tier`, registered by the `TierDirector` that owns it.


static func register(director: TierDirector) -> void:
	DebugConsole.registry.register_provider(&"tier", ConsoleVars.new({
		&"radius_m": {"get": TierDirector.radius_m, "unit": "m", "doc": "Ships within this of the player fly in Jolt; beyond it plus 10 % they are tier rows (the setting tier_radius_m; 0 = off)"},
		&"period_ticks": {"get": TierDirector.period_ticks, "doc": "Ticks between a tier row's beats (the setting tier_hz)"},
		&"fighters": {"get": director.tier_fighters, "doc": "Fighters in the tier now"},
		&"capitals": {"get": director.tier_capitals, "doc": "Capitals in the tier now"},
		&"rows": {"get": func() -> int: return int(director.core().tier_count()) if director.core() != null else 0,
				"doc": "Tier rows in the core now"},
		&"hulks": {"get": func() -> int: return int(director.core().tier_hulks()) if director.core() != null else 0,
				"doc": "Tier rows drifting as hulks"},
		&"promotions": {"get": func() -> int: return director.promotions, "doc": "Rows handed back onto their bodies so far"},
		&"demotions": {"get": func() -> int: return director.demotions, "doc": "Bodies parked into the tier so far"},
		&"step_us": {"get": func() -> int: return int(director.core().tier_step_us()) if director.core() != null else 0,
				"unit": "us", "doc": "The last tick's tier integration inside the core's first sync; wall clock"},
		&"director_us": {"get": func() -> int: return director.last_us, "unit": "us", "doc": "The last tick's handovers; wall clock"},
		&"brain_period_ticks": {"get": TierDirector.brain_period_ticks, "doc": "Ticks between a tier fighter's thinks (the setting tier_brain_hz, M4-T22)"},
		&"shots": {"get": func() -> int: return int(director.core().tier_shots()) if director.core() != null else 0,
				"doc": "Tier fighters' shots rolled so far (M4-T22)"},
		&"hits": {"get": func() -> int: return int(director.core().tier_hits()) if director.core() != null else 0,
				"doc": "Tier fighters' rolled hits so far (M4-T22)"},
		&"hits_landed": {"get": func() -> int: return director.hits_landed, "doc": "Tier fighters' hits landed through a Damageable so far (a target gone takes none)"},
		&"land_us": {"get": func() -> int: return director.land_us, "unit": "us", "doc": "The last tick's landing of the tier fighters' hits; wall clock"},
		&"capital_rolls": {"get": func() -> int: return _far_readout(director, 0),
				"doc": "Far capitals' gun rolls run so far, one a second each"},
		&"capital_hits": {"get": func() -> int: return _far_readout(director, 3),
				"doc": "Far capitals' rolled hits landed so far"},
		&"capital_fire_us": {"get": func() -> float: return CapitalGuns.of(director.world).far_us() if CapitalGuns.of(director.world) != null else 0.0,
				"unit": "us", "doc": "The last tick's far-capital rolls; wall clock (M4-T22)"},
		&"seed": {"get": func() -> int: return director.seed_value, "doc": "The seed the tier's rolls draw from (the bench's seed; fix round 1)"},
		&"rams": {"get": func() -> int: return director.rams_landed, "doc": "Rams the tier landed so far (a committed rammer meeting its target where one of the two is a tier row; fix round 1)"},
		&"thinks": {"get": func() -> int: return int(NativeBrains.host(director.get_tree()).tier_thinks()) if NativeBrains.host(director.get_tree()) != null else 0,
				"doc": "Tier fighters' thinks in the last handed-over AI step (fix round 1)"},
		&"think_us": {"get": func() -> float: return float(NativeBrains.host(director.get_tree()).tier_think_us()) if NativeBrains.host(director.get_tree()) != null else 0.0,
				"unit": "us", "doc": "Their summed time on the step's own clock: the worker thread when sim_step is threaded, the main thread when delayed (fix round 1)"},
		&"proxy_dots": {"get": func() -> int: return FarDots.of(director.world).tier_shown if FarDots.of(director.world) != null else 0,
				"doc": "Tier fighters drawn as far dots by the last frame (M4-T23)"},
		&"proxy_hulls": {"get": func() -> int: return FarHulls.of(director.world).shown if FarHulls.of(director.world) != null else 0,
				"doc": "Tier capitals drawn as far hull instances by the last frame (M4-T23)"},
		&"proxy_us": {"get": director.proxy_us, "unit": "us",
				"doc": "The last frame's far proxy update on the CPU: the far dots (near and tier) and the far hulls; wall clock (M4-T23)"},
		&"flashes": {"get": func() -> int: return FarFlashes.of(director.world).flash_count() if FarFlashes.of(director.world) != null else 0,
				"doc": "Far deaths shining as point flashes now (M4-T23)"},
		&"cleared": {"get": func() -> int: return int(director.core().tier_cleared()) if director.core() != null else 0,
				"doc": "Promotions moved clear of a rock or mine they overlapped so far (M4-T23)"},
		&"cost_us": {"get": func() -> String: return "%.1f fighters, %.1f capitals; %.3f a fighter, %.2f a capital" % Array(director.cost_means()),
				"doc": "The tier's main-thread cost per tick since the bench's window began (or the first tier row): the fighters' part (integration, rolls, landing), the far capitals' rolls, and each per row, us; wall clock (M4-T22)"},
	}), director)


# Entry `i` of the capital guns' far readouts (`CapitalGuns.far_readouts`).
static func _far_readout(director: TierDirector, i: int) -> int:
	var guns: CapitalGuns = CapitalGuns.of(director.world)
	return int(guns.far_readouts()[i]) if guns != null else 0
