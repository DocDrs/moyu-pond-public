## 全项目枚举的唯一住处（00 契约第 6 条：清单 vs 枚举严格分开）。
##
## 枚举扩值 = 结构变更，走 docs/07 §5 通道；
## 清单条目随便加，不在这里。
class_name MpEnums
extends RefCounted


## 水层（01 §4）。**禁把层当有序索引**——顺序只对 view 的绘制映射有意义。
const LAYERS := ["surface", "mid", "bottom"]

## 食性（01 §2）。
const DIETS := ["herbivore", "omnivore", "carnivore", "detritivore"]

## 活动时段（01 §3 activity）。
const ACTIVITY := ["diurnal", "nocturnal"]

## 装饰摆放区（05 §5 zone）。
const ZONES := ["shore", "water"]

## 座的渲染类别（02 §4）——决定渲染通道，与 mutation_domain 刻意分离。
const CATEGORIES := ["color", "morph", "build"]

## 个体成长阶段（01 §7）。
const STAGES := ["fry", "juvenile", "adult"]

## 稀有档（池条目 rarity_tier，04 §3 / docs/17 §2）。
## 图鉴"稀有首见"按此分档；扩值 = 结构变更，走 docs/07 §5 通道。
const RARITY_TIERS := ["common", "rare"]
