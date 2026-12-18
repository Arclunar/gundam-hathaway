extends ChaseCamera
## ADS is a view command. The aim direction is world-frame (AimController), so body assist
## turning never drags the view. Classic and independent MMB retain their path.
const Aim = preload("res://scripts/simulation/aim_controller.gd")
const ADS_TIME := 0.3 # s, enter/exit interpolation
## Aim-frame offset in units of the suit's height (Xi ~28 m): right, up, behind. Keeps the hull
## left of centre so the crosshair line is clear (asserted in Weapon Lab). Provisional framing.
const ADS_SHOULDER := Vector3(0.6, 0.2, 1.6)
const ADS_FOV_SCALE := 0.7
const COCKPIT_BODY_NEAR := 3.0 # m; D9 body shown in 1P: clip the head/neck shell around the eye
const DEFAULT_NEAR := 1.2 # ChaseCamera default
const HEAD_RESPONSE := 12.0 # 1/s, head layer is faster than arm/body layers
var _ads_blend := 0.0
# V2-05: third-person MMB orbit (yaw right+, pitch down+), relative to the body; returns when released.
const ORBIT_SENSITIVITY := 0.004
const ORBIT_TIME := 0.2
var orbit := Vector2.ZERO
var _orbit_blend := 0.0
var _aim_origin := Vector3.ZERO

func firing_view() -> Transform3D:
	# Keep the normal chase/ADS ray through the orbit and its return blend.
	if not is_instance_valid(target): return global_transform
	if _orbit_blend > 0.0:
		return Transform3D(target.global_basis, _aim_origin)
	if first_person and (head_look_active or not head_look.is_zero_approx()):
		return Transform3D(target.global_basis, global_position)
	return global_transform

## V2-04: Simulation camera follows the body frame (rolls with it). The world-up leveling of the
## Classic chase camera flipped the view whenever the hull went inverted or past vertical.
func _horizon_basis(attitude: Basis) -> Basis:
	if is_instance_valid(target) and target.has_method("initialize_simulation"): return attitude.orthonormalized()
	return super._horizon_basis(attitude)

func orbiting() -> bool:
	return is_instance_valid(target) and target.has_method("initialize_simulation") and target.command != null and target.command.head_look and not first_person and not _launch_view

func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and orbiting():
		orbit.x = wrapf(orbit.x + event.screen_relative.x * ORBIT_SENSITIVITY, -PI, PI)
		orbit.y = clampf(orbit.y + event.screen_relative.y * ORBIT_SENSITIVITY, deg_to_rad(-80.0), deg_to_rad(80.0))
		return
	super._input(event)

func _step_head_look(delta: float) -> void:
	if _aiming() and not head_look_active:
		# First-person head layer: look at the aim direction relative to the body.
		var want := Vector2(-target.aim.h_error, -target.aim.v_error)
		head_look = head_look.lerp(want, 1.0 - exp(-HEAD_RESPONSE * delta))
		return
	super._step_head_look(delta)

func ads_scale() -> float:
	return target.profile.target_height if target.profile != null else 28.0

func _aiming() -> bool:
	return is_instance_valid(target) and target.has_method("initialize_simulation") and target.command != null and target.command.fps_aim and target.aim.active

## Third-person ADS: camera sits behind the aim line, so any direction (back, straight up) works.
func step_now(delta: float) -> void:
	super.step_now(delta)
	var body_view: bool = first_person and is_instance_valid(target) and target.get("input_adapter") != null and target.input_adapter.cockpit_show_body
	if body_view: near = COCKPIT_BODY_NEAR
	elif near == COCKPIT_BODY_NEAR: near = DEFAULT_NEAR
	# MOT-004 first-person recoil: the cockpit eye is a fixed rig anchor (not on Chest/Head bones),
	# so the camera gets its own small kick from the same envelope (x0.8).
	if first_person and is_instance_valid(target) and target.get("weapon_pose") != null:
		var kick: float = target.weapon_pose.recoil_env * 0.8
		if kick > 0.0001:
			global_basis = global_basis * Basis(Vector3.RIGHT, deg_to_rad(0.5) * kick)
			global_position += global_basis.z * 0.10 * kick
	if is_instance_valid(target) and target.has_method("initialize_simulation"):
		# V2-04: keep the hull's up instead of world up, so an inverted hull is never flipped back.
		# F1: the cockpit view too (its roll_blend leveling left the view upright while the cockpit rolled).
		global_basis = Aim.safe_basis(-global_basis.z, target.global_basis.y, target.global_basis.z)
	var want := 1.0 if (_aiming() and not first_person and not _launch_view) else 0.0
	_ads_blend = move_toward(_ads_blend, want, delta / ADS_TIME)
	_orbit_blend = move_toward(_orbit_blend, 1.0 if orbiting() else 0.0, delta / ORBIT_TIME)
	if not orbiting(): orbit = orbit.lerp(Vector2.ZERO, 1.0 - exp(-delta / ORBIT_TIME * 3.0))
	# Orbit is a view layer over aiming. Returning from it reveals the same aim.
	if _ads_blend > 0.0:
		var body: Basis = target.global_basis
		var aim_basis: Basis = Aim.safe_basis(target.aim.direction, body.y, body.z)
		global_position = global_position.lerp(target.global_position + aim_basis * (ADS_SHOULDER * ads_scale()), _ads_blend)
		global_basis = global_basis.slerp(aim_basis, _ads_blend).orthonormalized()
		fov = lerpf(fov, base_fov * ADS_FOV_SCALE, _ads_blend * (1.0 - _orbit_blend))
	_aim_origin = global_position
	if _orbit_blend > 0.0:
		var body_frame: Basis = target.global_basis.orthonormalized()
		var view: Basis = body_frame * Basis(Vector3.UP, -orbit.x) * Basis(Vector3.RIGHT, -orbit.y)
		var h := ads_scale()
		var eye: Vector3 = target.global_position + view * Vector3(0.0, 0.25 * h, 1.6 * h)
		global_position = global_position.lerp(eye, _orbit_blend)
		var look := Aim.safe_basis(target.global_position + view * Vector3(0.0, 0.25 * h, 0.0) - global_position, body_frame.y, body_frame.z)
		global_basis = global_basis.slerp(look, _orbit_blend).orthonormalized()
