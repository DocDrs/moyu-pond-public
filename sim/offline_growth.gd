## 离线仅推进生长、水质和库存投喂，不产生金币、捕食或死亡。
class_name OfflineGrowth
extends RefCounted

static func settle(state: GameState, now: float) -> Dictionary:
	var report := {"hours": 0.0, "food_used": 0, "grown": 0, "hatched": 0}
	state.offline_report = report
	if not is_finite(now) or now <= 0.0: return report
	if state.settled_at <= 0.0:
		state.settled_at = now
		return report
	# 时钟倒退保留原时间基线，直到系统时间重新赶上。
	if now <= state.settled_at: return report
	var hours := (now - state.settled_at) / 3600.0
	report.hours = hours
	var before: Dictionary = {}
	for pond in state.ponds:
		for ind in pond.individuals: before[ind.uid] = ind.growth
	var interval := maxf(0.25, Economy.val("offline", "feed_interval_hours", 4.0))
	var enabled := bool(state.preferences.get("offline_auto_feed", true))
	var remaining := hours
	while remaining > 0.0000001:
		var span := remaining
		if enabled and _has_food(state):
			span = minf(span, maxf(0.0, interval - state.offline_feed_hours))
		report.hatched += state.step(span, false, true)
		remaining -= span
		state.offline_feed_hours = fmod(state.offline_feed_hours + span, interval)
		if enabled and span < interval + 0.0000001 and state.offline_feed_hours < 0.0000001:
			for pond in state.ponds:
				var food := _cheapest_food(state, pond)
				if not food.is_empty() and state.take_food(food, 1):
					pond.feed(food, 1)
					report.food_used += 1
	state.settled_at = now
	for pond in state.ponds:
		for ind in pond.individuals:
			if ind.growth > float(before.get(ind.uid, ind.growth)): report.grown += 1
	return report

static func _has_food(state: GameState) -> bool:
	for pond in state.ponds:
		if not _cheapest_food(state, pond).is_empty(): return true
	return false

static func _cheapest_food(state: GameState, pond: Pond) -> String:
	# 展示塘零维护（05 §7，docs/36 §3）：离线自动投喂跳过——不耗库存、不动塘
	if bool(PondTypeCodex.get_def(pond.type_id).get("display", false)):
		return ""
	var chosen := ""
	var price := INF
	for fid in FoodsCodex.ids():
		if int(state.food_stock.get(fid, 0)) <= 0: continue
		var cost := PondMarket.food_price(str(fid))
		if cost < 0.0 or cost >= price: continue
		var food := FoodsCodex.get_def(str(fid))
		for ind in pond.individuals:
			var sp := SpeciesCodex.get_def(ind.species_id)
			if FoodsCodex.palatability(sp, food) > 0.0 and LayerReach.can_reach(str(sp.get("layer", "")), str(food.get("sink_layer", ""))):
				chosen = str(fid)
				price = cost
				break
	return chosen
