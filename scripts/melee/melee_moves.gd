extends RefCounted
## MEL-001 pose library. Directions are in the suit's own frame (x right, y up, -z forward); hand = shoulder -> palm
## in arm lengths, blade = where the saber points, twist / pitch / roll = torso degrees (left +, back +, left +).
const REST := {"hand": Vector3(-0.25, -0.85, -0.25), "blade": Vector3(-0.1, -0.5, -0.85), "twist": 0.0, "pitch": 0.0, "roll": 0.0, "legs": 0.0}
## Held low and behind while closing in.
const CARRY := {"hand": Vector3(-0.62, -0.45, 0.35), "blade": Vector3(-0.35, -0.15, 0.9), "twist": 22.0, "pitch": -16.0, "roll": 4.0, "legs": 1.0}
const FLAIL := {"hand": Vector3(-0.8, 0.35, -0.1), "blade": Vector3(-0.8, 0.5, 0.3), "twist": 16.0, "pitch": 18.0, "roll": 10.0, "legs": -0.8}
const GUARD := {"hand": Vector3(-0.2, -0.12, -0.62), "blade": Vector3(0.72, 0.62, -0.3), "twist": -8.0, "pitch": 5.0, "roll": 0.0, "legs": 0.5}
## windup, impact, follow-through
const CUTS := {
	"diagonal": [
		{"hand": Vector3(-0.62, 0.62, 0.2), "blade": Vector3(-0.45, 0.75, 0.48), "twist": 34.0, "pitch": 6.0, "roll": -6.0, "legs": 0.6},
		{"hand": Vector3(-0.1, 0.0, -0.95), "blade": Vector3(0.15, 0.1, -1.0), "twist": -8.0, "pitch": -8.0, "roll": 0.0, "legs": 1.0},
		{"hand": Vector3(0.38, -0.6, -0.55), "blade": Vector3(0.75, -0.6, -0.25), "twist": -30.0, "pitch": -14.0, "roll": 7.0, "legs": 0.8}],
	"sweep": [
		{"hand": Vector3(-0.85, 0.05, 0.2), "blade": Vector3(-0.8, 0.1, 0.6), "twist": 42.0, "pitch": -4.0, "roll": 8.0, "legs": 0.7},
		{"hand": Vector3(-0.15, 0.0, -0.95), "blade": Vector3(0.05, 0.03, -1.0), "twist": -4.0, "pitch": -6.0, "roll": 0.0, "legs": 1.0},
		{"hand": Vector3(0.6, -0.02, -0.55), "blade": Vector3(0.95, 0.05, 0.0), "twist": -40.0, "pitch": -6.0, "roll": -8.0, "legs": 0.7}],
	"backhand": [
		{"hand": Vector3(0.5, 0.12, -0.5), "blade": Vector3(0.9, 0.35, 0.2), "twist": -40.0, "pitch": -2.0, "roll": -6.0, "legs": 0.6},
		{"hand": Vector3(-0.1, 0.05, -0.95), "blade": Vector3(-0.1, 0.1, -1.0), "twist": -4.0, "pitch": -6.0, "roll": 0.0, "legs": 1.0},
		{"hand": Vector3(-0.85, 0.15, -0.25), "blade": Vector3(-0.92, 0.2, 0.15), "twist": 32.0, "pitch": -2.0, "roll": 8.0, "legs": 0.7}],
	"overhead": [
		{"hand": Vector3(-0.15, 0.95, 0.1), "blade": Vector3(0.0, 0.55, 0.85), "twist": 10.0, "pitch": 16.0, "roll": 0.0, "legs": -0.4},
		{"hand": Vector3(0.0, 0.12, -0.95), "blade": Vector3(0.05, 0.15, -1.0), "twist": -4.0, "pitch": -10.0, "roll": 0.0, "legs": 1.0},
		{"hand": Vector3(0.1, -0.75, -0.5), "blade": Vector3(0.1, -0.85, -0.4), "twist": -10.0, "pitch": -26.0, "roll": 0.0, "legs": 1.2}],
	"rising": [
		{"hand": Vector3(-0.45, -0.8, 0.15), "blade": Vector3(-0.3, -0.65, 0.6), "twist": 18.0, "pitch": -20.0, "roll": 6.0, "legs": 1.2},
		{"hand": Vector3(-0.1, -0.08, -0.95), "blade": Vector3(0.05, 0.0, -1.0), "twist": -4.0, "pitch": -4.0, "roll": 0.0, "legs": 0.8},
		{"hand": Vector3(0.12, 0.9, -0.3), "blade": Vector3(0.25, 0.9, 0.2), "twist": -18.0, "pitch": 14.0, "roll": -4.0, "legs": -0.5}],
	"thrust": [
		{"hand": Vector3(-0.42, -0.2, 0.25), "blade": Vector3(0.05, 0.0, -1.0), "twist": 34.0, "pitch": -8.0, "roll": 0.0, "legs": 0.8},
		{"hand": Vector3(0.1, 0.04, -0.98), "blade": Vector3(0.04, 0.0, -1.0), "twist": -24.0, "pitch": -14.0, "roll": 0.0, "legs": 1.2},
		{"hand": Vector3(0.1, 0.02, -0.9), "blade": Vector3(0.06, 0.0, -1.0), "twist": -20.0, "pitch": -12.0, "roll": 0.0, "legs": 1.0}],
}
## How the two blades cross in a bind, by cut. Both suits use the same line in their own frame, so facing each other
## the blades form an X; the last two are followed by a cut from the matching side.
const CROSS := {
	"diagonal": Vector3(0.58, 0.74, -0.34), "sweep": Vector3(0.86, 0.3, -0.42), "backhand": Vector3(-0.66, 0.62, -0.42),
	"overhead": Vector3(0.36, 0.86, -0.36), "rising": Vector3(0.74, -0.5, -0.45), "thrust": Vector3(0.5, 0.45, -0.74),
}

const Small := preload("res://scripts/melee/melee_moves_small.gd") # Messer and Gustav: whole-body poses

static func smooth(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

static func mix(a: Dictionary, b: Dictionary, k: float) -> Dictionary:
	var out := {}
	for key in a:
		if a[key] is Array:
			var parts := []
			for i in a[key].size(): parts.append(_between(a[key][i], b[key][i], k))
			out[key] = parts
		else: out[key] = _between(a[key], b[key], k)
	return out

static func _between(a: Variant, b: Variant, k: float) -> Variant:
	if not a is Vector3: return lerp(a, b, k)
	var u: Vector3 = a
	var v: Vector3 = b
	# along the arc, so the hand goes round the shoulder instead of through it
	var axis_ok := u.normalized().dot(v.normalized()) > -0.98
	return (u.normalized().slerp(v.normalized(), k) if axis_ok else u.lerp(v, k).normalized()) * lerpf(u.length(), v.length(), k)

## phase 0 windup, 1 impact, 2 follow-through.
static func cut(name: String, phase: float, small := false) -> Dictionary:
	var keys: Array = (Small.CUTS if small else CUTS)[name]
	return mix(keys[0], keys[1], clampf(phase, 0.0, 1.0)) if phase < 1.0 else mix(keys[1], keys[2], clampf(phase - 1.0, 0.0, 1.0))

## The cut that fits where the target is: from above, from below, from the side it slides to, straight on from far.
static func pick(local: Vector3, drift: Vector3, last: String) -> String:
	var d := local.normalized()
	var pool: Array[String] = ["diagonal", "sweep", "backhand", "overhead", "thrust", "rising"]
	if d.y < -0.35: pool = ["overhead", "diagonal"]
	elif d.y > 0.35: pool = ["rising", "thrust"]
	elif drift.x > 60.0: pool = ["sweep", "diagonal"]
	elif drift.x < -60.0: pool = ["backhand", "rising"]
	elif local.length() > 450.0: pool = ["thrust", "overhead", "diagonal"]
	pool.erase(last)
	return pool.pick_random()
