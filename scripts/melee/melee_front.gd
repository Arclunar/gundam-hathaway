extends Node
## MEL-003: beam-saber duels inside the immersive battlefield. immersive_env.gd adds this node and nothing else knows
## about it: it enlists the player, every enemy and ally that turns up, and brings the duel HUD and camera.
const System := preload("res://scripts/melee/melee_system.gd")
const Brain := preload("res://scripts/melee/melee_brain.gd")
const MeleeHud := preload("res://scripts/melee/melee_hud.gd")
const MeleeView := preload("res://scripts/melee/melee_view.gd")
var tb # xi_testbed
var melee: System
var brain: Brain
var melee_hud
var _warm := false
var _test # keeps the test run alive between its awaits

func _init(testbed) -> void:
	name = "MeleeFront"
	tb = testbed

func _ready() -> void:
	melee = System.new()
	melee.name = "MeleeSystem"
	melee.fx_parent = tb.projectiles
	add_child(melee)
	brain = Brain.new()
	brain.sys = melee
	add_child(brain)
	melee_hud = MeleeHud.new()
	melee_hud.lab = tb
	var layer := CanvasLayer.new()
	layer.layer = 115
	add_child(layer)
	layer.add_child(melee_hud)
	var view := MeleeView.new()
	view.lab = tb
	add_child(view)
	melee.struck.connect(func(a, b):
		if a == tb.player: melee_hud.say("命中 %s" % b.profile.display_name, melee_hud.OURS)
		elif b == tb.player: melee_hud.say("被击中！", melee_hud.FOE))
	melee.missed.connect(func(u):
		if u == tb.player: melee_hud.say("挥空！", melee_hud.WARN)
		elif melee.fighter(u).foe == tb.player: melee_hud.say("敌机挥空！反击机会", melee_hud.OURS))
	melee.clashed.connect(func(a, b): if tb.player in [a, b]: melee_hud.say("格挡！", Color.WHITE, 0.7))
	melee.refused.connect(func(u, text): if u == tb.player: melee_hud.say(text, melee_hud.WARN))
	_enlist(1000) # everybody who is there while the map still loads
	if "--melee-board-test" in OS.get_cmdline_user_args():
		_test = load("res://scripts/melee/melee_board_test.gd").new()
		_test.run(self)
	elif "--melee-war" in OS.get_cmdline_user_args():
		_test = load("res://scripts/melee/melee_war.gd").new()
		_test.run(self)

func _physics_process(_delta: float) -> void:
	melee.fx_parent = tb.projectiles
	melee_hud.visible = is_instance_valid(tb.hud) and tb.hud.is_visible_in_tree()
	if Engine.get_physics_frames() % 6 == 0: _enlist(1)
	if not _warm and is_instance_valid(tb.player):
		_warm = true
		melee.warm_up(tb.projectiles, tb.player.global_position + tb.player.forward() * 900.0)

## Up to `most` newcomers. The enemy lists change with every wave, so look rather than hook every place that spawns.
func _enlist(most: int) -> void:
	if "--melee-war-off" in OS.get_cmdline_user_args(): return # melee_war.gd: the same fight without melee
	for list in [[tb.player], tb.enemy_nodes, tb.sim_enemies, tb.allies]:
		for u in list:
			if not is_instance_valid(u) or melee.fighters.has(u) or not u.alive or not u.is_inside_tree() or not "melee" in u: continue
			var sim: bool = "dynamics" in u
			if sim and (u.dynamics == null or not u.simulation_ready): continue
			if u == tb.player and u.has_method("pedal_action"): # the Gustav had no saber key; parrying needs one
				u.can_slash = true
				u.input_adapter.bindings["saber"] = [KEY_3]
			melee.add(u, sim)
			most -= 1
			if most <= 0: return
