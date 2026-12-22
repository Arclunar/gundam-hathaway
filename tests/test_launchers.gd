extends SceneTree
## E10: every user launcher opens the same full testbed; flight vs combat differ only by --enemies.
var passed := 0
var failed := 0
func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("LAUNCHERS ", "PASS " if ok else "FAIL ", message)

func _args(cmd: String) -> PackedStringArray:
	var text := FileAccess.get_file_as_string("res://launch_test/" + cmd)
	for line in text.split("\n"):
		if line.contains("xi_test.cmd"):
			return line.get_slice("xi_test.cmd\"", 1).replace("%*", "").strip_edges().split(" ", false)
	return PackedStringArray()

func _initialize() -> void:
	var base := FileAccess.get_file_as_string("res://launch_test/xi_test.cmd")
	check(base.contains("res://scenes/xi_testbed.tscn"), "xi_test.cmd opens the full testbed")
	var flight := _args("xi_test_flight.cmd")
	var combat := _args("xi_test_combat.cmd")
	var weapon := _args("xi_test_weapon.cmd")
	check(Array(flight) == ["--", "--simulation"], "flight = Simulation, no enemies (%s)" % [flight])
	var without_enemies := Array(combat)
	without_enemies.erase("--enemies")
	check(combat.has("--enemies") and without_enemies == Array(flight), "combat = flight + --enemies only (%s)" % [combat])
	check(Array(weapon) == Array(combat), "weapon launcher = the full combat testbed (%s)" % [weapon])
	for cmd in ["xi_test.cmd", "xi_test_flight.cmd", "xi_test_combat.cmd", "xi_test_weapon.cmd"]:
		check(not FileAccess.get_file_as_string("res://launch_test/" + cmd).contains("weapon_lab"), "%s does not open weapon_lab" % cmd)
	var demo := FileAccess.get_file_as_string("res://launch_test/xi_demo_record.cmd")
	check(demo.contains("--write-movie") and demo.contains("--fixed-fps 60") and demo.contains("--resolution 1920x1080") and demo.contains("--demo") and demo.contains("godot.lock"), "F12: xi_demo_record.cmd records the --demo run with Movie Maker (60 fps, 1080p, lock-aware)")
	var id: String = load("res://scripts/testbed/xi_testbed.gd").git_build_id()
	check(id != "unknown" and id.length() >= 7, "banner build id resolves from git (%s)" % id)
	print("LAUNCHERS_RESULT ", passed, " PASS / ", failed, " FAIL")
	quit(0 if failed == 0 else 1)
