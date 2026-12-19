## 野钓逻辑 —— 04 线纯逻辑层，无 Node 依赖；view/fishing 场景与 tools/fishing_test 共用。
##
## 契约出处（docs/17 §2/§3 / docs/04）：
##   造鱼唯一入口 Individual.new_wild，禁第二份"按条目造鱼"实现（17 §3）。
##   杂物率全局上限 junk_ratio_cap（economy.json）；时段/天气/饵料修饰只乘鱼类条目，
##   杂物权重不动——修饰后杂物率只降不升，天然不越界（04 §4）。
##   pity：阈值住 economy.json pity.groups（配置），计数器住 GameState.since_rare（存档链已冻结）；
##   QTE 失败不清零，稀有内容成功钓获才重置（04 §8）。
##   钓获不可立即出售：适应期时长读 economy wild_acclimation.sell_unlock_hours（04 §9）。
class_name FishingLogic
extends RefCounted

## QTE 与等待数值【待标定】——04 线暂管；标定后迁 economy（本常量表是唯一住处，勿散写）。
## 拉锯（04 §6.1）数值见下方 FIGHT_*；盯漂（04 §6 拍板 2026-10-01）数值见 BITE_/FAKE_*。

## 盯漂提竿（04 §6 拍板 2026-10-01）——默认模式，单击提竿，无持续操作。
const BITE_WINDOW_BASE := 1.2     # 提竿反应窗口基准（秒）
const BITE_WINDOW_SHRINK := 0.4   # 大小收窄幅度（growth 1.0 时 -0.4s，"影子好大"兑现拉力）
const BITE_WINDOW_MIN := 0.8      # 窗口下限（体验差不是门槛差）
const FAKE_COUNT_MIN := 0         # 假信号次数下限
const FAKE_COUNT_MAX := 2         # 假信号次数上限
const FAKE_GAP_MIN := 1.2         # 假信号间隔下限（秒）
const FAKE_GAP_MAX := 3.2         # 假信号间隔上限（秒）
const FAKE_VISUAL := 0.45         # 轻点视觉时长（秒）
const WAIT_BASE := 2.0            # 等待秒数下限（由出率推导，不进配置——04 §6）
const WAIT_SPAN := 7.0            # 等待秒数跨度
const WAIT_REF_WEIGHT := 60.0     # 出率→等待换算的参考权重
const BAIT_ATTRACT_MULT := 1.5    # 饵料 attract 命中的权重乘数【待标定】

## 拉锯（04 §6.1 低频张力拉锯）数值【待标定】——曲线住池条目 fight 字段，本表只放结构常数。
const FIGHT_MAX_DURATION := 12.0  # 拉锯时长封顶（拍板 ~12 秒；条目 duration 超出被 clamp）
const FIGHT_REEL_PROGRESS := 0.055  # 区内收线：额外进度/秒 × pull（操作加速的主要来源）
const FIGHT_REEL_DRAIN := 0.12     # 区内收线：额外鱼力消耗/秒 × pull（收线消耗鱼力）
const FIGHT_TENSION_RATE := 0.26   # 区外硬拉：张力/秒 × pull（断线唯一来源，约 4 秒断 @pull1）
const FIGHT_TENSION_RELAX := 0.35  # 松手：张力消退/秒（不操作永不断线的另一面）
const FIGHT_BAR_SPEED := 1.2       # 拉锯指针基准速度（× 阶段 sweep × 大小加成）
const FIGHT_BAR_SPEED_SIZE := 0.3  # 拉锯大小速度加成（growth 1.0 时 +30%，弱于默认 QTE）
const FIGHT_ZONE_DEFAULT := 0.5    # 阶段未声明 zone 时的张力区中心


# ------------------------------------------------------------ 出率（04 §3/§7）

## 场景与经济仿真共用家塘钓运聚合，装饰数值仍只读 economy。
static func player_luck(state: GameState) -> float:
	var luck := 1.0
	for pond in state.ponds:
		luck *= Economy.buff_value("fishing_luck", "rare_weight_mult", 1.0) ** pond.count_buff("fishing_luck")
	return luck

## 钓获杂物 / 装饰的唯一资产结算；展示卡只消费报告，不再次发奖励。
static func settle_junk(state: GameState, entry: Dictionary, pond: Pond = null) -> Dictionary:
	var item_id := str(entry.get("item",""))
	if bool(entry.get("decoration",false)):
		var placed := pond!=null and pond.add_decoration(item_id)
		if placed: state.record_deco_codex(item_id)
		return {"gold":0.0,"decoration_placed":placed}
	var value := int(ItemsCodex.get_def(item_id).get("value",0))
	state.add_item(item_id,1)
	state.add_gold(float(value))
	return {"gold":float(value),"decoration_placed":false}

## 单条鱼类条目的有效权重：基础权重 × 时段 × 物种作息 × 天气 × 饵料 × 家塘钓运（全是乘法偏移，绝对量只此一处）。
## 修饰不作用于杂物条目——杂物率修饰后只降不升（04 §4 上限的结构性保障）。
## luck_mult 只乘稀有档条目（05 §5 fishing_luck / rare_weight_mult，家塘装饰聚合，语义见 economy.json buff_effects）。
## 物种 activity 修正（docs/38 拍板 2026-10-07）：夜行物种夜竿 ×nocturnal_night_mult、昼竿 ×nocturnal_day_mult，
## 昼行物种恒 ×1.0；数值唯一住处 economy.json fishing 段【待标定】归 06。activity 参数 = 时段键（diurnal/nocturnal）。
static func effective_fish_weight(spot: Dictionary, entry: Dictionary,
		activity: String = "", weather: String = "", bait: Dictionary = {},
		luck_mult: float = 1.0) -> float:
	var w := float(entry.get("weight", 0.0))
	if w <= 0.0:
		return 0.0
	var mult := 1.0
	mult *= _condition_mult(spot.get("time_mod", {}), activity)
	mult *= _condition_mult(spot.get("weather_mod", {}), weather)
	mult *= _bait_mult(entry, bait)
	if activity != "":
		var sid := str(entry.get("species", ""))
		if SpeciesCodex.has(sid) \
				and str(SpeciesCodex.get_def(sid).get("activity", "diurnal")) == "nocturnal":
			var key := "nocturnal_night_mult" if activity == "nocturnal" else "nocturnal_day_mult"
			mult *= Economy.section("fishing").get(key, 1.0)
	if luck_mult != 1.0 and str(entry.get("rarity_tier", "common")) == "rare":
		mult *= luck_mult
	return w * mult


## 04 数据使用 *_bias；显式枚举键优先，旧清单无需迁移，也不叠乘两个同义键。
static func _condition_mult(modifiers: Dictionary, condition: String) -> float:
	if condition.is_empty():
		return 1.0
	return float(modifiers.get(condition, modifiers.get(condition + "_bias", 1.0)))


## 饵料 attract 命中（04 §7）：token = 物种 id 或水层枚举（引用单向：饵料不反向知道野钓）。
## attract 清单住饵料条目（03）， foods.json 尚未声明该字段时恒为 1.0。
static func _bait_mult(entry: Dictionary, bait: Dictionary) -> float:
	var tokens: Array = bait.get("attract", [])
	if tokens.is_empty():
		return 1.0
	var sid := str(entry.get("species", ""))
	var layer := ""
	if SpeciesCodex.has(sid):
		layer = str(SpeciesCodex.get_def(sid).get("layer", ""))
	for t in tokens:
		var token := str(t)
		if token == sid or (MpEnums.LAYERS.has(token) and token == layer):
			return BAIT_ATTRACT_MULT
	return 1.0


## 等待时长由出率推导（04 §6：不进饵料/钓点配置）——总有效权重越高咬得越快。
static func wait_seconds(spot_id: String, activity: String = "", weather: String = "",
		bait: Dictionary = {}) -> float:
	var spot := FishingSpotsCodex.get_def(spot_id)
	var total := 0.0
	for entry in spot.get("pool", []):
		if bool(entry.get("junk", false)):
			total += float(entry.get("weight", 0.0))
		else:
			total += effective_fish_weight(spot, entry, activity, weather, bait)
	var slow := 1.0 - minf(1.0, total / (total + WAIT_REF_WEIGHT))
	return clampf(WAIT_BASE + WAIT_SPAN * slow, WAIT_BASE, WAIT_BASE + WAIT_SPAN)


# ------------------------------------------------------------ pity（04 §8）

## 该钓点声明了的 pity_group 清单（稀有条目上的 pity_group 字段）。
static func pity_groups(spot: Dictionary) -> Array:
	var out := {}
	for entry in spot.get("pool", []):
		var g := str(entry.get("pity_group", ""))
		if not g.is_empty():
			out[g] = true
	return out.keys()


## 是否达到任一保底阈值（计数器 = since[pity_group]）。
static func pity_due(spot: Dictionary, since: Dictionary) -> bool:
	var groups: Dictionary = Economy.section("pity").get("groups", {})
	for g in pity_groups(spot):
		var table: Dictionary = groups.get(g, {})
		if int(since.get(g, 0)) >= int(table.get("threshold", 999999)):
			return true
	return false


## 一竿结束更新 pity 计数（04 §8：QTE 失败不清零，稀有成功钓获才重置）。
## caught = 这竿最终成功钓上（QTE 通过）。
static func note_result(spot: Dictionary, entry: Dictionary, caught: bool, since: Dictionary) -> void:
	var rare_hit := caught and str(entry.get("rarity_tier", "common")) == "rare"
	for g in pity_groups(spot):
		if rare_hit:
			since[g] = 0
		else:
			since[g] = int(since.get(g, 0)) + 1


# ------------------------------------------------------------ 一竿结算（04 §4/§5/§8）

## 一竿的幕后 roll：pity 强制稀有池 → 修饰权重 → 杂物率钳制 → 按权重抽条目。
## 返回 {"kind": "fish"/"junk", "entry": 池条目, "pity_forced": bool}。
static func spot_roll(spot_id: String, since: Dictionary, activity: String = "",
		weather: String = "", bait: Dictionary = {}, luck_mult: float = 1.0) -> Dictionary:
	var spot := FishingSpotsCodex.get_def(spot_id)
	var force := pity_due(spot, since)
	var fish: Array = []          # [entry, weight] 二元组
	var fish_total := 0.0
	var junk: Array = []
	var junk_total := 0.0
	for entry in spot.get("pool", []):
		if bool(entry.get("junk", false)):
			junk.append(entry)
			junk_total += float(entry.get("weight", 0.0))
			continue
		if force and str(entry.get("rarity_tier", "common")) != "rare":
			continue
		var w := effective_fish_weight(spot, entry, activity, weather, bait, luck_mult)
		if w > 0.0:
			fish.append([entry, w])
			fish_total += w
	# pity 强制但钓点没有稀有条目（数据错误兜底）：退回普通池，不空竿死锁。
	if force and fish.is_empty():
		force = false
		for entry in spot.get("pool", []):
			if bool(entry.get("junk", false)):
				continue
			var w2 := effective_fish_weight(spot, entry, activity, weather, bait, luck_mult)
			if w2 > 0.0:
				fish.append([entry, w2])
				fish_total += w2
	# 杂物率钳制：杂物占比 ≤ cap（pity 强制池时杂物整体让位）。
	var junk_scale := 1.0
	if force:
		junk_scale = 0.0
	else:
		var cap := Economy.num("junk_ratio_cap", 0.05)
		var max_junk := fish_total * cap / maxf(0.000001, 1.0 - cap)
		if junk_total > max_junk:
			junk_scale = max_junk / junk_total
	var entries: Array = []
	var total := fish_total
	for pair in fish:
		entries.append([pair[0], float(pair[1])])
	for entry in junk:
		var w3 := float(entry.get("weight", 0.0)) * junk_scale
		if w3 > 0.0:
			entries.append([entry, w3])
			total += w3
	if total <= 0.0:
		return {"kind": "none", "entry": {}, "pity_forced": force}
	var roll := randf() * total
	for pair in entries:
		roll -= float(pair[1])
		if roll <= 0.0:
			var entry: Dictionary = pair[0]
			return {
				"kind": "junk" if bool(entry.get("junk", false)) else "fish",
				"entry": entry,
				"pity_forced": force,
			}
	return {"kind": "none", "entry": {}, "pity_forced": force}


## 钓获实例化 —— 唯一造鱼入口（docs/17 §3）：uid / 基因模板补座 / size_range roll 都在这里发生。
## 野生个体入塘即带适应期初值（04 §9）：递减在 sim 侧随塘 tick，放生/入册路径不受影响
## （不在塘中不递减；字段随个体 to_dict 转移，跨塘不重置）。
static func make_catch(entry: Dictionary) -> Individual:
	var ind := Individual.new_wild(
		str(entry.get("species", "")),
		entry.get("gene_weights", {}),
		entry.get("size_range", []))
	ind.wild_acclimation_hours = Economy.val("wild_acclimation", "sell_unlock_hours", 48.0)
	return ind


# ------------------------------------------------------------ QTE（04 §6 默认 / §6.1 拉锯）

## fight 字段读取（唯一入口，04 §6.1 / 17 §2）：杂物禁带（带了也忽略）；
## 缺失或非法（无 phases / duration ≤ 0）→ 空字典 = 走默认 QTE，代码零分支于条目内容。
## 曲线住数据：phases 数组的 span/pull/sweep/zone 全部由数据驱动，这里只做归一化容错。
static func fight_cfg(entry: Dictionary) -> Dictionary:
	if bool(entry.get("junk", false)):
		return {}
	var raw: Variant = entry.get("fight", null)
	if typeof(raw) != TYPE_DICTIONARY:
		return {}
	var cfg: Dictionary = raw
	var phases_raw: Variant = cfg.get("phases", null)
	if typeof(phases_raw) != TYPE_DICTIONARY and typeof(phases_raw) != TYPE_ARRAY:
		return {}
	var duration := clampf(float(cfg.get("duration", 0.0)), 0.0, FIGHT_MAX_DURATION)
	if duration <= 0.0:
		return {}
	var phases := []
	var span_total := 0.0
	for ph in phases_raw:
		if typeof(ph) != TYPE_DICTIONARY:
			return {}
		var span := float(ph.get("span", 0.0))
		if span < 0.0:
			return {}
		span_total += span
		phases.append({
			"span": span,
			"pull": maxf(0.0, float(ph.get("pull", 1.0))),
			"sweep": maxf(0.05, float(ph.get("sweep", 1.0))),
			"zone": clampf(float(ph.get("zone", FIGHT_ZONE_DEFAULT)), 0.0, 1.0),
		})
	if phases.is_empty() or span_total <= 0.0:
		return {}
	for ph in phases:
		ph["span"] = float(ph["span"]) / span_total  # span 按比例归一，数据不拘绝对值
	return {
		"duration": duration,
		"tension_width": clampf(float(cfg.get("tension_width", 0.26)), 0.05, 0.6),
		"phases": phases,
	}


## QTE 状态机。q 是纯数据字典，view 只负责画与喂 dt/输入，测试可直接改字段。
## mode = "float"（盯漂提竿，04 §6 拍板 2026-10-01 默认）或 "fight"（延长拉锯，§6.1 保留）。
static func qte_new(entry: Dictionary, growth: float) -> Dictionary:
	var cfg := fight_cfg(entry)
	if not cfg.is_empty():
		return _fight_qte_new(cfg, growth)
	return float_new()


## 盯漂提竿状态机（04 §6）：pre（等待，含假信号）→ bite（反应窗口）。
## 单击提竿不是按住；窗口由 view 用浮标下沉深度表现，不出 UI 条。
static func float_new() -> Dictionary:
	return {
		"mode": "float",
		"phase": "pre",
		"window": BITE_WINDOW_BASE,
		"elapsed": 0.0,
		"fake_left": randi_range(FAKE_COUNT_MIN, FAKE_COUNT_MAX),
		"fake_timer": randf_range(FAKE_GAP_MIN, FAKE_GAP_MAX),
		"fake_active": 0.0,
		"status": "running",
	}


## 咬钩：打开反应窗口（随个体大小收窄，体验差不是门槛差）。
static func float_open_window(f: Dictionary, growth: float) -> void:
	f["phase"] = "bite"
	f["elapsed"] = 0.0
	f["window"] = clampf(
		BITE_WINDOW_BASE - BITE_WINDOW_SHRINK * clampf(growth, 0.0, 1.0),
		BITE_WINDOW_MIN, BITE_WINDOW_BASE)


## 推进：pre 阶段调度假信号（fake_active = 轻点视觉剩余时长，view 消费）；
## bite 阶段倒数窗口，超时 status = "timeout"（跑鱼）。
static func float_tick(f: Dictionary, dt: float) -> String:
	if str(f.get("status", "running")) != "running":
		return str(f["status"])
	if float(f.get("fake_active", 0.0)) > 0.0:
		f["fake_active"] = maxf(0.0, float(f["fake_active"]) - dt)
	if str(f.get("phase", "pre")) == "pre":
		if int(f.get("fake_left", 0)) > 0:
			f["fake_timer"] = float(f["fake_timer"]) - dt
			if float(f["fake_timer"]) <= 0.0:
				f["fake_left"] = int(f["fake_left"]) - 1
				f["fake_active"] = FAKE_VISUAL
				f["fake_timer"] = randf_range(FAKE_GAP_MIN, FAKE_GAP_MAX)
	else:
		f["elapsed"] = float(f["elapsed"]) + dt
		if float(f["elapsed"]) >= float(f["window"]):
			f["status"] = "timeout"
	return str(f["status"])


## 提竿判定：窗口内 = 捕获；等待期/假信号期提竿 = 空军（本竿作废，不算失败——04 §6）。
static func float_hook(f: Dictionary) -> String:
	if str(f.get("phase", "pre")) == "bite" and str(f.get("status", "running")) == "running":
		return "catch"
	return "void"


static func _fight_qte_new(cfg: Dictionary, growth: float) -> Dictionary:
	var phases: Array = cfg["phases"]
	var first: Dictionary = phases[0]
	var half := float(cfg["tension_width"]) * 0.5
	return {
		"mode": "fight",
		"progress": 0.0,
		"tension": 0.0,
		"stamina": 1.0,                       # 鱼力：自然衰减兜底，0 = 鱼被拖垮 = 捕获
		"elapsed": 0.0,
		"duration": float(cfg["duration"]),
		"phases": phases,
		"phase": 0,
		"bar": randf(),
		"bar_dir": 1.0,
		"size_mult": FIGHT_BAR_SPEED_SIZE * clampf(growth, 0.0, 1.0),
		"speed": FIGHT_BAR_SPEED * float(first.get("sweep", 1.0)) \
			* (1.0 + FIGHT_BAR_SPEED_SIZE * clampf(growth, 0.0, 1.0)),
		"safe_center": float(first.get("zone", FIGHT_ZONE_DEFAULT)),
		"safe_width": float(cfg["tension_width"]),
		"status": "running",
	}


## 推进一帧：返回当前 status（"running"/"timeout"/"success"/"fail"）。
static func qte_tick(q: Dictionary, dt: float, holding: bool) -> String:
	if str(q.get("status", "running")) != "running":
		return str(q["status"])
	if str(q.get("mode", "float")) == "fight":
		_fight_tick(q, dt, holding)
		if float(q["progress"]) >= 1.0:
			q["status"] = "success"
		elif float(q["tension"]) >= 1.0:
			q["status"] = "fail"
	else:
		float_tick(q, dt)
	return str(q["status"])


## 拉锯模式（04 §6.1）：同构承重墙——等也会赢（鱼力自然衰减到 0 = 捕获），
## 操作是增益不是义务：区内收线加速（进度 + 鱼力消耗），区外硬拉才涨张力（断线唯一来源）。
static func _fight_tick(q: Dictionary, dt: float, holding: bool) -> void:
	q["elapsed"] = float(q["elapsed"]) + dt
	var phases: Array = q["phases"]
	var duration := float(q["duration"])
	# 阶段推进：由 elapsed 占比落在哪段 span 决定（数据数组驱动，禁逐段代码分支）
	var idx := _fight_phase(q)
	if idx != int(q["phase"]):
		q["phase"] = idx
		var ph: Dictionary = phases[idx]
		q["safe_center"] = float(ph.get("zone", FIGHT_ZONE_DEFAULT))  # 鱼"变向"：张力区移动
		q["bar_dir"] = -1.0 if float(q["bar_dir"]) > 0.0 else 1.0     # 指针反向
		q["speed"] = FIGHT_BAR_SPEED * float(ph.get("sweep", 1.0)) \
			* (1.0 + FIGHT_BAR_SPEED_SIZE * float(q.get("size_mult", 0.0)))
	_sweep_bar(q, float(q["speed"]), dt)
	var pull := float(phases[idx].get("pull", 1.0))
	var half := float(q["safe_width"]) * 0.5
	var in_zone := absf(float(q["bar"]) - float(q["safe_center"])) <= half
	# 鱼力自然衰减（兜底主路径：完全不操作，拖满 duration 也捕获）
	q["stamina"] = float(q["stamina"]) - dt / duration
	if holding:
		if in_zone:
			q["progress"] = minf(1.0, float(q["progress"]) + (1.0 / duration + FIGHT_REEL_PROGRESS * pull) * dt)
			q["stamina"] = float(q["stamina"]) - FIGHT_REEL_DRAIN * pull * dt
		else:
			q["tension"] = minf(1.0, float(q["tension"]) + FIGHT_TENSION_RATE * pull * dt)
	else:
		q["tension"] = maxf(0.0, float(q["tension"]) - FIGHT_TENSION_RELAX * dt)
	# 时长硬封顶：elapsed 到顶必捕获（承重墙的第二重保证，float 衰减不欠账）；
	# 鱼力耗尽 = 鱼被拖垮 = 提前捕获（区内收线加速的兑现路径）。
	if float(q["elapsed"]) >= duration or float(q["stamina"]) <= 0.0:
		q["progress"] = 1.0


## 指针三角波往返（两模式共用）。
static func _sweep_bar(q: Dictionary, speed: float, dt: float) -> void:
	var bar := float(q["bar"]) + float(q["bar_dir"]) * speed * dt
	if bar >= 1.0:
		bar = 2.0 - bar
		q["bar_dir"] = -1.0
	elif bar <= 0.0:
		bar = -bar
		q["bar_dir"] = 1.0
	q["bar"] = clampf(bar, 0.0, 1.0)


## 当前阶段下标：由 elapsed/duration 与各段 span 的累计比例决定。
static func _fight_phase(q: Dictionary) -> int:
	var phases: Array = q["phases"]
	var ratio := clampf(float(q["elapsed"]) / float(q["duration"]), 0.0, 0.999999)
	var acc := 0.0
	for i in phases.size():
		acc += float(phases[i].get("span", 0.0))
		if ratio < acc:
			return i
	return int(phases.size()) - 1


# ------------------------------------------------------------ 适应期（04 §9 / docs/17 §4）

## 适应期状态已进个体存档链（01 线兑现需求单）：Individual.wild_acclimation_hours，
## >0 禁售；递减由 sim 统一管理（Pond._step_slice 随塘 tick，跨塘转移不重置）——
## 本层只写初值（make_catch）与读资格（can_sell），不做第二份递减（防双扣）。
## 时长唯一出处：economy.json → wild_acclimation.sell_unlock_hours。


## can_sell：市场出售资格查询（view 层显示用；权威拦截在 PondMarket.sell_fish，同口径）。
## 适应期未满的野生个体不可售；非野生（字段 0.0）恒可售。
static func can_sell(ind: Individual) -> bool:
	return ind.wild_acclimation_hours <= 0.0
