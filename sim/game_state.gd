## 游戏运行状态全集（07 §6.1）—— 金币、库存、塘实例、图鉴、解锁、偏好、保底计数。
##
## 纯逻辑无 Node 依赖；序列化经 SaveManager 落盘。
## 「存档 = 运行状态全集」：本类 to_dict() 覆盖的字段就是玩家拥有的一切。
class_name GameState
extends RefCounted

const SAVE_PATH := "user://save.json"

var gold := 0.0
var food_stock: Dictionary = {}    # food_id -> 数量
var item_stock: Dictionary = {}    # item_id -> 数量
var decoration_stock: Dictionary = {}  # decoration_id -> 库存数量（05 §6：摆入从库存扣，收回回库存）
var ponds: Array = []              # Array[Pond]
var fish_stock: Array = []         # Shared live-fish storage; paused until placed in a pond.
var codex_species: Dictionary = {} # species_id -> {"max_size": g, "min_size": g}（04 图鉴三维之尺寸双记录）
var codex_alleles: Dictionary = {} # allele_id -> true（稀有首见收录）
var codex_decorations: Dictionary = {} # decoration_id -> true（装饰首见收录，05 §7 收录与展示分离）
var unlocks: Dictionary = {}       # 解锁键 -> true（物种/塘类型/配方）
var preferences: Dictionary = {"pure_view": false, "budget_tier": "low"}  # 视图偏好（sim 零感知，仅存档）
var since_rare: Dictionary = {}    # pity_group -> 计数（04 §8：计数器进存档）
var unlocked_slots: Array = []     # 已解锁塘位 id 清单（05 §4.5：坑位 = 第二条金币消耗线）
var current_pond_id := ""          # 当前塘（后院「返回」目标；空 = 本次会话尚未进过塘）
var settled_at := 0.0 # UTC 秒；0 表示旧档尚无时间基线。
var offline_feed_hours := 0.0
var offline_report: Dictionary = {} # 本次启动报告，不是玩家资产。
var breeding_progress: Dictionary = {} # One-time journal rewards, cumulative care time and completion.
var _hatched_uids: Dictionary = {} # Transient view notification, also collected during offline settlement.

func take_hatched_uids() -> Dictionary:
	var result := _hatched_uids
	_hatched_uids={}
	return result


static func from_dict(d: Dictionary) -> GameState:
	var s := GameState.new()
	s.gold = maxf(0.0, float(d.get("gold", 0.0)))
	s.settled_at = maxf(0.0, float(d.get("settled_at", 0.0)))
	s.offline_feed_hours = maxf(0.0, float(d.get("offline_feed_hours", 0.0)))
	s.current_pond_id = str(d.get("current_pond_id", ""))
	for key in ["food_stock", "item_stock", "decoration_stock", "codex_species", "codex_alleles", "codex_decorations", "unlocks", "preferences", "since_rare"]:
		var v: Variant = d.get(key, {})
		if typeof(v) == TYPE_DICTIONARY:
			s.set(key, v.duplicate(true))
	var slots: Variant = d.get("unlocked_slots", null)
	if typeof(slots) == TYPE_ARRAY:
		for sid in slots:
			s.unlocked_slots.append(str(sid))
	else:
		# 旧档缺失：缺省开放初始坑（SaveManager.migrate 会先补，此处兜底）
		for sid in PondSlotCodex.start_ids():
			s.unlocked_slots.append(str(sid))
	# JSON 数字读回是浮点；库存作为离散数量恢复，避免类型漂移。
	for inventory in [s.food_stock, s.item_stock]:
		for key in inventory: inventory[key] = maxi(0, int(inventory[key]))
	var ponds: Variant = d.get("ponds", [])
	if typeof(ponds) == TYPE_ARRAY:
		for entry in ponds:
			if entry is Dictionary:
				s.ponds.append(Pond.from_dict(entry))
	var stored: Variant = d.get("fish_stock", [])
	if stored is Array:
		for entry in stored:
			if entry is Dictionary: s.fish_stock.append(Individual.from_dict(entry))
	BreedingProgress.restore(s,d.get("breeding_progress",null))
	return s


func to_dict() -> Dictionary:
	var fish_out := []
	for fish in fish_stock: fish_out.append(fish.to_dict())
	var ponds_out := []
	for pond in ponds:
		ponds_out.append(pond.to_dict())
	return {
		"breeding_progress": breeding_progress.duplicate(true),
		"settled_at": settled_at,
		"offline_feed_hours": offline_feed_hours,
		"current_pond_id": current_pond_id,
		"gold": gold,
		"food_stock": food_stock.duplicate(),
		"item_stock": item_stock.duplicate(),
		"decoration_stock": decoration_stock.duplicate(),
		"ponds": ponds_out,
		"fish_stock": fish_out,
		"codex_species": codex_species.duplicate(),
		"codex_alleles": codex_alleles.duplicate(),
		"codex_decorations": codex_decorations.duplicate(),
		"unlocks": unlocks.duplicate(),
		"unlocked_slots": unlocked_slots.duplicate(),
		"preferences": preferences.duplicate(),
		"since_rare": since_rare.duplicate(),
	}


# ------------------------------------------------------------ 经济（06 §2/§3）

func add_gold(amount: float) -> void:
	gold = maxf(0.0, gold + amount)


func spend(amount: float) -> bool:
	if gold < amount:
		return false
	gold -= amount
	return true


func add_food(food_id: String, n: int) -> void:
	if FoodsCodex.has(food_id):
		food_stock[food_id] = maxi(0, int(food_stock.get(food_id, 0)) + n)


func take_food(food_id: String, n: int) -> bool:
	var have := int(food_stock.get(food_id, 0))
	if have < n:
		return false
	food_stock[food_id] = have - n
	return true


func add_item(item_id: String, n: int = 1) -> void:
	if ItemsCodex.has(item_id):
		item_stock[item_id] = maxi(0, int(item_stock.get(item_id, 0)) + n)


# ------------------------------------------------------------ 塘（05 §4）

func pond_by_id(instance_id: String) -> Pond:
	for pond in ponds:
		if pond.id == instance_id:
			return pond
	return null


func breeding_block(pond_id: String, a_uid: String, b_uid: String) -> String:
	var pond := pond_by_id(pond_id)
	if pond == null: return "池塘不存在"
	if bool(PondTypeCodex.get_def(pond.type_id).get("display", false)): return "展示塘不能繁殖"
	var a := PondMarket.fish_by_id(self, pond_id, a_uid)
	var b := PondMarket.fish_by_id(self, pond_id, b_uid)
	var pair_block := breeding_pair_block(a,b)
	if not pair_block.is_empty(): return pair_block
	var cooldown := maxf(a.breed_cooldown_hours, b.breed_cooldown_hours)
	if cooldown > 0.0: return "亲鱼休息中，还需 %.1f 小时" % cooldown
	if pond.free_capacity() <= 0: return "没有可供鱼苗入塘的空位"
	return ""

## Stable pair eligibility, shared with view/tool planning; cooldown/capacity
## remain checked by breeding_block immediately before the real transaction.
static func breeding_pair_block(a: Individual, b: Individual) -> String:
	if a == null or b == null: return "请选择两条在塘中的鱼"
	if a.uid == b.uid: return "需要两条不同的鱼"
	if a.species_id != b.species_id: return "请选择同一物种"
	# 海水鱼禁繁殖（05 §3.1 v3 拍板：海水塘=活体收藏陈列）——物种级结构布尔，
	# 数据声明 sterile: true 即拦；非海水物种无此字段，零影响。
	if bool(SpeciesCodex.get_def(a.species_id).get("sterile", false)): return "这个物种不能繁殖（收藏陈列种）"
	if not a.is_valid() or not b.is_valid(): return "亲鱼基因无效"
	if a.stage() != "adult" or b.stage() != "adult": return "两条亲鱼都需要成年"
	return ""


## allow_predation 只有在线全 UI 路径（main._process）传 true；挑战开关
## （preferences.predation_enabled，默认关）在此统一把关，塘只收最终许可。
func step(hours: float, allow_predation: bool = false, defer_visit_expiry: bool = false) -> int:
	BreedingProgress.advance(self,hours)
	var count := 0
	var predation_on := allow_predation and bool(preferences.get("predation_enabled", false))
	for pond in ponds:
		pond.step(hours, predation_on, defer_visit_expiry)
		for child in pond.hatched:
			record_codex(child)
			BreedingProgress.note_hatch(self,child)
			if not _hatched_uids.has(pond.id): _hatched_uids[pond.id]=[]
			_hatched_uids[pond.id].append(child.uid)
			count += 1
		pond.hatched.clear()
	return count


## 新档：一口初始园塘 + 起始库存（数值全部来自 economy/species 配置）。
static func new_game() -> GameState:
	var s := GameState.new()
	for sid in PondSlotCodex.start_ids():
		s.unlocked_slots.append(str(sid))
	var pond := Pond.new()
	pond.id = "pond_1"
	pond.type_id = "garden_pond"
	pond.slot_id = str(PondSlotCodex.start_ids()[0]) if not PondSlotCodex.start_ids().is_empty() else "slot_1"
	pond.ensure_landscape_seed()
	s.ponds.append(pond)
	s.current_pond_id = "pond_1"
	for food_id in FoodsCodex.ids():
		s.add_food(str(food_id), int(Economy.val("initial", "food_units", 0.0)))
	s.gold = Economy.val("initial", "gold", 0.0)
	return s


# ------------------------------------------------------------ 定价（06 §4）

## 售价 = 物种基准价 × 品相系数 × 体型因子 × 未成熟压价。
## 使用同一套座评分；组合观赏分按配置折算交易价值，界面品相不变。
static func sell_price(ind: Individual) -> float:
	var sp := SpeciesCodex.get_def(ind.species_id)
	var base := float(sp.get("base_price", 0.0))
	var score_factor := Economy.score_multiplier(Phenotype.score(ind.genotype,Economy.val("price","combo_bonus_weight",1.0)))
	var lo := Economy.val("price", "size_factor_lo", 0.6)
	var hi := Economy.val("price", "size_factor_hi", 1.4)
	var size_factor := lerpf(lo, hi, ind.growth)
	var adult_at := float(sp.get("growth", {}).get("stage_thresholds", {}).get("adult", 1.0))
	var maturity := 1.0 if ind.growth >= adult_at else Economy.val("price", "maturity_gate", 0.5)
	return base * score_factor * size_factor * maturity


# ------------------------------------------------------------ 图鉴（04 §4 三维）

## 收录：首次获得自动落账（收录与展示分离，05 §7）。
## 尺寸双记录（最大/最小）按物种；稀有首见按表达等位基因。
func record_codex(ind: Individual) -> void:
	var rec: Dictionary = codex_species.get(ind.species_id, {})
	if rec.is_empty():
		codex_species[ind.species_id] = {"max_size": ind.growth, "min_size": ind.growth}
	else:
		rec["max_size"] = maxf(float(rec.get("max_size", 0.0)), ind.growth)
		rec["min_size"] = minf(float(rec.get("min_size", 1.0)), ind.growth)
	for locus in ind.genotype:
		var allele := ind.express(str(locus))
		if not allele.is_empty():
			codex_alleles[allele] = true


## 装饰首见落账（05 §7 收录与展示分离）：买入即收录，收回/摆放不撤销。
func record_deco_codex(deco_id: String) -> void:
	if DecorationCodex.has(deco_id):
		codex_decorations[deco_id] = true
