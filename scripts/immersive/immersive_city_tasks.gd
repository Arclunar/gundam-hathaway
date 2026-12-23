extends RefCounted
## 12-22 user: a run needs many tasks. The pool of city story tasks and the order of one run; immersive_city_story.gd
## sets them up, marks their place and checks them. Districts: 0 port, 1 beach, 2 CBD, 3 old town, 4 TV tower hill.
## kinds: destroy (need buildings), count (any need buildings of the district), hold (stay hold_left s), land (set
## down there), route (fly over the stops), supply (hold at a submarine, refills), squad, choice (fly to one of two
## places, immersive_city_novel.gd). `thread`: belongs to that thread of the novel.
const PREMISE := {
	"聋哑": {"kind": "destroy", "district": 4, "models": ["television_tower"], "mark": "通讯中枢", "text": "摧毁电视塔山的联邦通讯中枢（电视塔）"},
	"救出": {"kind": "hold", "district": 3, "max_h": 70.0, "hold_left": 40.0, "mark": "收容所", "text": "到达旧城收容所上空，停留 40 秒掩护同志撤出",
		"arrive": ["收容所的门开了。人影从里面跑出来，往港口的方向去。", "下面有人在挥手。是我们的人。"]},
	"佯动": {"kind": "count", "district": 2, "need": 5, "mark": "中央商务区", "text": "在中央商务区制造足够大的动静（摧毁 5 栋建筑）"},
	"清算": {"kind": "destroy", "district": 1, "models": ["hotel_building"], "mark": "曼哈特分部", "text": "摧毁海滨大道上的曼哈特（人狩）分部"},
	"破坏": {"kind": "destroy", "district": 0, "mark": "米诺夫斯基雷达", "text": "摧毁港区仓库顶上的米诺夫斯基雷达"},
	"": {"kind": "count", "district": 0, "need": 3, "mark": "港区", "text": "让港区的镇压部队无法出港（摧毁港区 3 栋设施）"}}

const SIDE := [
	{"kind": "destroy", "thread": "auditor", "district": 0, "need": 2, "mark": "安纳海姆仓库", "text": "摧毁港区的 2 座安纳海姆仓库",
		"say": ["港区有两座仓库，租约上写的是安纳海姆。里面的零件，联邦和我们都用得上。"], "end": ["烧起来的零件里，有几块和柯西用的是同一个型号。"]},
	{"kind": "destroy", "district": 0, "need": 3, "mark": "弹药库", "text": "摧毁港区的 3 座弹药库",
		"say": ["情报更新：昨晚卸下的弹药还没来得及运走。三座仓库，都在港区。"], "end": ["殉爆的火光照亮了整个港口。", "弹药库没了。至少今晚，它们打不到任何人。"]},
	{"kind": "destroy", "district": 2, "models": ["glass_skyscraper_tower", "modern_office_skyscraper"], "mark": "行政大楼", "text": "摧毁中央商务区的联邦行政大楼",
		"say": ["签发强制移民令的那栋楼就在中央商务区。这个时间，里面没有人。"], "end": ["那些写着名字的文件，和大楼一起烧掉了。"]},
	{"kind": "destroy", "district": 3, "need": 2, "max_h": 90.0, "mark": "监听站", "text": "摧毁旧城住宅区的 2 处监听站",
		"say": ["联邦把监听站藏在民宅里。周围都是人，下手要准。"], "end": ["旧城的电话线终于安静了。"]},
	{"kind": "destroy", "district": 4, "need": 2, "models": ["small_apartment_building", "modern_apartment_building"], "mark": "防空指挥所", "text": "摧毁电视塔山下的 2 处防空指挥所",
		"say": ["山脚下有两处防空指挥所。医院就在旁边，别打偏。"], "end": ["指挥所哑了。联邦的反应会慢下来一点。"]},
	{"kind": "destroy", "district": 1, "need": 2, "models": ["hotel_building", "modern_apartment_building", "stucco_apartment_building"], "mark": "军官宿舍", "text": "摧毁海滨大道上的 2 处联邦军官宿舍",
		"say": ["海滨大道的两栋楼被联邦征用了。看得见海的房间，住着签命令的人。"], "end": ["海滨的霓虹灭了一截。"]},
	{"kind": "destroy", "district": -1, "need": 4, "max_h": 120.0, "mark": "雷达中继站", "text": "摧毁散布全城的 4 座雷达中继站",
		"say": ["中继站还在把你的位置报给每一架古斯塔夫。一共四座，分散在全城。"], "end": ["联邦的雷达网破了一个大洞。"]},
	{"kind": "count", "district": 0, "need": 4, "mark": "港区", "text": "瘫痪港区（再摧毁 4 栋设施）",
		"say": ["新的登陆舰天亮就到。别给它们留能靠岸的地方。"], "end": ["港口短时间内用不了了。"]},
	{"kind": "count", "district": 2, "need": 4, "mark": "中央商务区", "text": "把守军引向中央商务区（再摧毁 4 栋建筑）",
		"say": ["地面小组需要时间。把所有人的眼睛都引到商务区来。"], "end": ["整座城都在看着你。地面小组已经过了封锁线。"]},
	{"kind": "hold", "thread": "hunter", "district": 3, "max_h": 70.0, "hold_left": 35.0, "mark": "疏散点", "text": "在旧城疏散点上空停留 35 秒，掩护居民撤离",
		"say": ["曼哈特的车队正在开进旧城。有人在往外跑，替他们挡一会儿。"], "arrive": ["巷子里全是人。有个孩子抬头看着你。", "车队停下了。没人敢在柯西脚下抓人。"], "end": ["最后一辆卡车开出了旧城。"]},
	{"kind": "hold", "thread": "captain", "district": 0, "hold_left": 40.0, "mark": "货船", "text": "在港区上空停留 40 秒，掩护货船离港",
		"say": ["港里有一艘货船是我们的。它需要四十秒解开缆绳。"], "arrive": ["缆绳松开了。货船关着灯，慢慢离开码头。"], "end": ["货船混进了夜色里。船上有六十个没有居住许可的人。"]},
	{"kind": "hold", "thread": "clerk", "district": 2, "hold_left": 30.0, "mark": "信号源", "text": "在中央商务区上空停留 30 秒，截收联邦通讯",
		"say": ["商务区有一条没加密的线路。靠近它，听三十秒。"], "arrive": ["接收开始。杂音里有人在念名单。"], "end": ["录下来了。明天，全世界都会听到这份名单。"]},
	{"kind": "hold", "thread": "doctor", "district": 4, "models": ["hospital_building"], "hold_left": 30.0, "mark": "医院", "text": "在电视塔山上空停留 30 秒，掩护伤员转移",
		"say": ["医院里有我们的伤员。联邦知道了，正在往那边赶。"], "arrive": ["救护车没有开灯，一辆接一辆地下山。"], "end": ["伤员都上了车。医生没有问他们的名字。"]},
	{"kind": "land", "district": 1, "hold_left": 8.0, "mark": "海滩接应点", "text": "在海滩降落并停留 8 秒，接应地面小组",
		"say": ["地面小组在海滩上等你。慢慢降下去，松开推力站稳。"], "arrive": ["沙子在脚下陷下去。几个人影从救生塔后面跑了过来。"], "end": ["人都上来了。可以走了。"]},
	{"kind": "route", "district": 3, "stops": [1, 3, 4, 2], "mark": "侦察点", "text": "低空侦察 4 个街区，确认联邦布防",
		"say": ["地图已经过时了。把四个街区重新飞一遍，拍下他们的布防。"], "end": ["照片传回去了。联邦的兵力比上个月多了一倍。"]},
	{"kind": "route", "thread": "girl", "district": 2, "stops": [0, 2, 3, 1], "mark": "传单投放点", "text": "飞越 4 个街区，投下马夫提的声明",
		"say": ["今晚不只有炮火。把这份声明送到每一条街上。"], "end": ["纸片混着雨落下去。总会有人捡起来看的。"]}]

const SUPPLY := {"kind": "supply", "district": -1, "hold_left": 6.0, "mark": "补给潜艇", "text": "与近海的潜艇会合，停留 6 秒完成补给",
	"say": ["潜艇上浮了。回到海上，补充弹药。", "近海有一点绿光在闪。是我们的潜艇。"], "arrive": ["对接完成。弹药正在装填。"], "end": ["潜艇的灯闪了两下，又暗了下去。"]}
const SQUAD := {"kind": "squad", "district": -1, "mark": "", "text": "歼灭出击的古斯塔夫中队",
	"say": ["躲不开了。先把这个中队打掉。", "他们咬得太紧。只能正面解决。"], "end": ["天空空了一会儿。只是一会儿。"]}
## premise, 2 sides, TRUST (3), side, supply, squad, SAVE (7), 2 sides, supply, side, EVIDENCE (12), squad; then the way
## out. The threads' own tasks come before SAVE. immersive_city_novel gates its chapters by these indices.
static func chain(rng: RandomNumberGenerator, premise: String, threads: Array) -> Array:
	var own := SIDE.filter(func(t): return t.get("thread", "") in threads)
	var pool := SIDE.filter(func(t): return t.get("thread", "") not in threads and t.get("thread", "") != "auditor")
	for list in [own, pool]: # story rng (Array.shuffle uses the global one)
		for i in list.size():
			var j := rng.randi_range(i, list.size() - 1)
			var t = list[i]; list[i] = list[j]; list[j] = t
	return [PREMISE.get(premise, PREMISE[""]), own[0], own[1], _choice("trust"), own[2], SUPPLY, SQUAD, _choice("save"),
		pool[0], pool[1], SUPPLY, pool[2], _choice("evidence"), SQUAD]

static func _choice(id: String) -> Dictionary: return {"kind": "choice", "id": id, "district": -1, "text": "抉择"}
