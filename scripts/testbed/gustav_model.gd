extends RefCounted
const FACETED := "res://assets/models/gustav_upgrade/gustav_faceted.glb"
const UPGRADE := "res://assets/models/gustav_upgrade/gustav_upgrade.glb"

static func selected() -> String:
	return FACETED if ResourceLoader.exists(FACETED) else UPGRADE

## 12-23: outer leg plates that the source rig hung on the skirt bones: they stay in the air when the leg moves.
## Moved to the leg here, the model file is untouched.
const LOOSE := {"tripo_part_171": ["Skirt.R", "Shin.R"], "tripo_part_172": ["Skirt.L", "Shin.L"], "tripo_part_104": ["SkirtF.L", "Thigh.L"]}
static var _seated := {} # part -> Skin

static func seat_plates(root: Node, sk: Skeleton3D) -> void:
	for part: String in LOOSE:
		var m := root.find_child(part, true, false) as MeshInstance3D
		if m == null or m.skin == null: continue
		if not _seated.has(part):
			var skin: Skin = m.skin.duplicate()
			var at := {}
			for i in skin.get_bind_count():
				var bone := str(skin.get_bind_name(i))
				at[bone if bone != "" else sk.get_bone_name(skin.get_bind_bone(i))] = i
			if not at.has_all(LOOSE[part]): continue
			var from: int = at[LOOSE[part][0]]
			var to: int = at[LOOSE[part][1]]
			skin.set_bind_pose(from, skin.get_bind_pose(to))
			skin.set_bind_bone(from, skin.get_bind_bone(to))
			skin.set_bind_name(from, skin.get_bind_name(to))
			_seated[part] = skin
		m.skin = _seated[part]
