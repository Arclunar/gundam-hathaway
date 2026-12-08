extends RefCounted
const OPTIONS_PATH := "res://scripts/testbed/combat_launch_options.json"

static func options() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(OPTIONS_PATH))

static func parse(args: PackedStringArray) -> Dictionary:
	var result := {"ok":true,"error":"","count":2,"suit":SuitProfile.Id.GUSTAV00,"map":MapDef.Id.PACIFIC,"custom":false}
	var catalog := options()
	# Dedicated paired/visual probes retain their existing two-Gustav Pacific fixture.
	for flag in args:
		if flag == "--smoke" or flag.ends_with("-smoke") or flag in ["--beam-shape","--demo","--r10-probe"]:
			return result
	var seen := {}
	for i in args.size():
		var flag := args[i]
		if flag not in ["--enemy-count","--enemy-type","--map"]: continue
		if seen.has(flag) or i+1 >= args.size():
			result.ok=false; result.error="启动参数重复或缺少值："+flag; return result
		seen[flag]=true
		var value := args[i+1]
		result.custom=true
		if flag == "--enemy-count":
			if not value.is_valid_int() or int(value)<0 or int(value)>int(catalog.max_enemies):
				result.ok=false; result.error="敌机数量必须为0–%d" % int(catalog.max_enemies); return result
			result.count=int(value)
		else:
			var entries: Array = catalog.suits if flag=="--enemy-type" else catalog.maps
			var found := false
			for entry in entries:
				if value.to_upper()==entry.code:
					found=true
					if flag=="--enemy-type": result.suit=SuitProfile.Id[entry.code]
					else: result.map=MapDef.Id[entry.code]
					break
			if not found:
				result.ok=false; result.error="不支持的机体/地图："+value; return result
	return result
