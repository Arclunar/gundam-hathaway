extends Node
## MEL-001: while the player's blades are locked the third-person camera swings out to the saber side, or the suit's
## own back hides the clash. Laid over the finished chase camera and taken off again before its next step.
const IN_S := 0.3
const OUT_S := 0.45
var lab
var _blend := 0.0
var _raw := Transform3D()
var _laid := false
var _mid := Vector3.ZERO # seen from the player, so the view flies along when the bind ends
var _out := Vector3.LEFT
var _far := 60.0

func _ready() -> void:
	process_physics_priority = 100
	get_tree().physics_frame.connect(_take_off)

func _take_off() -> void:
	if _laid and is_instance_valid(lab.chase): lab.chase.global_transform = _raw
	_laid = false

func _physics_process(delta: float) -> void:
	var me = lab.player
	var cam = lab.chase
	if not is_instance_valid(me) or not is_instance_valid(cam): return
	var f = me.melee.fighter(me) if me.melee != null else null
	var on: bool = f != null and f.state == me.melee.S.BIND and me.alive and not cam.first_person and not cam.orbiting()
	if on:
		var b = f.bind
		var to: Vector3 = b.axis * (1.0 if b.a == me else -1.0)
		_mid = b.contact - me.global_position
		_out = (Vector3.UP.cross(to).normalized() * 0.86 - to * 0.5 + Vector3.UP * 0.22).normalized() # left and a little behind
		_far = (me.profile.target_height + f.foe.profile.target_height) * 1.05 if is_instance_valid(f.foe) else _far
	_blend = move_toward(_blend, 1.0 if on else 0.0, delta / (IN_S if on else OUT_S))
	if cam.first_person or (_blend <= 0.0 and cam.orbiting()): return
	_raw = cam.global_transform
	var k := smoothstep(0.0, 1.0, _blend)
	var goal := Transform3D(Basis.looking_at(-_out, Vector3.UP), me.global_position + _mid + _out * _far)
	var view := _raw.interpolate_with(goal, k)
	# the suit stops or is thrown back faster than the chase camera follows: keep the lens out of the hull
	var off: Vector3 = view.origin - me.global_position
	var least: float = me.profile.target_height * lerpf(1.2, 1.5, k) # also when the suit whips round in front of the lens
	if _blend <= 0.0 and off.length() >= least: return
	if off.length() < least: view.origin = me.global_position + (off.normalized() if off.length() > 1.0 else _out) * least
	cam.global_transform = view
	_laid = true
