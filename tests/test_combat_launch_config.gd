extends SceneTree
## TEST-LAUNCH-001 unit checks for combat_launch_config.gd and combat_launch_options.json.
const Config := preload("res://scripts/testbed/combat_launch_config.gd")

var passed := 0
var failed := 0

func check(ok: bool, msg: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("LAUNCH_CFG ", "PASS " if ok else "FAIL ", msg)

func _initialize() -> void:
	var cat: Dictionary = Config.options()
	check(int(cat.max_enemies) == 8, "max_enemies == 8")
	check(cat.maps.size() == 9, "catalog has 9 maps")
	check(cat.suits.size() == 7, "catalog has 7 supported suits")

	# Default config matches legacy combat
	var def := Config.parse(PackedStringArray(["--simulation", "--enemies"]))
	check(def.ok and not def.custom and def.count == 2 and def.suit == SuitProfile.Id.GUSTAV00 and def.map == MapDef.Id.PACIFIC, "default matches 2x Gustav00 on Pacific")

	# All 9 maps parse and match MapDef.all_maps()
	var seen_maps := []
	for m in cat.maps:
		var r := Config.parse(PackedStringArray(["--map", m.code]))
		check(r.ok and r.custom and r.map == MapDef.Id[m.code], "map %s parses" % m.code)
		seen_maps.append(r.map)
	for mid in MapDef.all_maps():
		check(mid in seen_maps, "MapDef.all_maps id %d covered" % mid)

	# All 7 suits parse (case-insensitive)
	for s in cat.suits:
		var r := Config.parse(PackedStringArray(["--enemy-type", String(s.code).to_lower()]))
		check(r.ok and r.custom and r.suit == SuitProfile.Id[s.code], "suit %s parses case-insensitively" % s.code)

	# Valid counts 0..8
	for c in range(0, 9):
		var r := Config.parse(PackedStringArray(["--enemy-count", str(c)]))
		check(r.ok and r.count == c, "count %d accepted" % c)

	# Invalid inputs rejected
	for bad in [
		PackedStringArray(["--enemy-count", "-1"]),
		PackedStringArray(["--enemy-count", "9"]),
		PackedStringArray(["--enemy-count", "abc"]),
		PackedStringArray(["--enemy-count"]),
		PackedStringArray(["--enemy-count", "2", "--enemy-count", "3"]),
		PackedStringArray(["--enemy-type", "GP03D"]),
		PackedStringArray(["--enemy-type", "SAZABI"]),
		PackedStringArray(["--map", "UNKNOWN_MAP"]),
	]:
		var r := Config.parse(bad)
		check(not r.ok and r.error != "", "invalid args rejected: %s" % [bad])

	# Smoke / dedicated probes ignore custom args and stay on default fixture
	for flag in ["--smoke", "--enemy-smoke", "--combat2-smoke", "--beam-shape", "--demo", "--r10-probe"]:
		var r := Config.parse(PackedStringArray([flag, "--enemy-count", "5", "--enemy-type", "XI", "--map", "LEO"]))
		check(r.ok and not r.custom and r.count == 2 and r.suit == SuitProfile.Id.GUSTAV00 and r.map == MapDef.Id.PACIFIC, "%s preserves default 2x Gustav00 Pacific fixture" % flag)

	print("LAUNCH_CFG_RESULT ", passed, " PASS / ", failed, " FAIL")
	quit(0 if failed == 0 else 1)
