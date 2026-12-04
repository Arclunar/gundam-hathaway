extends ChaseCamera
## ADS is a view command. The aim direction is world-frame (AimController), so body assist
## turning never drags the view. Classic and independent MMB retain their path.
const Aim = preload("res://scripts/simulation/aim_controller.gd")
const ADS_TIME := 0.3 # s, enter/exit interpolation
## Aim-frame offset in units of the suit's height (Xi ~28 m): right, up, behind. Keeps the hull
## left of centre so the crosshair line is clear (asserted in Weapon Lab). Provisional framing.
const ADS_SHOULDER := Vector3(0.6, 0.2, 1.6)
const ADS_FOV_SCALE := 0.7
const HEAD_RESPONSE := 12.0 # 1/s, head layer is faster than arm/body layers
var _ads_blend := 0.0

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
	var want := 1.0 if (_aiming() and not first_person and not _launch_view) else 0.0
	_ads_blend = move_toward(_ads_blend, want, delta / ADS_TIME)
	if _ads_blend <= 0.0: return
	var body: Basis = target.global_basis
	var aim_basis: Basis = Aim.safe_basis(target.aim.direction, body.y, body.z)
	global_position = global_position.lerp(target.global_position + aim_basis * (ADS_SHOULDER * ads_scale()), _ads_blend)
	global_basis = global_basis.slerp(aim_basis, _ads_blend).orthonormalized()
	fov = lerpf(fov, base_fov * ADS_FOV_SCALE, _ads_blend)
