## 塘实例 sim —— 玩家资产（05 §4），纯逻辑无 Node 依赖。
##
## 类型（PondTypeCodex）是配置；本类是实例状态：个体、繁殖预留、
## 装饰、水质、待处理到访。多塘并行挂机 = 多个实例各自 step。
class_name Pond
extends RefCounted

const QUALITY_MAX := 1.0

# ------------------------------------------------------------ 捕食常量（01 §6.2，数值全集中此处）
const PREDATION_HUNGER_HOURS := 12.0        # 【待标定】塘级投喂代理超过该小时数未投喂 → 捕食抑制解除
const PREDATION_CHANCE_FALLBACK := 0.02     # 【待标定】hunt_chance 缺省回退（正式值住 trait_effects.json）

var id: String = ""
var type_id: String = ""
var slot_id: String = ""          # 占用的后院塘位（05 §4.5）；销毁释放坑位
var landscape_seed := 0          # Persistent presentation identity; no ecology effect.
var landscape_version := 1
var individuals: Array = []       # Array[Individual]
var pending_spawn := 0            # 已确认繁殖预留的待产鱼苗数（02 §9）
var decorations: Array = []       # 装饰 id 清单（zone 决定占哪组槽）
var water_quality := QUALITY_MAX  # 0~1 连续变化，不突变（03 §6）
var waste := 0.0                  # 残饵累积量（清底消耗 / 缓慢分解）
var pending_visit: Dictionary = {}  # 待处理到访（05 §5.5），空 = 无
var pending_broods: Array = [] # {remaining_hours, children: Array[Individual]}
var hatched: Array = [] # 瞬时通知，由 GameState.step 消费。
var last_fed_hours_ago := 0.0     # 塘级投喂代理（01 §6.2 拍板）：距最近一次投喂的小时数，进存档
var predation_events: Array = []  # 瞬时通知（不进存档），view 消费后清——仿 hatched 通道


static func from_dict(d: Dictionary) -> Pond:
	var pond := Pond.new()
	pond.id = str(d.get("id", ""))
	pond.type_id = str(d.get("type_id", ""))
	pond.slot_id = str(d.get("slot_id", ""))
	pond.landscape_seed = maxi(0,int(d.get("landscape_seed",0)))
	pond.landscape_version = maxi(1,int(d.get("landscape_version",1)))
	pond.ensure_landscape_seed()
	pond.pending_spawn = maxi(0, int(d.get("pending_spawn", 0)))
	pond.water_quality = clampf(float(d.get("water_quality", QUALITY_MAX)), 0.0, QUALITY_MAX)
	pond.waste = maxf(0.0, float(d.get("waste", 0.0)))
	# 2026-10-02 追加（01 §6.2）：旧档缺失回退 0.0（刚喂过），只追加不改名
	pond.last_fed_hours_ago = maxf(0.0, float(d.get("last_fed_hours_ago", 0.0)))
	var inds: Variant = d.get("individuals", [])
	if typeof(inds) == TYPE_ARRAY:
		for entry in inds:
			if entry is Dictionary:
				pond.individuals.append(Individual.from_dict(entry))
	var decos: Variant = d.get("decorations", [])
	if typeof(decos) == TYPE_ARRAY:
		for deco in decos:
			pond.decorations.append(str(deco))
	var visit: Variant = d.get("pending_visit", {})
	if typeof(visit) == TYPE_DICTIONARY:
		pond.pending_visit = visit
	for brood in d.get("pending_broods", []):
		var children: Array = []
		for child in brood.get("children", []): children.append(Individual.from_dict(child))
		pond.pending_broods.append({"remaining_hours": maxf(0.0, float(brood.get("remaining_hours", 0.0))), "children": children})
	return pond


func to_dict() -> Dictionary:
	ensure_landscape_seed()
	var inds := []
	for ind in individuals:
		inds.append(ind.to_dict())
	var broods: Array = []
	for brood in pending_broods:
		var children: Array = []
		for child in brood.children: children.append(child.to_dict())
		broods.append({"remaining_hours": brood.remaining_hours, "children": children})
	return {
		"pending_broods": broods,
		"id": id,
		"type_id": type_id,
		"slot_id": slot_id,
		"landscape_seed": landscape_seed,
		"landscape_version": landscape_version,
		"individuals": inds,
		"pending_spawn": pending_spawn,
		"decorations": decorations.duplicate(),
		"water_quality": water_quality,
		"waste": waste,
		"last_fed_hours_ago": last_fed_hours_ago,
		"pending_visit": pending_visit.duplicate(),
	}

static func legacy_landscape_seed(pond_id: String, pond_type: String, slot: String) -> int:
	return maxi(1,hash("pond-landscape-v1:%s:%s:%s" % [pond_id,pond_type,slot]) & 0x7fffffff)

func ensure_landscape_seed() -> int:
	if landscape_seed <= 0: landscape_seed = legacy_landscape_seed(id,type_id,slot_id)
	return landscape_seed


# ------------------------------------------------------------ 容量（05 §4）

func capacity() -> int:
	return int(PondTypeCodex.get_def(type_id).get("capacity", 0))


## 水质天花板 = min(1, env.quality_cap)（05 §3.1 v3 土塘浊水低基线；无声明 = 1.0）。
## 只封恢复方向；超顶存量按单步上限缓降（见 _step_slice，03 §6 不突变）。
func quality_ceiling() -> float:
	return minf(QUALITY_MAX, float(PondTypeCodex.get_def(type_id).get("env", {}).get("quality_cap", 1.0)))


## 可用容量 = 上限 − 在塘个体 − 繁殖预留（预留不被购买侵占）。
func free_capacity() -> int:
	return capacity() - individuals.size() - pending_spawn


func can_accept(n: int) -> bool:
	return free_capacity() >= n


## 满员时入塘被 sim 拒绝（不靠 UI 记得拦）。
func add_individual(ind: Individual) -> bool:
	if ind == null or not ind.is_valid() or not can_accept(1):
		return false
	individuals.append(ind)
	return true


## 繁殖确认时预留容量；返回 false = 空间不足，本次抽取不落账。
func reserve_spawn(n: int) -> bool:
	if not can_accept(n):
		return false
	pending_spawn += n
	return true


## 产窝：预留转为真实个体（预留本身就是这些鱼苗的容量承诺）。
func hatch(brood: Array) -> bool:
	if brood.size() > pending_spawn:
		return false
	# 预留释放后容量必须仍然装得下（防预留期间塘被其他鱼占满越界）
	if individuals.size() + brood.size() > capacity():
		return false
	pending_spawn -= brood.size()
	for ind in brood:
		individuals.append(ind)
	return true


# ------------------------------------------------------------ 装饰（05 §6）

func decoration_slots(zone: String) -> int:
	var slots: Dictionary = PondTypeCodex.get_def(type_id).get("slots", {})
	return int(slots.get(zone, 0))


func decorations_in(zone: String) -> int:
	var n := 0
	for deco_id in decorations:
		if DecorationCodex.zone(str(deco_id)) == zone:
			n += 1
	return n


## 摆入：zone 决定占哪组槽，槽满拒绝；效果对塘整体生效。
func add_decoration(deco_id: String) -> bool:
	if not DecorationCodex.has(deco_id):
		return false
	var zone := DecorationCodex.zone(deco_id)
	if decorations_in(zone) >= decoration_slots(zone):
		return false
	decorations.append(deco_id)
	return true


## 某 buff 标记的装饰数量（次数只作强度堆叠，位置不模拟）。
func count_buff(tag: String) -> int:
	var n := 0
	for deco_id in decorations:
		if DecorationCodex.buff_tags(str(deco_id)).has(tag):
			n += 1
	return n


# ------------------------------------------------------------ 喂食（03 §4/§5）

## 投喂 scoops 把：效果均摊给「可达且适口 > 0」的个体；
## 超出消化上限的部分成残饵，压水质（单次变化有上限——不突变）。
## 返回结算报告（view 层显示用，sim 不依赖它）。
## 展示塘早退（05 §7 零维护）：不喂食、不耗库存、水质残饵不动（docs/36 §3）。
func feed(food_id: String, scoops: int) -> Dictionary:
	var report := {"eaten": 0, "leftover": 0.0, "quality_drop": 0.0}
	if bool(PondTypeCodex.get_def(type_id).get("display", false)):
		return report
	var food := FoodsCodex.get_def(food_id)
	if food.is_empty() or scoops <= 0:
		return report
	last_fed_hours_ago = 0.0  # 塘级投喂代理清零（01 §6.2：喂饱抑制捕食）

	# 可达且适口 > 0 的个体参与分摊
	var eaters: Array = []
	for ind in individuals:
		var sp := SpeciesCodex.get_def(ind.species_id)
		if FoodsCodex.palatability(sp, food) > 0.0 \
				and LayerReach.can_reach(sp.get("layer", ""), str(food.get("sink_layer", ""))):
			eaters.append(ind)

	var total := float(scoops)
	var digest_cap := Economy.val("digest", "base", 2.0) \
		+ Economy.val("digest", "per_individual", 0.1) * float(individuals.size())
	var consumed := minf(total, digest_cap) if not eaters.is_empty() else 0.0
	var leftover := total - consumed

	# 营养均摊到每个 eater：growth 轴 × 适口系数 → 直接进度增量
	# （增量常数住 economy；时间性成长走 step，两条路分开）
	if not eaters.is_empty():
		var per := consumed / float(eaters.size())
		var gain_per_unit := Economy.val("growth", "growth_per_nutrition", 0.02)
		for ind in eaters:
			var pal := FoodsCodex.palatability(SpeciesCodex.get_def(ind.species_id), food)
			ind.receive_nutrition(food, per * pal)
			var gain := per * float(food.get("nutrition", {}).get("growth", 0.0)) * pal * gain_per_unit
			ind.growth = minf(Individual.GROWTH_MAX, ind.growth + gain)

	# 残饵 → 水质下降（速率有上限）
	var drop := leftover * Economy.val("water", "waste_per_unit", 0.01)
	drop = minf(drop, Economy.val("water", "max_shift_per_feed", 0.05))
	water_quality = maxf(0.0, water_quality - drop)
	waste += leftover

	report["eaten"] = eaters.size()
	report["leftover"] = leftover
	report["quality_drop"] = drop
	return report


# ------------------------------------------------------------ 推进（03 §6 / 01 §7）

## 推进 hours 小时：残饵分解（cleaner 加速）→ 水质连续变化 → 全塘成长。
## allow_predation 仅在线全 UI 路径传 true（01 §6.2：离线/壁纸不结算捕食）；
## 挑战开关本身由 GameState.step 用 preferences 把关，这里只收最终许可。
## 展示塘早退（05 §7 退休制，docs/36 §3）：零维护——不成长、不繁殖、
## 不捕食、水质残饵全冻结；到访本就被 _advance_visit 拒绝，离线亦零变化。
func step(hours: float, allow_predation: bool = false, defer_visit_expiry: bool = false) -> void:
	if bool(PondTypeCodex.get_def(type_id).get("display", false)):
		return
	_advance_visit(hours, defer_visit_expiry)
	_finish_broods()
	# 同一积分步长用于实时和离线；长时间的干净满水质区间直接推进。
	# 天花板塘（env.quality_cap < 1）哪怕水质满格也可能要缓降超顶存量，不能走快路。
	while hours > 0.0:
		var span := minf(hours, 0.25)
		if waste <= 0.0 and water_quality >= QUALITY_MAX and water_quality <= quality_ceiling():
			span = hours
		for brood in pending_broods:
			if float(brood.remaining_hours) > 0.0: span = minf(span, float(brood.remaining_hours))
		_step_slice(span, allow_predation)
		for brood in pending_broods: brood.remaining_hours = maxf(0.0, float(brood.remaining_hours) - span)
		_finish_broods()
		hours = maxf(0.0, hours - span)


func _finish_broods() -> void:
	for brood in pending_broods.duplicate():
		if float(brood.remaining_hours) <= 0.0000001 and hatch(brood.children):
			hatched.append_array(brood.children)
			pending_broods.erase(brood)


# ------------------------------------------------------------ 到访（05 §5.5）

## 到访速率（次/小时）= 基础率 × wild_lure 放大器^装饰数。
## 数值住 economy（visit / buff_effects），本函数只组装——装饰是放大器不是开关。
func visit_rate_per_hour() -> float:
	var base := Economy.val("visit", "base_rate_per_hour", 0.01)
	var mult := Economy.buff_value("wild_lure", "visit_rate_mult", 1.0)
	return base * mult ** float(count_buff("wild_lure"))


## 推进到访位：有待处理只走表（停留期过鱼自行离开，无金币无图鉴），
## 待处理期间暂停生成新到访（05 §5.5）。离线 / 壁纸只保留待处理位，不耗停留期。
func _advance_visit(hours: float, defer_expiry: bool = false) -> void:
	if hours <= 0.0:
		return
	if not pending_visit.is_empty():
		if defer_expiry: return
		pending_visit["expires_hours"] = maxf(0.0, float(pending_visit.get("expires_hours", 0.0)) - hours)
		if float(pending_visit.get("expires_hours", 0.0)) <= 0.0:
			pending_visit = {}
		return
	# 只有声明了到访池的生产塘接待；展示塘零维护不接待
	var type_def := PondTypeCodex.get_def(type_id)
	if bool(type_def.get("display", false)) or str(type_def.get("visit_pool", "")).is_empty():
		return
	if randf() < minf(1.0, visit_rate_per_hour() * hours):
		_spawn_visit()


## 从塘类型的到访池 roll 一条待处理到访；个体快照生成时定死（确认时基因已定，防确认后翻面）。
func _spawn_visit() -> void:
	var pool_id := str(PondTypeCodex.get_def(type_id).get("visit_pool", ""))
	var entry := VisitPoolCodex.roll_entry(pool_id)
	if entry.is_empty():
		return
	var ind := Individual.new_wild(str(entry.get("species", "")), entry.get("gene_weights", {}), entry.get("size_range", []))
	pending_visit = {
		"pool_id": pool_id,
		"rarity_tier": str(entry.get("rarity_tier", "common")),  # 2026-10-02 追加：稀客 UI 文案消费；旧档缺失回退 common
		"expires_hours": Economy.val("visit", "stay_hours", 24.0),
		"individual": ind.to_dict(),
	}


## Shared by natural growth and the view's current-conditions time estimate.
func growth_multiplier(quality: float) -> float:
	var quality_mult := lerpf(Economy.val("growth","quality_mult_lo",0.6),1.0,quality)
	var bias := float(PondTypeCodex.get_def(type_id).get("env",{}).get("growth_bias",1.0))
	return quality_mult*bias

func _step_slice(hours: float, allow_predation: bool = false) -> void:
	if hours <= 0.0:
		return
	last_fed_hours_ago += hours
	_advance_predation(hours, allow_predation)

	# 残饵分解：cleaner 标签（前提层 bottom）加速——全局效果表唯一出处
	var decay := Economy.val("water", "waste_decay_per_hour", 0.02)
	for ind in individuals:
		var sp := SpeciesCodex.get_def(ind.species_id)
		if sp.get("traits", []).has("cleaner") \
				and TraitEffects.requires_layer("cleaner") == str(sp.get("layer", "")) \
				and TraitEffects.has("cleaner"):
			# Historical key stores the additional fraction: 0.5 means +50%,
			# not half the natural rate. Cleaner must never hinder self-cleaning.
			decay *= 1.0 + maxf(0.0,TraitEffects.effect_value("cleaner", "waste_decay_mult", 0.0))
			break
	var average_waste := (waste + maxf(0.0, waste - decay * hours)) * 0.5
	waste = maxf(0.0, waste - decay * hours)

	# 水质：残饵压、自然回升（水草装饰加速——buff 数值住 economy；塘级自净偏移 env.recover_mult）
	var recover := Economy.val("water", "natural_recover_per_hour", 0.004)
	recover *= Economy.buff_value("water_quality", "recover_mult", 1.0) ** count_buff("water_quality")
	recover *= float(PondTypeCodex.get_def(type_id).get("env", {}).get("recover_mult", 1.0))
	var old_quality := water_quality
	var rate := recover - average_waste * Economy.val("water", "waste_per_unit", 0.01)
	# 单步变化上限：治愈系不搞一夜暴毙（03 §6 拍板）
	var limit := Economy.val("water", "max_shift_per_hour", 0.05)
	var delta := clampf(rate, -limit, limit) * hours
	# 水质天花板（env.quality_cap，土塘 0.7）：恢复方向封顶；
	# 超顶存量（刚购置实例/理论旧档）按单步上限缓降，不突变（03 §6）。
	var ceiling := quality_ceiling()
	if water_quality > ceiling:
		water_quality = maxf(ceiling, water_quality - limit * hours)
	else:
		water_quality = clampf(water_quality + delta, 0.0, ceiling)

	# 全塘成长：水质是公共乘数（03 §6 作用面），塘环境 growth_bias 是乘法偏移
	var growth_mult := growth_multiplier((old_quality+water_quality)*0.5)
	for ind in individuals:
		ind.advance_breeding(hours)
		ind.wild_acclimation_hours = maxf(0.0, ind.wild_acclimation_hours - hours)
		ind.advance_growth(hours, growth_mult)


# ------------------------------------------------------------ 捕食（01 §6.2）

## 挑战结算（只在在线全 UI 路径被许可；离线/壁纸/未开启一律不触发）。
## 前提：许可开 + 塘内有 predator 个体 + 塘内有其他物种的苗阶段个体 +
## 塘级投喂代理超过饥饿阈值（喂饱抑制）。概率 = hunt_chance × hours（泊松式判定，
## 期望次数 = chance × hours，切片安全）。被捕食个体真实移除（无补偿），
## 事件记入 predation_events（瞬时通知，仿 hatched 通道，view 消费后清）。
func _advance_predation(hours: float, allowed: bool) -> void:
	if not allowed or hours <= 0.0:
		return
	if last_fed_hours_ago <= PREDATION_HUNGER_HOURS:
		return
	var has_predator := false
	var fries: Array = []
	for ind in individuals:
		var sp := SpeciesCodex.get_def(ind.species_id)
		if sp.get("traits", []).has("predator") \
				and TraitEffects.has("predator") \
				and TraitEffects.requires_layer("predator") == str(sp.get("layer", "")):
			has_predator = true
		elif ind.stage() == "fry":
			fries.append(ind)
	if not has_predator or fries.is_empty():
		return
	var chance := TraitEffects.effect_value("predator", "hunt_chance", PREDATION_CHANCE_FALLBACK)
	var expected := maxf(0.0, chance) * hours
	if randf() < 1.0 - exp(-expected):
		var victim: Individual = fries[randi() % fries.size()]
		individuals.erase(victim)
		predation_events.append({"uid": victim.uid, "species_id": victim.species_id})
