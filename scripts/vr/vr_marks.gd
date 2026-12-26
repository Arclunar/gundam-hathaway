extends Control
## 12-25 user: enemy markers, lock frame and incoming missiles all round. The flat game draws them for one picture ahead
## of the nose; this draws the same marks for wherever the head looks, on a picture hung at infinity in that direction.
## Stands in for the HUD in xi_aim_markers.gd: the members below are what that script asks of it.
const Marks := preload("res://scripts/ui/xi_aim_markers.gd")
const FOV := 90.0 # degrees, upright; wider than the lens shows
const PICTURE := Vector2i(2080, 1600)
var hud
var camera := Camera3D.new()
var marker_layout := Marks.LabelLayout.new()
var _cockpit_readouts = null
var _font: Font:
	get: return hud._font
var player:
	get: return hud.player
var lock:
	get: return hud.lock

func _ready() -> void:
	size = PICTURE
	mouse_filter = MOUSE_FILTER_IGNORE
	camera.fov = FOV
	camera.near = 0.05
	camera.far = 100000.0
	add_child(camera)

static func half_tan() -> Vector2:
	var tall := tan(deg_to_rad(FOV * 0.5))
	return Vector2(tall * PICTURE.x / PICTURE.y, tall)

## `from` = the seat as drawn, like the suits (xi_aim_markers.gd, drawn()); `look` = the head.
func aim(from: Vector3, look: Basis) -> void:
	camera.global_transform = Transform3D(look, from)
	queue_redraw()

func _draw() -> void:
	if hud == null or not is_instance_valid(hud) or not hud._sim_player(): return
	marker_layout.begin()
	Marks.zoom = tan(deg_to_rad(34.0)) / tan(deg_to_rad(FOV * 0.5)) # as large to the eye as on the 68 degree flat picture
	Marks.targets(self)
	Marks.incoming(self)
	Marks.zoom = 1.0

func _project(world: Vector3) -> Vector2: return camera.unproject_position(world)
func _visible(world: Vector3) -> bool: return not camera.is_position_behind(world)
func uses_third_person_hud() -> bool: return false
func first_person_view() -> bool: return true
func _compact_cockpit() -> bool: return false # nothing printed on this picture to keep clear of
func _text(pos: Vector2, s: String, fs: int, col: Color, _weight := -1) -> void:
	draw_string_outline(_font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UILayout.outline_for(-1), hud.OUTLINE)
	draw_string(_font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
