## Atomic v0 transactions. Prices and availability come from existing catalogs.
class_name PondMarket
extends RefCounted

static func seed_price(species_id: String) -> float:
	return float(SpeciesCodex.get_def(species_id).get("base_price", 0.0)) * Economy.val("price", "seed_ratio", 0.0)

static func seed_available(state: GameState, species_id: String) -> bool:
	var sp := SpeciesCodex.get_def(species_id)
	var unlock: Dictionary = sp.get("unlock", {})
	return not sp.is_empty() and str(unlock.get("type", "")) == "shop" and (str(unlock.get("from", "")) == "start" or bool(state.unlocks.get(species_id, false)))

## Every offer describes an exact foundation genotype; browsing never rolls fish.
static func stock_offers(state: GameState, species_id: String = "") -> Array:
	var out: Array=[]
	for id in ShopStrainCodex.ids():
		var offer := ShopStrainCodex.get_def(str(id))
		if not species_id.is_empty() and str(offer.species_id)!=species_id: continue
		if not strain_available(state,str(id)): continue
		offer.price=strain_price(str(id))
		out.append(offer)
	return out

static func strain_price(strain_id: String) -> float:
	var definition := ShopStrainCodex.get_def(strain_id)
	return seed_price(str(definition.species_id)) if not definition.is_empty() else -1.0

static func strain_available(state: GameState, strain_id: String) -> bool:
	var definition := ShopStrainCodex.get_def(strain_id)
	return not definition.is_empty() and seed_available(state,str(definition.species_id))

static func food_price(food_id: String) -> float:
	for source in FoodsCodex.get_def(food_id).get("sources", []):
		if str(source.get("type", "")) == "shop":
			return float(source.get("price", -1.0))
	return -1.0

## 物种入塘准入唯一出处（05 §3.1 / docs/37）：空串=可入，否则为拒因。
## 语义：塘声明非空 species_whitelist 时以塘侧清单为准（显式契约覆盖 habitats）；
## 否则按物种 habitats 声明制。买苗 / 转移 / 钓获入塘三路径共用，禁第二份实现。
static func habitat_rejection(pond: Pond, species_id: String) -> String:
	var whitelist: Array = PondTypeCodex.get_def(pond.type_id).get("species_whitelist", [])
	if not whitelist.is_empty():
		if whitelist.has(species_id):
			return ""
		return "该塘不适合饲养这个物种"
	if SpeciesCodex.get_def(species_id).get("habitats", []).has(pond.type_id):
		return ""
	return "当前池塘不适合饲养此鱼"

static func buy_seed(state: GameState, pond_id: String, species_id: String) -> Dictionary:
	return buy_strain(state,pond_id,ShopStrainCodex.default_id(species_id))

static func buy_strain(state: GameState, pond_id: String, strain_id: String) -> Dictionary:
	var pond := state.pond_by_id(pond_id)
	if pond == null or not strain_available(state,strain_id):
		return {"ok": false, "message": "此鱼苗暂不可购买"}
	var species_id := str(ShopStrainCodex.get_def(strain_id).species_id)
	if bool(PondTypeCodex.get_def(pond.type_id).get("display", false)):
		return {"ok": false, "message": "展示塘不接受商店鱼苗"}
	var habitat_reject := habitat_rejection(pond, species_id)
	if not habitat_reject.is_empty():
		return {"ok": false, "message": habitat_reject}
	if not pond.can_accept(1):
		return {"ok": false, "message": "池塘已满，请先腾出位置"}
	var price := strain_price(strain_id)
	if not is_finite(price) or price <= 0.0:
		return {"ok": false, "message": "鱼苗价格不可用"}
	if state.gold < price:
		return {"ok": false, "message": "金币不足"}
	var ind := ShopStrainCodex.create_founder(strain_id)
	if ind == null or not ind.is_valid():
		return {"ok":false,"message":"基础品系基因不可用，未扣金币"}
	if not pond.add_individual(ind):
		return {"ok": false, "message": "鱼苗未能入塘，未扣金币"}
	state.gold -= price
	state.record_codex(ind)
	var message := "收藏幼苗已入塘，此物种不可繁殖" if bool(SpeciesCodex.get_def(species_id).get("sterile",false)) else "基础品系幼苗已入塘，成年后可与同种亲本配对"
	return {"ok": true, "message": message, "uid": ind.uid, "price": price,"strain_id":strain_id}

static func buy_food(state: GameState, food_id: String, count: int = 1) -> Dictionary:
	var unit := food_price(food_id)
	var cost := unit * count
	if count <= 0 or not is_finite(cost) or unit < 0.0:
		return {"ok": false, "message": "此饲料暂不可购买"}
	if state.gold < cost:
		return {"ok": false, "message": "金币不足"}
	state.gold -= cost
	state.add_food(food_id, count)
	return {"ok": true, "message": "饲料已补充", "price": cost}

## Backyard purchases do not depend on the currently selected pond or its capacity.
static func buy_seed_to_stock(state: GameState, species_id: String) -> Dictionary:
	return buy_strain_to_stock(state,ShopStrainCodex.default_id(species_id))

static func buy_strain_to_stock(state: GameState, strain_id: String) -> Dictionary:
	if not strain_available(state,strain_id): return {"ok":false,"message":"此基础品系暂不可购买"}
	var price := strain_price(strain_id)
	if not is_finite(price) or price<=0: return {"ok":false,"message":"鱼苗价格不可用"}
	if state.gold<price: return {"ok":false,"message":"金币不足"}
	var fish := ShopStrainCodex.create_founder(strain_id)
	if fish==null or not fish.is_valid(): return {"ok":false,"message":"基础品系基因不可用，未扣金币"}
	state.fish_stock.append(fish)
	state.gold-=price
	state.record_codex(fish)
	return {"ok":true,"message":"已收入共享仓库，可选择池塘放入","uid":fish.uid,"price":price,"strain_id":strain_id}

static func stored_fish(state: GameState, uid: String) -> Individual:
	for fish in state.fish_stock:
		if fish.uid==uid: return fish
	return null

static func store_fish(state: GameState, pond_id: String, uid: String) -> Dictionary:
	var source := state.pond_by_id(pond_id)
	var fish := fish_by_id(state,pond_id,uid)
	if source==null or fish==null: return {"ok":false,"message":"这条鱼已不在塘中"}
	if stored_fish(state,uid)!=null: return {"ok":false,"message":"这条鱼已在仓库中"}
	source.individuals.erase(fish)
	state.fish_stock.append(fish)
	return {"ok":true,"message":"已收入共享仓库，成长与适应期暂停，放入池塘后继续","uid":uid}

static func stock_placement_rejection(state: GameState, uid: String, pond_id: String) -> String:
	var fish := stored_fish(state,uid)
	var target := state.pond_by_id(pond_id)
	if fish==null: return "这条鱼已不在仓库中"
	if target==null: return "目标池塘不存在"
	if not target.can_accept(1): return "目标塘已满，请先腾出位置"
	var pt := PondTypeCodex.get_def(target.type_id)
	if bool(pt.get("display",false)):
		if fish.stage()!="adult": return "荣誉塘只收成年鱼"
		var sp := SpeciesCodex.get_def(fish.species_id)
		var overlap := false
		for id in pt.get("display_for",[]):
			if sp.get("habitats",[]).has(id): overlap=true
		if not overlap or not pt.get("layers",[]).has(sp.get("layer","")): return "这个展示塘不适合陈列该物种"
		return ""
	return habitat_rejection(target,fish.species_id)

static func place_stored_fish(state: GameState, uid: String, pond_id: String) -> Dictionary:
	var reason := stock_placement_rejection(state,uid,pond_id)
	if not reason.is_empty(): return {"ok":false,"message":reason}
	var fish := stored_fish(state,uid)
	state.fish_stock.erase(fish)
	state.pond_by_id(pond_id).individuals.append(fish)
	return {"ok":true,"message":"已放入池塘，成长、基因与适应期保持不变","uid":uid,"pond_id":pond_id}

## Preview and commit use inventory order and the existing single-fish rules.
## A partial batch leaves every rejected individual in shared storage.
static func stock_batch_preview(state: GameState, uids: Array, pond_id: String) -> Dictionary:
	var target := state.pond_by_id(pond_id)
	var space := maxi(0,target.free_capacity()) if target!=null else 0
	var requested: Array[String]=[]
	var accepted: Array[String]=[]
	var skipped := {}
	for value in uids:
		var uid := str(value)
		if requested.has(uid): continue
		requested.append(uid)
	var ordered: Array[String]=[]
	for fish in state.fish_stock:
		if requested.has(fish.uid): ordered.append(fish.uid)
	for uid in requested:
		if not ordered.has(uid): ordered.append(uid)
	for uid in ordered:
		var reason := stock_placement_rejection(state,uid,pond_id)
		if reason.is_empty() and accepted.size()>=space: reason="目标塘已满，请先腾出位置"
		if reason.is_empty(): accepted.append(uid)
		else: skipped[uid]=reason
	return {"uids":accepted,"requested_count":requested.size(),"skipped":skipped,"free_slots":space}

static func stock_batch_reasons(skipped: Dictionary) -> String:
	var counts := {}
	for reason in skipped.values(): counts[reason]=int(counts.get(reason,0))+1
	var parts := PackedStringArray()
	for reason in counts: parts.append("%s × %d" % [reason,counts[reason]])
	return "；".join(parts)

static func place_stored_fish_batch(state: GameState, uids: Array, pond_id: String) -> Dictionary:
	var preview := stock_batch_preview(state,uids,pond_id)
	var moved: Array[String]=[]
	var skipped: Dictionary=preview.skipped.duplicate()
	for uid in preview.uids:
		var report := place_stored_fish(state,uid,pond_id)
		if bool(report.ok): moved.append(uid)
		else: skipped[uid]=str(report.message)
	var message := "已放入 %d 条；仓库剩余 %d 条。" % [moved.size(),state.fish_stock.size()]
	if not skipped.is_empty(): message+=" 本次 %d 条未放入：%s。" % [skipped.size(),stock_batch_reasons(skipped)]
	if int(preview.requested_count)==0: message="仓库中已没有待放入的鱼。"
	return {"ok":not moved.is_empty(),"message":message,"pond_id":pond_id,"uids":moved,"placed_count":moved.size(),"skipped":skipped,"remaining_stock_count":state.fish_stock.size()}


# ------------------------------------------------------------ 装饰（05 §5/§6）

## shop 售价唯一住处在条目 sources；非 shop 来源（catch/codex）无价可买。
static func decoration_price(deco_id: String) -> float:
	for source in DecorationCodex.get_def(deco_id).get("sources", []):
		if str(source.get("type", "")) == "shop":
			return float(source.get("price", -1.0))
	return -1.0

static func buy_decoration(state: GameState, deco_id: String) -> Dictionary:
	if not DecorationCodex.has(deco_id):
		return {"ok": false, "message": "没有这件装饰"}
	var price := decoration_price(deco_id)
	if not is_finite(price) or price <= 0.0:
		return {"ok": false, "message": "此装饰不在商店出售"}
	if state.gold < price:
		return {"ok": false, "message": "金币不足"}
	state.gold -= price
	state.decoration_stock[deco_id] = int(state.decoration_stock.get(deco_id, 0)) + 1
	state.record_deco_codex(deco_id)   # 首见收录（05 §7）：买入落账，收回不撤销
	return {"ok": true, "message": "已收入库房，去塘边摆放吧", "price": price}

## 摆放：库存 > 0 + 塘存在 + 非展示塘 + zone 槽位有余。buff 全塘生效（05 §6 位置不模拟）。
static func place_decoration(state: GameState, pond_id: String, deco_id: String) -> Dictionary:
	var pond := state.pond_by_id(pond_id)
	if pond == null:
		return {"ok": false, "message": "没有这口塘"}
	if int(state.decoration_stock.get(deco_id, 0)) <= 0:
		return {"ok": false, "message": "库房里没有这件装饰"}
	if not DecorationCodex.has(deco_id):
		return {"ok": false, "message": "没有这件装饰"}
	if bool(PondTypeCodex.get_def(pond.type_id).get("display", false)):
		return {"ok": false, "message": "展示塘不摆放装饰（v3）"}
	var zone := DecorationCodex.zone(deco_id)
	if pond.decorations_in(zone) >= pond.decoration_slots(zone):
		return {"ok": false, "message": "这个区域的装饰位已满"}
	pond.decorations.append(deco_id)
	state.decoration_stock[deco_id] = int(state.decoration_stock.get(deco_id, 0)) - 1
	if int(state.decoration_stock[deco_id]) <= 0:
		state.decoration_stock.erase(deco_id)
	return {"ok": true, "message": "已摆好", "zone": zone}

## 收回：不消失，回库存（05 §6 拍板）。装饰可随时自由收回，零代价。
static func remove_decoration(state: GameState, pond_id: String, deco_id: String) -> Dictionary:
	var pond := state.pond_by_id(pond_id)
	if pond == null or not pond.decorations.has(deco_id):
		return {"ok": false, "message": "塘里没有这件装饰"}
	pond.decorations.erase(deco_id)
	state.decoration_stock[deco_id] = int(state.decoration_stock.get(deco_id, 0)) + 1
	return {"ok": true, "message": "已收回库房"}

static func fish_by_id(state: GameState, pond_id: String, uid: String) -> Individual:
	var pond := state.pond_by_id(pond_id)
	if pond != null:
		for ind in pond.individuals:
			if ind.uid == uid: return ind
	return null

static func sell_fish(state: GameState, pond_id: String, uid: String) -> Dictionary:
	var pond := state.pond_by_id(pond_id)
	var ind := fish_by_id(state, pond_id, uid)
	if pond == null or ind == null:
		return {"ok": false, "message": "这条鱼已不在塘中"}
	if bool(PondTypeCodex.get_def(pond.type_id).get("display", false)):
		return {"ok": false, "message": "展示塘中的鱼不可出售"}
	if ind.wild_acclimation_hours > 0.0:
		return {"ok": false, "message": "野生鱼适应中，还需 %.1f 小时" % ind.wild_acclimation_hours}
	var price := GameState.sell_price(ind)
	if not is_finite(price) or price < 0.0:
		return {"ok": false, "message": "售价不可用"}
	state.record_codex(ind)
	pond.individuals.erase(ind)
	state.add_gold(price)
	return {"ok": true, "message": "已出售，获得 %.1f 金币" % price, "price": price, "uid": uid}


# ------------------------------------------------------------ 到访（05 §5.5）

## 挽留到访鱼：小额金币（数值住 economy.visit）→ 入塘带适应期（04 §9）→ 图鉴收录。
## 金币不足 / 容量不足都拒绝且不动待处理位、不扣款——鱼继续留着，玩家可先腾位。
static func retain_visit(state: GameState, pond_id: String) -> Dictionary:
	var pond := state.pond_by_id(pond_id)
	if pond == null:
		return {"ok": false, "message": "池塘不存在"}
	var visit: Dictionary = pond.pending_visit
	if visit.is_empty():
		return {"ok": false, "message": "没有待处理的到访"}
	var snap: Variant = visit.get("individual", null)
	if not VisitPoolCodex.has(str(visit.get("pool_id", ""))) or typeof(snap) != TYPE_DICTIONARY:
		return {"ok": false, "message": "到访记录已失效"}
	var ind := Individual.from_dict(snap as Dictionary)
	if not ind.is_valid():
		return {"ok": false, "message": "到访记录已失效"}
	var cost := Economy.val("visit", "retain_cost", 0.0)
	if state.gold < cost:
		return {"ok": false, "message": "金币不足"}
	if pond.free_capacity() <= 0:
		return {"ok": false, "message": "容量不足，先腾出位置"}
	if not pond.add_individual(ind):
		return {"ok": false, "message": "未能入塘，未扣金币"}
	state.spend(cost)
	ind.wild_acclimation_hours = Economy.val("wild_acclimation", "sell_unlock_hours", 48.0)
	state.record_codex(ind)
	pond.pending_visit = {}
	return {"ok": true, "message": "已挽留入塘", "uid": ind.uid, "cost": cost}


# ------------------------------------------------------------ 个体转移（01 §6.2 拍板 2026-10-02）

## 个体转移事务：生产塘间活水转移（捕食"分塘"反制 + 展示塘入册 v3 的共用前置）。
## 校验链先全过再动手（先校验后变更）：源/目标存在、uid 在源塘、同塘拒绝、
## 目标容量、展示塘拒普通转入、目标塘 species_whitelist（空清单 = 不限）。
## 同一个体实例搬家（uid 不变）；wild_acclimation_hours 不重置（01 §9：跨塘转移不重置）。
static func move_individual(state: GameState, from_pond_id: String, individual_uid: String, to_pond_id: String) -> Dictionary:
	var source := state.pond_by_id(from_pond_id)
	if source == null:
		return {"ok": false, "message": "源塘不存在"}
	var target := state.pond_by_id(to_pond_id)
	if target == null:
		return {"ok": false, "message": "目标塘不存在"}
	if from_pond_id == to_pond_id:
		return {"ok": false, "message": "鱼已经在这口塘里了"}
	var ind := fish_by_id(state, from_pond_id, individual_uid)
	if ind == null:
		return {"ok": false, "message": "这条鱼已不在塘中"}
	if bool(PondTypeCodex.get_def(target.type_id).get("display", false)):
		# 展示塘不走普通转移，入册走 retire_to_display（docs/36 §4）
		return {"ok": false, "message": "展示塘不接受普通转入，请在鱼塘管理里使用「入册」"}
	var habitat_reject := habitat_rejection(target, ind.species_id)
	if not habitat_reject.is_empty():
		return {"ok": false, "message": habitat_reject}
	if not target.can_accept(1):
		return {"ok": false, "message": "目标塘已满，请先腾出位置"}
	source.individuals.erase(ind)
	target.individuals.append(ind)
	return {"ok": true, "message": "已转移到新塘，适应期不变", "uid": ind.uid,
		"from_pond_id": from_pond_id, "to_pond_id": to_pond_id}


# ------------------------------------------------------------ 展示塘入册/撤回（05 §7，docs/36 §4）

## 入册 = 退休：从自家普通塘选成年鱼移入展示塘（荣誉塘只收成品）。
## 退休语义由「所在塘是 display 类型」推导，不落档（docs/36 §3）；
## 收录与展示分离：入册不写不动图鉴（收录早已自动落账）。
static func retire_to_display(state: GameState, source_pond_id: String, individual_uid: String, display_pond_id: String) -> Dictionary:
	var source := state.pond_by_id(source_pond_id)
	if source == null:
		return {"ok": false, "message": "源塘不存在"}
	if bool(PondTypeCodex.get_def(source.type_id).get("display", false)):
		return {"ok": false, "message": "该塘已是展示塘"}
	var target := state.pond_by_id(display_pond_id)
	if target == null:
		return {"ok": false, "message": "没有这口塘"}
	if not bool(PondTypeCodex.get_def(target.type_id).get("display", false)):
		return {"ok": false, "message": "目标不是展示塘"}
	var ind := fish_by_id(state, source_pond_id, individual_uid)
	if ind == null:
		return {"ok": false, "message": "这条鱼已不在塘中"}
	if ind.stage() != "adult":
		return {"ok": false, "message": "荣誉塘只收成年鱼"}
	# 陈列判定（05 §3.1）：物种 habitats ∩ display_for 非空，且物种水层受本馆支持
	var pt := PondTypeCodex.get_def(target.type_id)
	var habitats: Array = SpeciesCodex.get_def(ind.species_id).get("habitats", [])
	var overlap := false
	for hall_id in pt.get("display_for", []):
		if habitats.has(str(hall_id)):
			overlap = true
			break
	if not overlap or not (pt.get("layers", []) as Array).has(str(SpeciesCodex.get_def(ind.species_id).get("layer", ""))):
		return {"ok": false, "message": "这个馆不陈列这个物种"}
	var whitelist: Array = pt.get("species_whitelist", [])
	if not whitelist.is_empty() and not whitelist.has(ind.species_id):
		return {"ok": false, "message": "该塘不适合饲养这个物种"}
	if not target.can_accept(1):
		return {"ok": false, "message": "展示塘鱼位已满"}
	source.individuals.erase(ind)
	target.individuals.append(ind)
	return {"ok": true, "message": "已入册荣誉堂，从此颐养天年", "uid": ind.uid,
		"from_pond_id": source_pond_id, "to_pond_id": display_pond_id}


## 撤回：从展示塘取回，回指定的普通塘 → 解除退休 → 恢复正常生长。
## 收录保留（撤回不撤销，05 §7 收录与展示分离）。
static func recall_from_display(state: GameState, display_pond_id: String, individual_uid: String, target_pond_id: String) -> Dictionary:
	var source := state.pond_by_id(display_pond_id)
	if source == null:
		return {"ok": false, "message": "没有这口塘"}
	if not bool(PondTypeCodex.get_def(source.type_id).get("display", false)):
		return {"ok": false, "message": "该塘不是展示塘"}
	var target := state.pond_by_id(target_pond_id)
	if target == null:
		return {"ok": false, "message": "目标塘不存在"}
	if bool(PondTypeCodex.get_def(target.type_id).get("display", false)):
		return {"ok": false, "message": "撤回要回到普通塘"}
	var ind := fish_by_id(state, display_pond_id, individual_uid)
	if ind == null:
		return {"ok": false, "message": "这条鱼已不在塘中"}
	var whitelist: Array = PondTypeCodex.get_def(target.type_id).get("species_whitelist", [])
	if not whitelist.is_empty() and not whitelist.has(ind.species_id):
		return {"ok": false, "message": "该塘不适合饲养这个物种"}
	if not target.can_accept(1):
		return {"ok": false, "message": "普通塘已满，请先腾出位置"}
	source.individuals.erase(ind)
	target.individuals.append(ind)
	return {"ok": true, "message": "已撤回，恢复正常生长", "uid": ind.uid,
		"from_pond_id": display_pond_id, "to_pond_id": target_pond_id}


# ------------------------------------------------------------ 塘位/购置/销毁（05 §4/§4.5）

## 坑位空闲 = 无实例占用（占位关系由实例 slot_id 推导，不单独存映射）。
static func slot_free(state: GameState, slot_id: String) -> bool:
	for pond in state.ponds:
		if pond.slot_id == slot_id:
			return false
	return true


## 购置塘 = 新建实例占一个已解锁空闲坑（05 §4）。任意坑放任意类型；
## 类型开放性由 progress_unlocked 判定（start 恒开；progress 达门槛开；其余关）。
static func buy_pond(state: GameState, type_id: String, slot_id: String = "") -> Dictionary:
	var pt := PondTypeCodex.get_def(type_id)
	if pt.is_empty():
		return {"ok": false, "message": "未知塘类型"}
	if not PondTypeCodex.generation_valid(type_id):
		return {"ok":false,"message":"该塘类型的生成规则不可用"}
	if not progress_unlocked(state, pt):
		return {"ok": false, "message": "该塘类型尚未解锁"}
	var target := ""
	if not slot_id.is_empty():
		if not state.unlocked_slots.has(slot_id):
			return {"ok": false, "message": "该塘位尚未解锁"}
		if not slot_free(state,slot_id):
			return {"ok":false,"message":"该塘位已建造池塘，请先销毁原池塘再改建"}
		target = slot_id
	else:
		for sid in state.unlocked_slots:
			if slot_free(state, str(sid)):
				target = str(sid)
				break
	if target.is_empty():
		return {"ok": false, "message": "没有空闲塘位，先解锁新坑位或销毁旧塘"}
	var price := float(pt.get("purchase", {}).get("price", -1.0))
	if not is_finite(price) or price < 0.0:
		return {"ok": false, "message": "塘价不可用"}
	if state.gold < price:
		return {"ok": false, "message": "金币不足"}
	var pond := Pond.new()
	pond.id = "pond_" + target  # 坑位 id 唯一且坑不销毁 → 实例 id 唯一
	pond.type_id = type_id
	pond.landscape_version=int(PondTypeCodex.generation(type_id).version)
	pond.slot_id = target
	var scenery_rng := RandomNumberGenerator.new()
	scenery_rng.randomize()
	pond.landscape_seed = scenery_rng.randi_range(1,0x7ffffffe)
	var existing_seeds: Array = []
	for existing in state.ponds: existing_seeds.append(existing.ensure_landscape_seed())
	while existing_seeds.has(pond.landscape_seed): pond.landscape_seed = scenery_rng.randi_range(1,0x7ffffffe)
	state.ponds.append(pond)
	state.gold -= price
	return {"ok": true, "message": "已购置", "pond_id": pond.id, "slot_id": target, "price": price}


## 类型开放性判定（docs/23 §3 progress 语义，2026-10-02 拍板）。
## unlock = {type: "start"} 恒开；{type: "progress", metric: ..., threshold: n} 达门槛开；
## metric 枚举外的值、负/缺 threshold 一律 false（fail closed）。
static func progress_unlocked(state: GameState, pt: Dictionary) -> bool:
	var u: Dictionary = pt.get("unlock", {})
	match str(u.get("type", "")):
		"start":
			return true
		"progress":
			var threshold := int(u.get("threshold", -1))
			if threshold < 0:
				return false
			match str(u.get("metric", "")):
				"codex_species":
					return state.codex_species.size() >= threshold
				_:
					return false
		_:
			return false


## 进度条件的玩家可读文案；空串 = 非进度型，UI 不展示。
static func progress_requirement_text(pt: Dictionary, state: GameState = null) -> String:
	var u: Dictionary = pt.get("unlock", {})
	if str(u.get("type", "")) != "progress":
		return ""
	match str(u.get("metric", "")):
		"codex_species":
			var threshold := int(u.get("threshold",0))
			if state != null: return "图鉴收录 %d/%d 种" % [state.codex_species.size(),threshold]
			return "图鉴收录 %d 种" % threshold
	return ""


## 解锁新坑位 = 第二条金币消耗线（05 §4.5）。start 坑天然开放，不可重复解锁。
static func unlock_pond_slot(state: GameState, slot_id: String) -> Dictionary:
	var def := PondSlotCodex.get_def(slot_id)
	if def.is_empty():
		return {"ok": false, "message": "未知塘位"}
	if state.unlocked_slots.has(slot_id) or str(def.get("unlock", {}).get("type", "")) == "start":
		return {"ok": false, "message": "该塘位已开放"}
	var price := float(def.get("unlock", {}).get("price", -1.0))
	if not is_finite(price) or price < 0.0:
		return {"ok": false, "message": "塘位价格不可用"}
	if state.gold < price:
		return {"ok": false, "message": "金币不足"}
	state.spend(price)
	state.unlocked_slots.append(slot_id)
	return {"ok": true, "message": "新塘位已开放", "slot_id": slot_id, "price": price}


## 销毁 = 释放坑位改建，不可恢复、不返金币（05 §4.5，与退售严格区分——退售不存在）。
## 非空拒绝（不允许销毁活物）：鱼 / 待产 / 待处理到访 / 装饰任一在塘即拒。
## 只删实例：图鉴、成就、类型解锁不回滚——"养出过双尾锦鲤"的事实不随塘消失。
static func destroy_pond(state: GameState, pond_id: String) -> Dictionary:
	var pond := state.pond_by_id(pond_id)
	if pond == null:
		return {"ok": false, "message": "池塘不存在"}
	var reasons: Array = []
	if not pond.individuals.is_empty(): reasons.append("塘内还有鱼")
	if pond.pending_spawn > 0 or not pond.pending_broods.is_empty(): reasons.append("还有待产鱼苗")
	if not pond.pending_visit.is_empty(): reasons.append("还有待处理到访")
	if not pond.decorations.is_empty(): reasons.append("还有装饰未收回")
	if not reasons.is_empty():
		return {"ok": false, "message": "先清空后再销毁：" + "、".join(reasons)}
	state.ponds.erase(pond)
	return {"ok": true, "message": "已销毁，坑位已释放（不返还金币）"}
