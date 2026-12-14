extends RefCounted
const FACETED := "res://assets/models/gustav_upgrade/gustav_faceted.glb"
const UPGRADE := "res://assets/models/gustav_upgrade/gustav_upgrade.glb"

static func selected() -> String:
	return FACETED if ResourceLoader.exists(FACETED) else UPGRADE
