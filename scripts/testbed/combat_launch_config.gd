extends RefCounted
const OPTIONS_PATH := "res://scripts/testbed/combat_launch_options.json"

static func options() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(OPTIONS_PATH))

static func parse(args: PackedStringArray) -> Dictionary:
	var result := {"ok":true,"error":"","count":2,"suit":SuitProfile.Id.GUSTAV00,"map":MapDef.Id.PACIFIC,"custom":false,"enemy_pedal":"PAIR","player_pedal":true,"gustav_team":false,"suit2":-1,"count2":0,"difficulty":Difficulty.Level.NORMAL,"normal_mode":false}
	var catalog := options()
	# Dedicated paired/visual probes retain their existing two-Gustav Pacific fixture.
	for flag in args:
		if flag == "--smoke" or flag.ends_with("-smoke") or flag in ["--beam-shape","--demo","--r10-probe"]:
			return result
	result.gustav_team="--simulation" in args
	if "--player-gustav" in args and "--simulation" in args:
		result.count=0 if "--flight-only" in args else 1
		result.suit=SuitProfile.Id.MESSER_M01
		result.map=MapDef.Id.DAVAO
	elif "--player-messer" in args and "--simulation" in args:
		result.count=0 if "--flight-only" in args else 1
		result.map=MapDef.Id.DAVAO
	var seen := {}
	for i in args.size():
		var flag := args[i]
		if flag not in ["--enemy-count","--enemy-type","--map","--enemy-pedal","--player-pedal","--gustav-team","--enemy-count2","--enemy-type2","--difficulty","--test-mode"]: continue
		if seen.has(flag) or i+1 >= args.size():
			result.ok=false; result.error="启动参数重复或缺少值："+flag; return result
		seen[flag]=true
		var value := args[i+1]
		result.custom=true
		if flag in ["--enemy-pedal","--player-pedal","--gustav-team"]:
			value=value.to_upper()
			var choices:=["PAIR","SOLO","OFF"] if flag=="--enemy-pedal" else ["ON","OFF"]
			if value not in choices:
				result.ok=false; result.error="无效踏板选项 "+value; return result
			if flag=="--enemy-pedal": result.enemy_pedal="PAIR" if "--immersive" in args else value # 12-23 user: two to a board there
			elif flag=="--gustav-team": result.gustav_team=value=="ON"
			else: result.player_pedal=value=="ON"
		elif flag in ["--enemy-count","--enemy-count2"]:
			if not value.is_valid_int() or int(value)<0 or int(value)>int(catalog.max_enemies):
				result.ok=false; result.error="敌机数量必须为0–%d" % int(catalog.max_enemies); return result
			result["count" if flag=="--enemy-count" else "count2"]=int(value)
		elif flag == "--test-mode": # 12-18 user: INVINCIBLE (default) or NORMAL = the player takes damage, profile ammo
			value=value.to_upper()
			if value not in ["INVINCIBLE","NORMAL"]:
				result.ok=false; result.error="无效测试模式 "+value; return result
			result.normal_mode=value=="NORMAL"
		elif flag == "--difficulty":
			value=value.to_upper()
			if value not in Difficulty.Level:
				result.ok=false; result.error="无效难度 "+value; return result
			result.difficulty=Difficulty.Level[value]
		else:
			var entries: Array = catalog.maps if flag=="--map" else catalog.suits
			var found := false
			for entry in entries:
				if value.to_upper()==entry.code:
					found=true
					if flag=="--enemy-type": result.suit=SuitProfile.Id[entry.code]
					elif flag=="--enemy-type2": result.suit2=SuitProfile.Id[entry.code]
					else: result.map=MapDef.Id[entry.code]
					break
			if not found:
				result.ok=false; result.error="不支持的机体/地图："+value; return result
	if result.suit2 == result.suit: # same type twice = one bigger group
		result.count += result.count2; result.suit2 = -1; result.count2 = 0
	if result.suit2 < 0: result.count2 = 0
	elif result.count + result.count2 > int(catalog.max_enemies):
		result.ok=false; result.error="两种敌机合计不能超过%d台" % int(catalog.max_enemies); return result
	return result

## 12-18 user: enemy groups [{suit, count}] in spawn order. Gustav goes first: its pedal pairing and wave staging
## index enemy_nodes by spawn index.
static func groups(settings: Dictionary) -> Array:
	var list := [{"suit": settings.suit, "count": int(settings.count)}]
	if int(settings.get("suit2", -1)) >= 0 and int(settings.get("count2", 0)) > 0:
		var second := {"suit": settings.suit2, "count": int(settings.count2)}
		if settings.suit2 == SuitProfile.Id.GUSTAV00: list.push_front(second)
		else: list.append(second)
	return list.filter(func(g): return g.count > 0)
