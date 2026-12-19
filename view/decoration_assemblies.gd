class_name DecorationAssemblies
extends RefCounted

## Compositions reuse the same independently drawn stems, plumes, pads,
## flowers, culms and rocks. An instance stores its choice; frames never roll it.
const FAMILIES := {
	"reed_bundle": [
		{"name":"疏立穗", "stems":3,"plumes":3,"lean":0.0,"height":Vector2(35,51),"spread":12.0,"plume_size":Vector2(22,29),"leaves":3},
		{"name":"偏风丛", "stems":5,"plumes":4,"lean":-17.0,"height":Vector2(29,46),"spread":10.0,"plume_size":Vector2(20,28),"leaves":4},
		{"name":"高低密丛", "stems":6,"plumes":4,"lean":8.0,"height":Vector2(24,49),"spread":18.0,"plume_size":Vector2(16,24),"leaves":6},
		{"name":"幼叶边丛", "stems":4,"plumes":1,"lean":12.0,"height":Vector2(18,32),"spread":17.0,"plume_size":Vector2(16,22),"leaves":9},
		{"name":"单穗细茎", "stems":1,"plumes":1,"lean":-7.0,"height":Vector2(44,52),"spread":8.0,"plume_size":Vector2(26,32),"leaves":2},
		{"name":"双穗相倚", "stems":2,"plumes":2,"lean":9.0,"height":Vector2(39,53),"spread":10.0,"plume_size":Vector2(25,31),"leaves":3},
		{"name":"横展浅丛", "stems":5,"plumes":3,"lean":-21.0,"height":Vector2(18,34),"spread":22.0,"plume_size":Vector2(19,26),"leaves":5},
		{"name":"幼茎无穗", "stems":6,"plumes":0,"lean":-6.0,"height":Vector2(16,29),"spread":16.0,"plume_size":Vector2(16,20),"leaves":8},
		{"name":"窄直高丛", "stems":5,"plumes":5,"lean":2.0,"height":Vector2(40,54),"spread":7.0,"plume_size":Vector2(18,23),"leaves":2},
		{"name":"八茎疏穗", "stems":8,"plumes":3,"lean":5.0,"height":Vector2(22,45),"spread":23.0,"plume_size":Vector2(21,27),"leaves":4},
		{"name":"弯垂长穗", "stems":3,"plumes":3,"lean":19.0,"height":Vector2(32,46),"spread":12.0,"plume_size":Vector2(29,34),"leaves":3},
		{"name":"矮密细穗", "stems":7,"plumes":5,"lean":-4.0,"height":Vector2(19,31),"spread":18.0,"plume_size":Vector2(14,19),"leaves":5},
		{"name":"散根三穗", "stems":4,"plumes":3,"lean":-10.0,"height":Vector2(30,49),"spread":27.0,"plume_size":Vector2(19,24),"leaves":2},
		{"name":"新老混丛", "stems":7,"plumes":2,"lean":12.0,"height":Vector2(17,51),"spread":21.0,"plume_size":Vector2(23,29),"leaves":7},
		{"name":"疏叶四穗", "stems":4,"plumes":4,"lean":-14.0,"height":Vector2(38,50),"spread":16.0,"plume_size":Vector2(17,23),"leaves":1},
		{"name":"低叶孤穗", "stems":3,"plumes":1,"lean":3.0,"height":Vector2(20,44),"spread":20.0,"plume_size":Vector2(27,33),"leaves":10}
	],
	"bamboo_fence": [
		{"name":"疏叶短篱", "posts":3,"span":48.0,"shoots":1,"height":25.0,"rail_curve":-1.0,"gap":false},
		{"name":"高低长篱", "posts":5,"span":76.0,"shoots":3,"height":29.0,"rail_curve":2.5,"gap":false},
		{"name":"密竿弧篱", "posts":6,"span":70.0,"shoots":2,"height":24.0,"rail_curve":-4.0,"gap":false},
		{"name":"错落断篱", "posts":4,"span":66.0,"shoots":2,"height":32.0,"rail_curve":3.0,"gap":true},
		{"name":"两竿小篱", "posts":2,"span":32.0,"shoots":1,"height":23.0,"rail_curve":0.0,"gap":false},
		{"name":"无叶旧篱", "posts":4,"span":59.0,"shoots":0,"height":22.0,"rail_curve":-2.0,"gap":false},
		{"name":"高竿疏枝", "posts":3,"span":55.0,"shoots":2,"height":38.0,"rail_curve":1.5,"gap":false},
		{"name":"低矮密栏", "posts":7,"span":78.0,"shoots":1,"height":19.0,"rail_curve":-1.0,"gap":false},
		{"name":"双枝断栏", "posts":5,"span":74.0,"shoots":2,"height":25.0,"rail_curve":-3.0,"gap":true},
		{"name":"窄竿高篱", "posts":5,"span":47.0,"shoots":1,"height":35.0,"rail_curve":2.0,"gap":false},
		{"name":"四梢长篱", "posts":6,"span":82.0,"shoots":4,"height":28.0,"rail_curve":4.0,"gap":false},
		{"name":"短段断篱", "posts":3,"span":45.0,"shoots":1,"height":28.0,"rail_curve":1.0,"gap":true},
		{"name":"斜弧竹栏", "posts":4,"span":68.0,"shoots":3,"height":26.0,"rail_curve":-6.0,"gap":false},
		{"name":"清疏双梢", "posts":3,"span":67.0,"shoots":2,"height":31.0,"rail_curve":3.5,"gap":false},
		{"name":"六竿断栏", "posts":6,"span":76.0,"shoots":3,"height":23.0,"rail_curve":2.0,"gap":true},
		{"name":"旧竹矮栏", "posts":5,"span":64.0,"shoots":0,"height":18.0,"rail_curve":-4.0,"gap":false}
	],
	"lotus": [
		{"name":"单叶一花", "pads":[[Vector2(-4,0),19.0,0]],"flowers":[[Vector2(6,-8),1.0,false]]},
		{"name":"双叶花苞", "pads":[[Vector2(-13,-3),17.0,0],[Vector2(15,7),13.0,1]],"flowers":[[Vector2(3,-11),0.9,false],[Vector2(24,-1),0.65,true]]},
		{"name":"疏展莲簇", "pads":[[Vector2(-23,2),13.0,1],[Vector2(1,-3),19.0,0],[Vector2(26,9),11.0,2]],"flowers":[[Vector2(13,-9),0.85,false]]},
		{"name":"幼叶双花", "pads":[[Vector2(-15,5),14.0,2],[Vector2(9,-4),14.0,1],[Vector2(22,13),8.0,2]],"flowers":[[Vector2(-15,-8),0.72,false],[Vector2(21,-12),0.55,false]]},
		{"name":"大叶孤苞", "pads":[[Vector2(0,2),23.0,0]],"flowers":[[Vector2(14,-8),0.9,true]]},
		{"name":"三叶未花", "pads":[[Vector2(-17,3),14.0,1],[Vector2(5,-5),18.0,0],[Vector2(24,10),9.0,2]],"flowers":[]},
		{"name":"横连双叶", "pads":[[Vector2(-17,0),16.0,0],[Vector2(18,0),17.0,1]],"flowers":[[Vector2(-2,-12),0.8,false]]},
		{"name":"紧簇四叶", "pads":[[Vector2(-13,-8),13.0,0],[Vector2(10,-8),12.0,1],[Vector2(-8,12),12.0,2],[Vector2(16,12),10.0,1]],"flowers":[[Vector2(2,0),0.95,false]]},
		{"name":"双花对叶", "pads":[[Vector2(-16,3),17.0,0],[Vector2(17,5),16.0,0]],"flowers":[[Vector2(-14,-11),0.9,false],[Vector2(21,-10),0.75,false]]},
		{"name":"小叶新苞", "pads":[[Vector2(-8,4),11.0,2],[Vector2(14,9),8.0,1]],"flowers":[[Vector2(3,-7),0.7,true]]},
		{"name":"偏侧大花", "pads":[[Vector2(-11,4),21.0,1],[Vector2(16,8),9.0,2]],"flowers":[[Vector2(15,-8),1.2,false]]},
		{"name":"疏叶双苞", "pads":[[Vector2(-21,7),12.0,2],[Vector2(3,2),16.0,1],[Vector2(25,-1),10.0,2]],"flowers":[[Vector2(-12,-10),0.7,true],[Vector2(19,-12),0.65,true]]},
		{"name":"四叶疏展", "pads":[[Vector2(-28,4),9.0,2],[Vector2(-9,-4),15.0,0],[Vector2(16,2),13.0,1],[Vector2(27,18),8.0,2]],"flowers":[[Vector2(7,-12),0.75,false]]},
		{"name":"幼叶一花", "pads":[[Vector2(-10,1),10.0,2],[Vector2(10,9),11.0,2]],"flowers":[[Vector2(5,-5),0.7,false]]},
		{"name":"花苞相伴", "pads":[[Vector2(-16,6),18.0,0],[Vector2(11,-4),15.0,1],[Vector2(26,14),8.0,2]],"flowers":[[Vector2(-9,-8),0.8,false],[Vector2(22,-13),0.6,true]]},
		{"name":"双叶素簇", "pads":[[Vector2(-8,-3),20.0,0],[Vector2(19,11),13.0,1]],"flowers":[]}
	],
	"rockery": [
		{"name":"主石辅石", "rocks":[[Vector2(-9,-12),Vector2(20,24),0],[Vector2(17,0),Vector2(16,12),1],[Vector2(-27,3),Vector2(12,9),2]]},
		{"name":"低平叠石", "rocks":[[Vector2(-17,-1),Vector2(19,12),2],[Vector2(10,-6),Vector2(23,15),0],[Vector2(27,5),Vector2(10,7),1],[Vector2(-3,8),Vector2(12,5),1]]},
		{"name":"双峰石组", "rocks":[[Vector2(-16,-10),Vector2(15,21),1],[Vector2(11,-13),Vector2(16,24),0],[Vector2(-1,5),Vector2(18,8),2],[Vector2(29,6),Vector2(8,6),1]]},
		{"name":"碎石边簇", "rocks":[[Vector2(6,-8),Vector2(17,19),0],[Vector2(-19,0),Vector2(13,9),2],[Vector2(24,5),Vector2(12,8),1],[Vector2(-5,8),Vector2(9,6),1],[Vector2(-31,7),Vector2(6,4),0]]},
		{"name":"独石小伴", "rocks":[[Vector2(0,-10),Vector2(18,23),0],[Vector2(21,7),Vector2(7,5),2]]},
		{"name":"长卧一石", "rocks":[[Vector2(-2,-2),Vector2(29,13),1],[Vector2(-24,8),Vector2(8,5),2]]},
		{"name":"三石平列", "rocks":[[Vector2(-24,1),Vector2(12,12),2],[Vector2(0,-2),Vector2(14,14),0],[Vector2(25,3),Vector2(11,9),1]]},
		{"name":"高石窄座", "rocks":[[Vector2(2,-15),Vector2(12,27),0],[Vector2(-14,7),Vector2(10,7),2],[Vector2(18,7),Vector2(8,5),1]]},
		{"name":"阶梯叠石", "rocks":[[Vector2(-22,0),Vector2(12,10),1],[Vector2(-5,-9),Vector2(14,18),0],[Vector2(18,-16),Vector2(13,24),2],[Vector2(22,8),Vector2(11,5),1]]},
		{"name":"散石浅滩", "rocks":[[Vector2(-27,4),Vector2(8,6),0],[Vector2(-10,0),Vector2(11,8),1],[Vector2(14,5),Vector2(12,7),2],[Vector2(30,-3),Vector2(7,8),1]]},
		{"name":"中空双石", "rocks":[[Vector2(-22,-8),Vector2(12,18),0],[Vector2(20,-9),Vector2(13,19),2],[Vector2(-4,10),Vector2(9,4),1]]},
		{"name":"四石密叠", "rocks":[[Vector2(-12,-12),Vector2(13,20),0],[Vector2(12,-8),Vector2(15,17),1],[Vector2(-22,5),Vector2(13,8),2],[Vector2(8,8),Vector2(18,7),0]]},
		{"name":"右峰左阶", "rocks":[[Vector2(14,-15),Vector2(15,26),0],[Vector2(-10,-4),Vector2(16,14),1],[Vector2(-27,7),Vector2(9,5),2]]},
		{"name":"矮石碎缘", "rocks":[[Vector2(-4,0),Vector2(24,12),0],[Vector2(-27,8),Vector2(7,4),2],[Vector2(26,6),Vector2(9,6),1],[Vector2(9,13),Vector2(7,4),1]]},
		{"name":"窄双峰", "rocks":[[Vector2(-9,-12),Vector2(10,23),2],[Vector2(10,-17),Vector2(11,28),0],[Vector2(0,8),Vector2(17,7),1]]},
		{"name":"一高三低", "rocks":[[Vector2(-14,-14),Vector2(15,25),1],[Vector2(9,0),Vector2(14,12),0],[Vector2(28,8),Vector2(8,5),2],[Vector2(-29,7),Vector2(7,4),0]]}
	]
}

static func count(id: String) -> int:
	return FAMILIES.get(id,[]).size()

static func profile(id: String, variant: int) -> Dictionary:
	var family: Array = FAMILIES.get(id,[])
	return {} if family.is_empty() else family[posmod(variant,family.size())]

static func choice(id: String, pond_id: String, ordinal: int) -> int:
	var total := count(id)
	# Rotate through all compositions before repeating, even if random hashes
	# of adjacent instances happen to collide. Fine detail still has its own seed.
	return 0 if total==0 else posmod(hash("deco-assembly:"+pond_id+":"+id)+ordinal,total)
