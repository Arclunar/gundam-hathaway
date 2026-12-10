extends RefCounted
## 12-10 user: tunable Simulation-testbed parameters from tuning/sim_tuning.csv (columns: 参数,数值,说明).
## Edit the CSV (Excel "CSV UTF-8" is fine), then restart the test or press F7 / N - values are re-read
## whenever a unit is spawned. A missing file / key / bad number falls back to the built-in default.
const PATH := "res://tuning/sim_tuning.csv"
static var _values := {}
static var _stamp := -1

static func _load() -> void:
	var stamp := FileAccess.get_modified_time(PATH) if FileAccess.file_exists(PATH) else 0
	if stamp == _stamp: return
	_stamp = stamp
	_values.clear()
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null: return
	while not f.eof_reached():
		var row := f.get_csv_line()
		if row.size() < 2: continue
		var key := row[0].strip_edges().trim_prefix("\ufeff")
		if key == "" or key.begins_with("#") or key == "参数": continue
		var v := row[1].strip_edges()
		if v.is_valid_float(): _values[key] = v.to_float()
		else: push_warning("sim_tuning.csv: %s = '%s' is not a number, default used" % [key, v])

static func f(key: String, default: float) -> float:
	_load()
	return float(_values.get(key, default))

static func i(key: String, default: int) -> int:
	return int(round(f(key, float(default))))
