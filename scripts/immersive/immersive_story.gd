extends Node
## 12-21 user: every immersive run gets its own story. One seed (random per launch, --story-seed N to replay one)
## decides the narrative (operation, date, sea area, premise, names, captions picked per event) AND the battlefield
## it plays on (storm cycle / phase, Minovsky zones, moon, flotilla position / size, boats, star-shell rate) plus 2-3
## twists that really change the fight mid-way. Captions are narration (no radio voice, no mission fail state).
var env # immersive_env.gd
var seed_ := 0
var rng := RandomNumberGenerator.new()
var federation := false # player side: Federation (Gustav / Penelope) or Mafty (Xi)
var p := {} # battlefield parameters read by env / fleet
var cast := {} # names used in the text
var title := ""
var briefing := ""
var _clock := 0.0
var _twists: Array[Dictionary] = [] # {at, id}
var _fired := {} # beat id -> true (one-shot beats)
var _alive := {} # unit -> was alive (kill detection)
var _wave := -1
var _storm_peak_done := 0.0
var _boats_sunk := 0
var _sunk := 0

const PLACES := ["菲律宾海西部", "吕宋海峡以东", "马里亚纳海沟以西", "帕劳群岛北方", "南海外缘", "棉兰老岛以东外海", "关岛西南海域"]
const CODE_A := ["夜枭", "潮声", "黑潮", "白鹭", "断弦", "赤月", "海燕", "静默", "孤灯", "残响", "银鳞", "雷鸣"]
const CODE_B := ["作战", "行动", "计划"]
const GIVEN := ["艾伦", "米拉", "卡尔", "莉娜", "托马", "伊芙", "雷恩", "索菲", "杰德", "诺拉", "维克", "汉娜"]
const FAMILY := ["奥斯本", "卡瓦略", "林", "瓦格纳", "佐藤", "米勒", "塔奇", "罗西", "霍克", "伊万诺夫"]
const SHIP_WORDS := ["卡斯特", "诺斯", "埃尔德", "赛勒涅", "布兰克", "海勒", "科尔文", "伊利亚", "马洛"]
const EPITHET := ["白鸦", "无声者", "深海之眼", "夜行者", "红桅", "冷月"]

const PREMISE_MAFTY := [
	["截击船团", "联邦运输船团趁雨夜向{place}以北输送镇压物资。马夫提要在它们靠港前让这支船团失去战斗力。"],
	["掩护撤离", "潜艇「{sub}」完成补给后必须在天亮前离开{place}。联邦的巡逻舰队已经嗅到了气味，你要把他们的注意力引开。"],
	["佯攻", "主力在别处行动。你的任务是在{place}制造足够大的动静，让联邦以为马夫提的全部力量都在这里。"],
	["夜袭旗舰", "情报显示联邦舰「{ship}」今夜停泊在{place}，舰上载着下一轮「人狩」的名单。"],
	["接应", "一名联邦军官准备带着资料叛逃，他会混在{place}的渔船里。在联邦发现之前，你必须守住那片海。"],
	["破袭", "联邦在{place}布下了新的米诺夫斯基监视网。趁它完全运转之前，把护卫舰队打散。"]]
const PREMISE_FED := [
	["猎潜", "马夫提的补给潜艇今夜在{place}上浮。找到它之前，先解决护卫它的机动战士。"],
	["护航", "船团正穿过{place}，船上是要送往达沃的物资。马夫提一定会来。"],
	["拦截柯西", "那台新型机——柯西——最近一次出现就在{place}。上面要你在它离开之前把它留下。"],
	["清剿", "梅萨小队连续三晚袭扰了{place}的航线。今晚由你来结束这件事。"],
	["搜索", "巡逻艇「{ship}」在{place}失去联络，最后的通讯里只有一句「绿色的光」。"]]

const CITY_PLACES := ["达沃", "马尼拉湾东岸", "宿务港", "三宝颜", "苏比克湾", "伊洛伊洛"]
const PREMISE_CITY_MAFTY := [
	["突入", "联邦在{place}港区集结了镇压部队。马夫提要在天亮前让那支部队无法出港。"],
	["聋哑", "{place}的联邦通讯中枢藏在电视塔山。打掉守在那里的部队，整座城的联邦都会变成聋子。"],
	["救出", "被捕的同志关在{place}旧城的临时收容所。联邦的巡逻队整夜在城市上空打转。"],
	["佯动", "主力要从海上撤离。你要在{place}的中央商务区闹出足够大的动静。"],
	["清算", "「人狩」昨夜在{place}的海滨大道带走了三十个人。今晚，马夫提回来了。"],
	["破坏", "联邦把新的米诺夫斯基雷达架在了{place}港区的仓库顶上。"]]
const PREMISE_CITY_FED := [
	["守城", "马夫提今夜会来{place}。守住港区和电视塔山，别让城市变成第二个阿德莱德。"],
	["猎杀", "柯西的目击报告来自{place}的海滨。把它留在这座城市里。"]]
const TWISTS_CITY := ["blackout", "gas_blast", "alert", "storm_early", "minovsky_surge", "distant_battle", "moon_reveal"]
var city := false # 12-22 coastal city story mode: city places / premises / twists; immersive_city_story.gd narrates

const TWISTS := ["reinforce", "minovsky_surge", "storm_early", "shell_barrage", "boats_caught", "supply_lost", "distant_battle", "moon_reveal"]

func generate(seed_value: int, is_federation: bool, is_city := false) -> void:
	seed_ = seed_value
	federation = is_federation
	city = is_city
	rng.seed = seed_value
	var place: String = (CITY_PLACES if city else PLACES)[rng.randi() % (CITY_PLACES if city else PLACES).size()]
	cast = {"place": place,
		"op": "%s%s" % [CODE_A[rng.randi() % CODE_A.size()], CODE_B[rng.randi() % CODE_B.size()]],
		"wing": "%s·%s" % [GIVEN[rng.randi() % GIVEN.size()], FAMILY[rng.randi() % FAMILY.size()]],
		"ace": EPITHET[rng.randi() % EPITHET.size()],
		"ship": SHIP_WORDS[rng.randi() % SHIP_WORDS.size()] + "号",
		"sub": SHIP_WORDS[rng.randi() % SHIP_WORDS.size()] + "号",
		"date": "UC0105年 %d月%d日 %02d:%02d" % [rng.randi_range(5, 8), rng.randi_range(1, 28), rng.randi_range(0, 3), rng.randi_range(0, 59)],
		"lat": "北纬%d°%02d′ 东经%d°%02d′" % [rng.randi_range(9, 20), rng.randi_range(0, 59), rng.randi_range(124, 140), rng.randi_range(0, 59)]}
	var pool: Array = (PREMISE_CITY_FED if federation else PREMISE_CITY_MAFTY) if city else (PREMISE_FED if federation else PREMISE_MAFTY)
	var premise: Array = pool[rng.randi() % pool.size()]
	title = "「%s」 · %s" % [cast.op, premise[0]]
	briefing = "%s    %s\n%s\n\n%s" % [cast.date, cast.place, cast.lat, _fill(premise[1])]
	# Battlefield of this story.
	p = {"storm_cycle": rng.randf_range(240.0, 480.0), "storm_phase": rng.randf(),
		"zone_count": rng.randi_range(1, 4), "density_lo": rng.randf_range(0.35, 0.6), "density_hi": rng.randf_range(0.7, 0.98),
		"moon_size": rng.randf_range(0.016, 0.03), "fleet_angle": rng.randf() * TAU, "fleet_dist": rng.randf_range(3500.0, 7500.0),
		"fleet_heading": rng.randf() * TAU, "ship_count": rng.randi_range(3, 6), "boat_count": rng.randi_range(3, 12),
		"shell_scale": rng.randf_range(0.6, 1.6)}
	var picks := (TWISTS_CITY if city else TWISTS).duplicate()
	for i in picks.size(): # shuffle with the story rng (Array.shuffle uses the global one)
		var j := rng.randi_range(i, picks.size() - 1)
		var tmp = picks[i]; picks[i] = picks[j]; picks[j] = tmp
	var at := rng.randf_range(70.0, 130.0)
	for i in (rng.randi_range(5, 7) if city else rng.randi_range(2, 3)): # the city story is a long chain of tasks
		_twists.append({"at": at, "id": picks[i]})
		at += rng.randf_range(70.0, 150.0)

func _fill(text: String) -> String:
	for k in cast: text = text.replace("{%s}" % k, str(cast[k]))
	return text

func _say(lines: Array) -> void:
	env.overlay.caption(_fill(lines[rng.randi() % lines.size()]))

func _once(id: String) -> bool:
	if _fired.has(id): return false
	_fired[id] = true
	return true

func start() -> void:
	env.overlay.briefing(title, briefing + "\n\n剧情 #%d" % seed_)

func _physics_process(delta: float) -> void:
	if env == null: return
	_clock += delta
	var player: Node3D = env.tb.player
	if city and _clock > 14.0 and _once("open"):
		_say(["{place}还亮着灯。城市不知道今晚会发生什么。", "雨水顺着高楼的玻璃往下淌。街上已经没有人了。", "海岸线的灯火在雨里晕开。那是{place}。"])
	if not city and _clock > 14.0 and _once("open"):
		_say(["雨还没落下来，海面却已经在翻涌。", "{place}的夜很安静，安静得不像会有人死去。", "云层压得很低，月光只剩下一道缝。", "远处的灯火是渔船。今晚，它们离战场太近了。"])
	# twists
	for t in _twists:
		if not t.has("done") and _clock >= float(t.at):
			t.done = true
			_twist(t.id)
	# kills / losses
	for u in ([] if city else env.units()): # city mode: immersive_city_story narrates kills
		if not is_instance_valid(u) or u == player: continue
		var was: bool = _alive.get(u, false)
		if was and not u.alive and u.team != player.team:
			if _once("first_kill"): _say(["第一架。坠落的火光在海面上拖得很长。", "一个信号从屏幕上消失了。没有时间多想。", "击坠。驾驶舱里只剩下自己的呼吸声。"])
			elif rng.randf() < 0.35: _say(["又一个。", "残骸落进黑色的海里，连水花都看不清。", "他们也有名字。只是今晚没有人会念出来。"])
		_alive[u] = u.alive
	if is_instance_valid(player):
		var frac: float = player.hp / maxf(player.max_hp, 1.0)
		if frac < 0.5 and _once("hurt"): _say(["警报在耳边响个不停。机体还撑得住——暂时。", "装甲被削掉了一块。下一次可能就没这么幸运。"])
		if frac < 0.2 and _once("critical"): _say(["机体在悲鸣。再这样下去，回不去了。", "屏幕上一半的读数变成了红色。"])
		if not player.alive and _once("down"): _say(["……%s「%s」到此为止。" % ["街道越来越近。" if city else "海水很冷。", cast.op], "最后看到的，是被闪电照亮的云。"])
	if env.storm > 0.92 and _clock - _storm_peak_done > 120.0:
		_storm_peak_done = _clock
		_say(["风暴到了最猛的时候。雷光一闪，整片海都无处可藏。", "雨点砸在舱罩上，像是有人在敲门。"])
	var wave: int = int(env.tb.get("wave_number")) if env.tb.get("wave_number") != null else 0
	if wave != _wave:
		if _wave >= 1 and city: _say(["这一波过去了。城市还在燃烧。", "短暂的平静。远处的街区还有火光。", "雷达上暂时干净了。下一批会从哪里来？"])
		elif _wave >= 1: _say(["这一波过去了。但{place}的夜还很长。", "短暂的平静。下一批随时会来。", "雷达上暂时干净了。%s" % ("{wing}的声音在通讯里有些发抖。" if not federation else "舰队在重新整队。")])
		_wave = wave
	if env.fleet != null:
		var sunk := 0
		for s in env.fleet.ships:
			if s.dead: sunk += 1
			elif s.stage >= 2 and _once("burn_%d" % s.root.get_instance_id()):
				_say(["{ship}的甲板上燃起了火。" if not federation else "友舰在燃烧。损管队已经顶不住了。", "火光把半边海面染成了橘色。"])
		if sunk > _sunk:
			_sunk = sunk
			_say(["一艘舰慢慢倾斜，沉进了黑暗里。" , "沉没的船在海面上留下一片燃烧的油。", "爆炸的回声过了很久才传到这里。"])
		var boats_sunk := 0
		for b in env.fleet.boats: if b.sunk: boats_sunk += 1
		if boats_sunk > _boats_sunk:
			_boats_sunk = boats_sunk
			_say(["一艘渔船着火了。那上面有人。", "那不是敌人。可子弹不会分辨。", "这正是我们说过要终结的东西。"])
		if env.fleet.supply_cooldown > env.fleet.SUPPLY_COOLDOWN_S - 0.5 and _once("supply_%d" % int(_clock / 60.0)):
			_say(["补给完成。{sub}的灯闪了两下，又暗了下去。" if not federation else "补给完成。旗舰的甲板灯为你亮了一瞬。"])

func _twist(id: String) -> void:
	if env.get("city_story") != null and env.city_story.twist(id): return
	match id:
		"reinforce":
			if env.fleet != null and env.fleet.has_method("reinforce"):
				env.fleet.reinforce()
				_say(["北方出现新的舰影。联邦的增援比预想来得更快。" if not federation else "增援舰赶到了。{ship}正从北方全速驶来。"])
			else: _say(["雷达边缘闪过几个光点，又消失了。"])
		"minovsky_surge":
			for z in env.zones:
				z.density = minf(0.98, float(z.density) + 0.3)
				z.r = float(z.r) * 1.4
			_say(["米诺夫斯基粒子浓度在急速上升。屏幕上的雪花越来越多。", "有人在散布粒子。从现在开始，只能相信自己的眼睛。"])
		"storm_early":
			env.storm_override(0.95, 90.0)
			_say(["风暴提前到了。天一下子黑了下来。", "第一声雷比预报早了一个小时。"])
		"shell_barrage":
			if env.fleet != null and is_instance_valid(env.tb.player):
				for i in 3: env.fleet._fire_shell(env.tb.player.global_position + Vector3(rng.randf_range(-600, 600), rng.randf_range(300, 500), rng.randf_range(-600, 600)))
			_say(["照明弹一颗接一颗地亮起。夜被撕开了。", "头顶突然亮如白昼——他们找到你了。"])
		"boats_caught":
			if env.fleet != null:
				for b in env.fleet.boats:
					if not b.sunk:
						b.target.take_damage(9999.0, null, Damage.Type.RAM)
						break
			_say(["一艘渔船被流弹击中，火光里能看到有人跳进海里。", "渔船着火了。战斗把他们卷了进来。"])
		"supply_lost":
			if env.fleet != null:
				env.fleet.supply_cooldown = 9999.0
				_say(["{sub}被迫下潜。今晚不会再有补给了。" if not federation else "旗舰的甲板被击中，补给作业中止。"])
		"distant_battle":
			env.distant_battle()
			_say(["地平线那头也亮起了火光。今晚不止这一处战场。", "远处传来闷雷般的爆炸声。那不是雷。"])
		"moon_reveal":
			env.storm_override(0.0, 75.0)
			_say(["云开了。月光照在海面上，亮得刺眼。", "风暴间隙，月亮出来了。所有人都暴露在银色的光里。"])
