extends RefCounted
## 12-22 user: the city story should read like several novels bound together, with intrigue behind it, true to the UC.
## A run = 3 of the 6 THREADS (each a short novel with its own hero) + the Penelope pilot's thread (event driven) + one
## of 4 PLOTS: the man with the cough who talks to both sides, and whoever he works for. The threads never meet; the
## reveal ties each of them to him (`knot`). Three choices (immersive_city_story "choice" tasks) decide the endings:
##  trust    two telegrams, one forged - the RULE read earlier tells which
##  save     two heroes call for help at once
##  evidence make it public, or trade it for the thirty people who vanished
## Setting used: UC0105, residence permits and Man Hunters, the Adelaide conference, Anaheim building both the Xi and
## the Penelope, the One Year War submarine crews, the cyber-newtype institutes of the 0080s. No canon person acts here.
const Pilots := preload("res://scripts/immersive/immersive_pilots.gd")

## district: where the hero can be reached (save choice)
const THREADS := {
	"clerk": {"book": "名单", "district": 2, "call": "{clerk}还在办公楼里，走廊两头都有人",
		"ch": [
			["第四十一页", ["居住许可科的{clerk}每天盖六百个章。今晚她留下来加班，因为第四十一页少了一行。", "少掉的那一行是她亲手抄的：三十个人，遣送目的地一栏写着「无」。"]],
			["代号", ["她第一次发报只用了十一个字。对面回了一个字：谁。", "她想了很久，回答：「信天翁」。从那天起，马夫提每次出手都准得可怕。"]],
			["没有发出的电报", ["今晚的电报她写好了，却没有发。", "因为十分钟前，已经有人用她的代号，发过一封别的内容。"]],
			["盖章", ["走廊里有脚步声。{clerk}把名单塞进信封，写上自己的地址。", "然后她给最后一份文件盖了章。那是她自己的遣送令。"]]],
		"saved": "{clerk}在货船甲板上把名单从头念到尾，念了两个小时。", "lost": "居住许可科第二天照常上班。{clerk}的座位上，换了一个新的章。",
		"knot": "{clerk}找不到的那一行，是他抽走的。"},
	"doctor": {"book": "第七病房", "district": 4, "call": "{doctor}带着病人躲在医院地下室，转运队已经进了大门",
		"ch": [
			["没有病历的人", ["电视塔山医院，第七病房。{doctor}医生接手了一个没有名字的病人。", "送他来的军官只交代了一句：别问，也别让他听见推进器的声音。"]],
			["脑波", ["柯西飞过城市上空时，病人的脑波突然跳成了一条陌生的曲线。", "{doctor}在旧论文里见过它。格里普斯战役那年，强化人研究所发表的最后一篇。"]],
			["处方", ["转运单上写着：样本完好，今晚移交，接收单位空白。", "{doctor}把镇静剂的剂量写少了一半。行医二十年，他第一次故意写错。"]],
			["醒来", ["病人醒了。他说的第一句话是：「天上的那个人，很难过。」", "{doctor}拉开窗帘。柯西的光正拖过云层。"]]],
		"saved": "病人给自己取了一个名字。{doctor}把它写进病历，那是第一行。", "lost": "第七病房空了。床单叠得很整齐，像从来没有人住过。",
		"knot": "第七病房的转运单，接收人是他。"},
	"auditor": {"book": "同一张发票", "district": 0, "call": "{auditor}被堵在港区仓库里，手里抱着账本",
		"ch": [
			["错账", ["安纳海姆电子的审计员{auditor}来查一笔错账：两台机体，用了同一个发票号。", "一台写着「联邦试作机」。另一台的名字，被墨水涂掉了。"]],
			["月面来电", ["冯·布朗的上司打来电话，语气很客气：「小数点的事，不必追了。」", "挂掉电话，她发现自己的返程票已经被人退掉了。"]],
			["两个客户", ["涂掉的地方只有一个希腊字母。{auditor}终于明白，公司把矛和盾卖给了两边。", "更奇怪的是付款记录。两笔钱，是同一个人在同一天付清的。"]],
			["报销单", ["{auditor}把账本缝进外套，在报销单的事由栏里写了两个字：良心。", "港区的灯一盏一盏灭了。有人正沿着仓库找过来。"]]],
		"saved": "{auditor}没有回月球。三个月后，一份匿名账目寄到了每一家报社。", "lost": "安纳海姆发了一份讣告，说{auditor}死于交通意外。发票号没有再出现过。",
		"knot": "同一天付清两笔钱的人，是他。"},
	"hunter": {"book": "猎人日记", "district": 3, "call": "{hunter}一个人守在旧城街口，挡着自己人的车队",
		"ch": [
			["第三十一个人", ["曼哈特分队长{hunter}有写日记的习惯。昨晚那一页只有一个数字：三十。", "他没有写下来的是，第三十一个人，他放走了。"]],
			["母亲的抽屉", ["他母亲的抽屉里有一张居住许可，过期六年了。", "所以每次搜查旧城，那条街他都亲自去。这样别人就不用去了。"]],
			["没有编号的命令", ["今晚的命令没有编号，要求天亮前「清空」旧城三个街区。", "签字的人不在指挥链上。{hunter}只在阿德莱德会议的新闻里见过这种名字。"]],
			["最后一页", ["{hunter}解散了自己的分队，把车横在路口。", "日记最后一页写着：明天如果还要抓人，就从我开始。"]]],
		"saved": "{hunter}脱下制服，回家给母亲做了一顿早饭。门没有锁。", "lost": "第二天的公报说，分队长{hunter}在与马夫提的交战中殉职。日记不见了。",
		"knot": "那道没有编号的命令，是他写的。"},
	"captain": {"book": "潮汐表", "district": 0, "call": "{captain}的船被拖船堵在港口，缆绳还没解开",
		"ch": [
			["离舱门最近的铺位", ["货船船长{captain}只相信潮汐表。一年战争时，他在吉翁的潜艇里听了三个月深水炸弹。", "仗打完二十五年了，他还是睡在离舱门最近的铺位。"]],
			["多出来的四吨", ["今晚的货比提单重了四吨。{captain}撬开了箱子。", "不是武器。是一排一排的休眠舱，编号从一到三十。"]],
			["两份航线", ["他收到两份航线图。一份开往公海，画着马夫提的记号；一份往北，什么记号也没有。", "两张纸，卡纸的折痕一模一样。出自同一台打印机。"]],
			["涨潮", ["今晚的潮水会比表上早十一分钟。这件事只有老水手知道。", "{captain}把手放在缆绳上。「这一次，」他说，「得把人送回家。」"]]],
		"saved": "{captain}的船赶上了那十一分钟。天亮时，他第一次睡在了船舱中间。", "lost": "潮水准时退了。码头边只剩一本泡湿的潮汐表。",
		"knot": "两份航线图，出自他桌上的打印机。"},
	"girl": {"book": "屋顶电台", "district": 3, "call": "{girl}的电台被测向车锁定了，她还在屋顶上",
		"ch": [
			["天线", ["旧城的屋顶上，十二岁的{girl}用晾衣绳做天线，偷听大人的战争。", "她在作业本上记：谁在哭，谁在撒谎，谁两边都说话。"]],
			["第九页", ["作业本第九页：有个人，晚上七点在联邦的频道，九点在马夫提的频道。", "口音换了。咳嗽没换。"]],
			["通话键", ["{girl}又听见了那个咳嗽。这次他说：「让两边再靠近一点。」", "她按下通话键，对整座城市说：「你们被骗了。」没有人回答。"]],
			["作业", ["老师布置的作业是《我看见的城市》。{girl}写了四十页。", "最后一句是：「白色机器人里的那个人，也会迷路吗？」"]]],
		"saved": "{girl}交了作业。老师没有打分，只在最后一页画了一只鸟。", "lost": "屋顶上的晾衣绳断了。那个频率，从此只有杂音。",
		"knot": "{girl}作业本第九页上的那个人，是他。"}}

## The man with the cough: who he is this time and what tonight really is.
const PLOTS := [
	{"name": "验收", "frag": [
			["第七次对照", ["有人在柯西的频率上录音，也在联邦的频率上录音。", "两盘磁带的标签是同一行字：第七次对照试验。"]],
			["一张表格", ["今晚的云量、雨量、楼高，都被填进了一张表。", "表头写着：验收条件。"]]],
		"truth": ["咳嗽的人叫{boss}，安纳海姆的项目顾问。今晚不是战争，是验收。", "柯西和佩涅罗佩出自同一家公司。谁赢，谁的下一代机体就拿到订单。", "失踪的三十个人是试验条件的一部分。合同上写着：平民密度，中等以上。"],
		"public": "安纳海姆的股价跌了四个点，第二天涨回来五个。但第八次试验，没有人敢签字了。",
		"deal": "验收报告上写着：合格。下一次试验的地点，还没有定。"},
	{"name": "弃子", "frag": [
			["少掉的三分之一", ["阿德莱德的警备今晚少了三分之一。", "少掉的那些部队，全在赶来{place}的路上。"]],
			["太早的命令", ["马夫提给你的下一道命令，已经写好了。", "发信时间，比你今晚出击还早两个小时。"]]],
		"truth": ["咳嗽的人叫{boss}，替马夫提的金主管账。这次行动，是他卖给联邦的。", "真正的行动在阿德莱德。你是用来让联邦往这边看的。", "那三十个人本来救得出来。但他们需要一个让你非来不可的理由。"],
		"public": "马夫提少了一个金主，多了一道裂缝。下一次，有人会在命令上问一句为什么。",
		"deal": "命令照常下达。你知道了自己是诱饵，却还是要飞。"},
	{"name": "海景", "frag": [
			["火险", ["旧城三个街区的火险，上周被人一次买断。", "受益人是一家没有电话的公司。"]],
			["图纸", ["规划局的新图纸上，{place}的旧城已经不见了。", "那个位置画着一座游艇码头。"]]],
		"truth": ["咳嗽的人叫{boss}，居住规划局的次长。旧城的地，上周就卖掉了。", "他不需要拆迁队。他只要给马夫提送情报，然后等柯西来开炮。", "三十个人是不肯搬走的住户。你打塌的每一栋楼，都在他的图纸上画着红圈。"],
		"public": "旧城没有拆。楼倒了一半，住的人还在。",
		"deal": "旧城的图纸通过了审批。据说海景很好。"},
	{"name": "改过的名单", "frag": [
			["换过的纸", ["马夫提的目标名单，换过一次纸。", "新纸上有两个名字，墨色比别的浅。"]],
			["反对票", ["上周死在马夫提枪下的那位官员，被称作人狩的推手。", "议会记录却说，他投的是反对票。"]]],
		"truth": ["咳嗽的人叫{boss}，参谋本部情报局的中校。马夫提的名单，他改过。", "赞成人狩的名字被划掉，反对的被补上去。你一直在替他清除另一派。", "那三十个人见过名单原件。所以他们的目的地写着「无」。"],
		"public": "参谋本部宣布{boss}中校病故。议会里，反对票多了一张。",
		"deal": "名单上剩下的反对者，一个接一个出了意外。这次没人提马夫提的名字。"}]

## How the real "albatross" writes; `real` / `fake` are the two telegrams.
const RULES := [
	{"hint": "「信天翁」的电报里从来没有「请」字。那个人说，请字太贵。", "real": "到%s。名单在屋顶。", "fake": "请到%s。名单在屋顶。"},
	{"hint": "「信天翁」报的时间总是错的，而且是故意的：永远是二十五点。", "real": "二十五点，%s，有人等你。", "fake": "一点整，%s，有人等你。"},
	{"hint": "「信天翁」只叫你「柯西」，从不叫「马夫提」。名字会害死人。", "real": "柯西，来%s。我在屋顶。", "fake": "马夫提，来%s。我在屋顶。"}]

## The Penelope pilot: told by what happens in the fight.
const ACE := {
	"arrive": [["云层从中间裂开。没有预警，没有识别信号。", "那么大的机体，不该有那种速度。是佩涅罗佩。"],
		["后方的雨忽然停了一瞬。有什么东西把雨幕整个撞开了。", "喀耳刻部队的佩涅罗佩。它一直在云里等你。"],
		["雷声里混进了另一种声音。它比雷更近。", "佩涅罗佩。它从头顶直落下来。"]],
	"leave": ["佩涅罗佩忽然收手，转向云层。{rival}忘了关频道：「……数据够了？」", "「那地上的这些人，算什么？」没有人回答{rival}。"],
	"back": ["云层再一次裂开。这次没有人命令{rival}出击。", "「柯西。」公共频道里，{rival}第一次用了自己的声音，「我不是来取数据的。」"],
	"dead": "{rival}的最后一次通讯没有加密：「告诉他们……到此为止了。」",
	"alive": "{rival}在报告上写：目标丢失，责任在我。佩涅罗佩的记录仪，被人从内侧砸坏了。"}

const NUM := ["一", "二", "三", "四"]

var threads: Array = [] # ids of this run
var plot: Dictionary
var rule: Dictionary
var pair: Array = [] # the two of the save choice
var fate := {} # thread id -> saved?
var evidence := "" # "", "public", "deal"
var revealed := false
var rule_read := false
var read: Array = [] # [heading, text] of every chapter so far
var _book: Array = [] # {at, head, lines, rule?} in order
var _fill: Callable
var _rng := RandomNumberGenerator.new()

func setup(seed_value: int, story) -> void:
	_rng.seed = seed_value + 909
	_fill = story._fill
	var used := {}
	for role in ["clerk", "doctor", "auditor", "hunter", "captain", "girl", "boss"]:
		var name := ""
		while name == "" or used.has(name): name = _name(role in ["clerk", "auditor", "girl"])
		used[name] = true
		story.cast[role] = name.split("·")[0] if role == "girl" else name
	var ids := THREADS.keys()
	while threads.size() < 3: threads.append(ids.pop_at(_rng.randi() % ids.size()))
	plot = PLOTS[_rng.randi() % PLOTS.size()]
	rule = RULES[_rng.randi() % RULES.size()]
	for a in threads: for b in threads: # two heroes in different districts
		if pair.is_empty() and a != b and THREADS[a].district != THREADS[b].district: pair = [a, b]
	var c := func(k: int, n: int, at: int): _book.append({"at": at, "head": "《%s》%s · %s" % [THREADS[threads[k]].book, NUM[n], THREADS[threads[k]].ch[n][0]], "lines": THREADS[threads[k]].ch[n][1]})
	var frag := func(n: int, at: int): _book.append({"at": at, "head": "残页 · %s" % plot.frag[n][0], "lines": plot.frag[n][1]})
	# `at` = task index (immersive_city_tasks.chain: trust 3, save 7, evidence 12)
	c.call(0, 0, 0); c.call(1, 0, 1)
	_book.append({"at": 1, "head": "残页 · 信天翁", "lines": [rule.hint], "rule": true})
	c.call(2, 0, 2); c.call(0, 1, 3); c.call(1, 1, 4); frag.call(0, 4); c.call(2, 1, 5); c.call(0, 2, 5); c.call(1, 2, 6); c.call(2, 2, 6)
	for k in 3: if threads[k] not in pair: c.call(k, 3, 8)
	frag.call(1, 9)

func _name(female: bool) -> String:
	var pool: Array = Pilots.FEMALE if female else Pilots.GIVEN.filter(func(n): return n not in Pilots.FEMALE)
	return "%s·%s" % [pool[_rng.randi() % pool.size()], Pilots.FAMILY[_rng.randi() % Pilots.FAMILY.size()]]

## Next chapter due at this task, as caption lines; [] = nothing yet.
func next(task_i: int) -> Array:
	if _book.is_empty() or int(_book[0].at) > task_i: return []
	return _open(_book.pop_front())

func _open(e: Dictionary) -> Array:
	if e.has("rule"): rule_read = true
	return chapter(e.head, e.lines)

func chapter(head: String, lines: Array) -> Array:
	var out: Array = lines.map(func(l): return _fill.call(l))
	read.append([head, "\n".join(out)])
	return out.map(func(l): return head + "\n" + l)

## A choice is up: chapters the player was too fast for go to the recap; only the telegram rule is still played.
func catch_up(task_i: int) -> Array:
	var out: Array = []
	while not _book.is_empty() and int(_book[0].at) < task_i:
		var e: Dictionary = _book.pop_front()
		var lines := _open(e)
		if e.has("rule"): out = lines
	return out

## Fills a "choice" task: say (caption lines) and options [{mark, district, id}]; a is a random order.
func set_choice(o: Dictionary, districts: Array) -> void:
	var flip := _rng.randf() < 0.5
	match o.id:
		"trust":
			var d := range(districts.size())
			var a: int = d.pop_at(_rng.randi() % d.size())
			var b: int = d.pop_at(_rng.randi() % d.size())
			var real := {"id": "real", "district": a, "quote": rule.real % districts[a].name}
			var fake := {"id": "fake", "district": b, "quote": rule.fake % districts[b].name}
			o.options = [fake, real] if flip else [real, fake]
			o.text = "两封密电署名都是「信天翁」，只有一封是真的"
			o.say = chapter("密电", ["两封电报同时到了，署名都是「信天翁」。其中一封是陷阱。", "甲：「%s」" % o.options[0].quote, "乙：「%s」" % o.options[1].quote])
		"save":
			o.options = pair.map(func(id): return {"id": id, "district": THREADS[id].district, "quote": THREADS[id].call})
			if flip: o.options.reverse()
			o.text = "两处同时求救，你只来得及去一处"
			o.say = []
			for id in pair: o.say += chapter("《%s》四 · %s" % [THREADS[id].book, THREADS[id].ch[3][0]], THREADS[id].ch[3][1])
			o.say += chapter("两个求救信号", ["甲：%s。" % o.options[0].quote, "乙：%s。" % o.options[1].quote])
		"evidence":
			revealed = true
			o.options = [{"id": "public", "district": 4, "quote": "从电视塔山把证据公开。他会知道，三十个人就回不来了"},
				{"id": "deal", "district": 0, "quote": "在港区把证据交给他，换回那三十个人。真相到此为止"}]
			o.text = "证据在你手里：公开，还是换人"
			var knots: Array = threads.map(func(id): return THREADS[id].knot)
			o.say = chapter("真相 · %s" % plot.name, plot.truth + knots) + chapter("最后的筹码", ["甲：%s。" % o.options[0].quote, "乙：%s。" % o.options[1].quote])
	for i in 2:
		o.options[i].mark = "%s · %s" % ["甲乙"[i], districts[o.options[i].district].name]
		o.options[i].quote = _fill.call(o.options[i].quote)
		o.text += "\n%s：%s" % ["甲乙"[i], o.options[i].quote]

## The player's answer ("" = let the time run out). Returns the caption lines.
func choose(which: String, answer: String) -> Array:
	match which:
		"trust":
			for id in threads: if id not in pair: fate[id] = answer == "real"
			if answer == "real": return chapter("信天翁", ["屋顶上没有人，只有一盏灯和一份名单。「信天翁」来过。", "名单背面写着：我把他们的一个中队，调去了错误的地方。"])
			if answer == "fake": return chapter("陷阱", ["屋顶上只有一台录音机，在放一段咳嗽。", "磁带说：「谢谢你来。他也到了。」"])
			return chapter("沉默", ["两盏灯先后灭了。没有人再用「信天翁」这个名字。"])
		"save":
			for id in pair: fate[id] = id == answer
			var out: Array = []
			for id in pair: if fate[id] or answer == "": out += chapter("《%s》尾声" % THREADS[id].book, [THREADS[id].saved if fate[id] else THREADS[id].lost])
			if answer != "": out += chapter("另一个频率", ["另一个求救信号响了很久，然后停了。"])
			return out
		_:
			evidence = answer
			match answer:
				"public": return chapter("公开", ["{place}的每一台电视都亮了。画面里是{boss}的签名，和三十个名字。", "所有频道同时安静了一秒。然后，全城的炮口都转向了你。"])
				"deal": return chapter("交易", ["{boss}在码头上接过证据，咳了一声：「您比他们说的聪明。」", "他抬了抬手。天上的一个中队，转向了内陆。"])
			return chapter("雨水", ["犹豫的时候，雨水把证据泡成了一团纸浆。"])

## How it all ends: caption lines and the after-action report. Fates not decided (story cut short) are left out.
func ending(ace_dead: bool, met_ace: bool) -> PackedStringArray:
	var out := PackedStringArray()
	for id in threads: if fate.has(id): out.append("《%s》%s" % [THREADS[id].book, THREADS[id].saved if fate[id] else THREADS[id].lost])
	if met_ace: out.append("《雨中的王牌》%s" % (ACE.dead if ace_dead else ACE.alive))
	match evidence:
		"public": out.append_array([plot.public, "三十个人没有回来。但他们的名字，第一次被念了出来。"])
		"deal": out.append_array(["三十个休眠舱在公海上打开。有人问：「现在是几月？」", plot.deal])
		_: if revealed: out.append("{boss}的咳嗽声，明天还会在两个频道里响起。")
	if not revealed: out.append("有些事，你没来得及知道。")
	for i in out.size(): out[i] = _fill.call(out[i])
	return out

## For the mission card (L): the last chapters again, and the telegram rule until it has been used.
func recap(rule_open: bool) -> String:
	var out := ""
	for r in read.slice(-2): out += "%s\n%s\n\n" % [r[0], r[1]]
	if rule_open and rule_read: out += "线索：%s\n\n" % rule.hint
	return out.strip_edges()
