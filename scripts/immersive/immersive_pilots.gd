extends RefCounted
## 12-22 user: every enemy pilot of the immersive city story has a life - generated from the story seed, UC0105.
## Mostly hidden: the narration only lets a detail slip now and then, the after-action report names the dead, and
## the full files go to user://immersive_logs/. The file also decides the pilot's combat style (STYLES).
## Setting notes kept consistent with the UC timeline: One Year War 0079, Gryps 0087, First Neo Zeon War 0088
## (Dakar occupied), Char's Counterattack 0093 (Fifth Luna dropped on Lhasa), 0105: Earth-residence permits,
## the Man Hunter round-ups of illegal residents, forced emigration to space, the Adelaide assembly, Mafty's
## assassinations of Federation officials, the Gustav as the Federation's new mass-produced suit.

const GIVEN := ["布鲁诺", "何塞", "拉蒙", "米格尔", "阿尔琼", "拉吉", "伊万", "德米特里", "健太", "翔", "浩然", "子轩", "马克",
	"丹尼尔", "托马斯", "卢卡斯", "埃米尔", "哈桑", "卡琳", "艾莉", "玛丽亚", "苏菲亚", "诺亚", "奥马尔", "安东", "塞缪尔",
	"罗德里戈", "曼努埃尔", "帕特里克", "莉娅", "艾达", "维克多", "胡安", "本", "达里乌斯", "雷娜"]
const FEMALE := ["卡琳", "艾莉", "玛丽亚", "苏菲亚", "莉娅", "艾达", "雷娜"]
const FAMILY := ["卡瓦略", "桑托斯", "雷耶斯", "门多萨", "夏尔马", "帕特尔", "彼得罗夫", "沃尔科夫", "田中", "高桥", "陈", "李", "王",
	"史密斯", "布朗", "穆勒", "施密特", "加西亚", "达席尔瓦", "奥康纳", "科瓦尔斯基", "伯格曼", "阿卜杜拉", "阿基诺", "巴蒂斯塔", "恩戈西"]
const EARTH := ["棉兰老岛 达沃", "吕宋岛 马尼拉", "澳大利亚 阿德莱德", "澳大利亚 达尔文", "日本 横滨", "香港", "新加坡", "印度 孟买",
	"巴西 圣保罗", "北美 西雅图", "德国 汉堡", "符拉迪沃斯托克", "开普敦", "达卡", "宿务"]
const SPACE := ["Side 1 的一座老殖民地", "月面都市 冯·布朗", "Side 4 的重建殖民地", "Side 2 的工业区块", "月面都市 格拉纳达附近的矿区"]
const CALLSIGN := ["渡鸦", "灰狼", "铁砧", "猎犬", "北极星", "牡蛎", "长弓", "火绒", "苍鹭", "墓碑", "风铃", "锚链", "雷蛇", "黑桃", "灯塔", "白獾"]
const SQUAD_NAME := ["卡龙", "阿刻戎", "佩利翁", "提丰", "斯库拉", "米诺斯", "厄瑞玻斯", "塔洛斯", "奥西里斯", "赫卡忒"]

## Why they wear the uniform: [text, tag]  tag drives the style and the narration
const WHY := [
	["殖民地出身。在联邦军服役满十年，就能给母亲换一张地球居住许可。他还差两年。", "permit"],
	["父亲是一年战争的老兵，家里每一代男人都穿过联邦的军装。他没想过别的路。", "duty"],
	["大学奖学金附带服役条款。签字那天，他以为自己永远不会真的上战场。", "student"],
	["0093年第五月神坠落时，他在拉萨的亲戚全死了。他恨一切往地球上扔东西的人。", "revenge"],
	["为了弟弟的医药费。MS驾驶员的津贴是步兵的三倍。", "money"],
	["在孤儿院长大。军队是第一个给他床位和名字之外东西的地方。", "orphan"],
	["想离开地球。听说优秀的驾驶员会被调往宇宙舰队，去看真正的星星。", "dream"],
	["在曼哈特（人狩）干过两年，抓过的人他已经数不清。后来申请调来开MS，他说那份工作让他睡不着。", "hunter"],
	["他的哥哥在马夫提对联邦高官的袭击中死于流弹。他报名参加了所有对马夫提的作战。", "revenge"],
	["家族在达沃经营渔业公司。联邦驻军带来了订单，也带来了他的征兵通知。", "local"],
	["招募官说这是在保卫地球。他到现在还相信这句话。", "duty"],
	["0088年新吉翁占领达卡时他十岁，躲在地下室里听了三天的爆炸声。从那时起他就想开MS。", "duty"]]
const FAMILY_LINES := ["妻子和三岁的女儿住在马尼拉的军属宿舍。", "母亲在冯·布朗的工厂上夜班，每周给他发一次语音。", "未婚妻在等他回去，婚礼定在下个月。",
	"没有家人。他每个月把一半津贴寄回孤儿院。", "有个双胞胎弟弟在另一个中队，两人约好一起退役。", "父亲在阿德莱德给一位议员当秘书，两人已经三年没说过话。",
	"妹妹在读医学院，学费是他付的。", "妻子刚刚拿到地球居住许可，为此他多签了四年。", "奶奶一个人住在宿务的老房子里，不肯搬走。", "儿子今年上小学，书包上缝着古斯塔夫的徽章。"]
const PAST := ["0096年参加过托林顿基地的防卫战。", "0099年在北非清剿吉翁残党，在沙漠里待了一年半。", "在达卡驻屯了三年，负责阿德莱德会议的外围警戒。",
	"这是他的第一次实战。", "曾在宇宙舰队服役，后来因为伤病调回地面。", "从杰刚换装古斯塔夫还不到两个月。", "教导队出身，带出过二十多个新兵。",
	"上个月的扫荡作战里，他的僚机被马夫提的梅萨打了下来。", "在模拟器里和佩涅罗佩的试飞数据交过手，一次都没赢过。"]
## [text, short tag used when he dies]
const ITEM := [["驾驶舱里贴着女儿的蜡笔画——一台歪歪扭扭的古斯塔夫。", "那张蜡笔画"], ["胸前挂着祖父的一年战争纪念章。", "那枚旧纪念章"],
	["仪表板上缠着母亲寄来的念珠。", "那串念珠"], ["手腕上的旧电子表停在0096年，他一直没去修。", "那块停走的表"],
	["口袋里有一包殖民地产的香烟，一根都没抽过。", "那包没拆的烟"], ["军牌链上串着未婚妻的一只耳环。", "那只耳环"],
	["座椅下面塞着一本翻烂了的诗集。", "那本诗集"], ["终端里存着一段录了一半、要寄给家人的视频信。", "那段没录完的视频信"],
	["头盔内侧写着一个日期，没人知道是什么日子。", "头盔里的那个日期"], ["驾驶舱里挂着一个手工做的小风铃。", "那个小风铃"]]
const VIEW := ["认为马夫提就是恐怖分子。杀人就是杀人，口号说得再好听也一样。", "私下觉得马夫提说的有一部分是对的，但他从来不说出口。",
	"不在乎政治。他只想活着回去。", "恨马夫提。它的每一次袭击都让地球上的人更难活下去。", "对人狩感到羞耻，但更怕失去这份工作。",
	"相信只要打赢这一仗，地球就会安静下来。", "觉得联邦和马夫提都疯了，可他只能选一边。"]
const HABIT := ["起飞前会把光束步枪的连接检查三遍。", "通讯里话最多，紧张时会哼一首殖民地的老歌。", "从不在出击前吃东西。",
	"总把僚机放在自己的左后方，说那是他父亲教的。", "击坠敌机后会默数三秒。", "会给自己的古斯塔夫起名字，这台叫「露西」。", "每次着陆都要摸一下驾驶舱的舱门。"]
const SECRET := ["他偷偷给一户非法居住者送过食物。", "他的体检报告里瞒下了一次夜盲症发作。", "他曾在一次人狩行动中放走过一个孩子。",
	"他已经递交了退役申请。今晚本该是他最后一次出击。", "他不知道妻子已经怀孕了。", "他的私人终端里存着马夫提的全部声明录音。",
	"他欠了赌债，债主是驻地的补给军官。", "他其实很怕夜间飞行。"]

## Combat styles: BanditAI knobs (see immersive_city_story.apply_style)
const STYLES := {
	"leader": "队长型：稳、准，压着节奏打",
	"marksman": "狙击型：远距离开火，不轻易靠近",
	"brawler": "突击型：贴脸缠斗，敢拼刀",
	"cautious": "谨慎型：一被锁定就规避，拉开距离",
	"rookie": "新兵：瞄准差，挨打就慌",
	"hunter": "猎手型：从高处和侧面切入"}

## Pick from a pool without repeating inside this garrison until the pool is used up.
static func _pick(rng: RandomNumberGenerator, pool: Array, key: String, used: Dictionary, allow := Callable()):
	var taken: Dictionary = used.get(key, {})
	var free: Array = []
	for i in pool.size():
		if not taken.has(i) and (not allow.is_valid() or allow.call(pool[i])): free.append(i)
	if free.is_empty():
		taken.clear()
		for i in pool.size():
			if not allow.is_valid() or allow.call(pool[i]): free.append(i)
	var i: int = free[rng.randi() % free.size()]
	taken[i] = true
	used[key] = taken
	return pool[i]

static func _fits(past: String, age: int) -> bool:
	if past.contains("第一次实战"): return false
	if past.contains("0096年"): return age >= 28
	if past.contains("0099年"): return age >= 25
	if past.contains("宇宙舰队") or past.contains("驻屯了三年"): return age >= 25
	if past.contains("教导队"): return age >= 31
	return true

static func make(rng: RandomNumberGenerator, leader: bool, used: Dictionary) -> Dictionary:
	var name := ""
	var given := ""
	for k in 30:
		given = GIVEN[rng.randi() % GIVEN.size()]
		name = "%s·%s" % [given, FAMILY[rng.randi() % FAMILY.size()]]
		if not used.has(name): break
	used[name] = true
	var female := given in FEMALE
	var why: Array = _pick(rng, WHY, "why", used)
	# keep the file consistent: colony-born for the residence permit, Davao for the fishing family, no family for the orphan
	var colony: bool = why[1] == "permit" or (why[1] not in ["local"] and rng.randf() < 0.25)
	var origin: String = "棉兰老岛 达沃" if why[1] == "local" else (_pick(rng, SPACE, "space", used) if colony else _pick(rng, EARTH, "earth", used))
	# age first, then only the history that fits it (UC0105: 0096 needs >= 28, 0099 >= 25 ...)
	var first: bool = not leader and rng.randf() < 0.18
	var age: int = rng.randi_range(19, 23) if first else rng.randi_range(24, 44)
	if leader: age = rng.randi_range(31, 44)
	if (why[0] as String).contains("0088年"): # "ten years old in 0088"
		age = 27
		first = false
	var family: String
	if why[1] == "orphan": family = FAMILY_LINES[3]
	else: family = _pick(rng, FAMILY_LINES, "family", used, func(t): return not t.contains("孤儿院") and not (why[1] == "permit" and t.contains("居住许可")) and not (age < 28 and t.contains("上小学")) and not (age < 22 and t.contains("女儿")))
	var past: String = "这是他的第一次实战。" if first else _pick(rng, PAST, "past", used, func(t): return _fits(t, age))
	var rank: String = "上尉" if leader else (["少尉", "少尉", "中尉", "准尉"] if age < 28 else ["中尉", "中尉", "曹长", "准尉"])[rng.randi() % 4]
	var item: Array = _pick(rng, ITEM, "item", used)
	var style: String = "leader" if leader else ""
	if style == "":
		match why[1]:
			"revenge": style = "brawler"
			"hunter": style = "hunter"
			"permit", "money", "student": style = "cautious" if rng.randf() < 0.6 else "marksman"
			_: style = ["marksman", "brawler", "cautious", "hunter"][rng.randi() % 4]
		if first: style = "rookie"
		elif age > 36 and rng.randf() < 0.5: style = "marksman"
	var d := {"name": name, "female": female, "rank": rank, "age": age, "callsign": _pick(rng, CALLSIGN, "callsign", used),
		"origin": origin, "colony": colony, "why": why[0], "tag": why[1], "family": family, "past": past,
		"item": item[0], "item_short": item[1], "view": _pick(rng, VIEW, "view", used), "habit": _pick(rng, HABIT, "habit", used),
		"secret": _pick(rng, SECRET, "secret", used), "style": style, "first": first, "suit": "古斯塔夫"}
	if female:
		for k in ["why", "family", "past", "item", "view", "habit", "secret"]: d[k] = (d[k] as String).replace("他", "她")
		d.family = d.family.replace("妻子", "丈夫").replace("未婚妻", "未婚夫")
		d.item = d.item.replace("未婚妻", "未婚夫")
		if d.secret.contains("怀孕"): d.secret = "她还没告诉任何人：她怀孕了。"
	return d

## The Penelope's test pilot (Circe unit, on loan to the city garrison tonight).
static func make_penelope(rng: RandomNumberGenerator, used: Dictionary) -> Dictionary:
	var d := make(rng, true, used)
	d.rank = "中尉"
	d.age = rng.randi_range(24, 31)
	d.suit = "佩涅罗佩"
	d.style = "ace"
	d.why = ["从试飞队被挑中，成为少数能驾驶米诺夫斯基飞行机的人之一。他享受那种速度。", "喀耳刻部队的试飞员。上头说，柯西只有这台机体追得上。",
		"三年前在阿德莱德的阅兵上飞过一次。那之后，所有人都叫他「联邦的新星」。"][rng.randi() % 3]
	d.view = ["认为柯西的驾驶员和他是同一种人，只是站错了边。", "不关心马夫提在想什么。他只想知道谁飞得更快。", "相信联邦需要一个英雄，而他愿意当那个人。"][rng.randi() % 3]
	if d.female:
		d.why = d.why.replace("他", "她")
		d.view = d.view.replace("他", "她")
	return d

static func text(d: Dictionary, squad := "") -> String:
	return "%s %s（%d岁，%s）  呼号「%s」  %s%s\n  %s\n  %s\n  经历：%s\n  随身：%s\n  对马夫提：%s\n  习惯：%s\n  没人知道的事：%s\n  作战风格：%s" % [
		d.rank, d.name, d.age, d.origin, d.callsign, d.suit, ("  · " + squad) if squad != "" else "",
		d.why, d.family, d.past, d.item, d.view, d.habit, d.secret, STYLES.get(d.style, "王牌：佩涅罗佩")]

## One line for the after-action report.
static func epitaph(d: Dictionary) -> String:
	var ta := "她" if d.get("female", false) else "他"
	var lines := ["%s留在了驾驶舱里。" % d.item_short, d.family, "%s入伍的理由：%s。" % [ta, d.why.split("。")[0]]]
	if d.first: lines.append("那是%s的第一次实战。" % ta)
	if d.secret.contains("退役"): lines.append("今晚本该是%s最后一次出击。" % ta)
	return lines[absi(hash(d.name)) % lines.size()]
