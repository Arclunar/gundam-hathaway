extends RefCounted
## A bounded set of channels for a cloud or a wreck trail. Coordinates are
## relative to the plume origin so advection never accumulates rounding error.
const LIMIT := 3
const RISE := 0.16
const HOLD := 0.45

static func opening(path: Array, now: float) -> float:
	var rise := lerpf(path[5], 1.0, smoothstep(0.0, RISE, now-path[2]))
	return rise * (1.0-smoothstep(HOLD, path[4], now-path[3]))

# Each entry is [start, end, opened, last contact, recovery, initial opening,
# radius, colour sign]. Replace whole entries so past movie samples stay immutable.
static func touch(paths: Array, a: Vector3, b: Vector3, now: float, radius: float, seed_value: float, pink: bool) -> void:
	var direction := a.direction_to(b)
	var best := -1
	var error := radius*0.42
	for i in paths.size():
		var path: Array = paths[i]
		var axis: Vector3 = path[0].direction_to(path[1])
		if absf(direction.dot(axis)) < 0.993: continue
		var mid: Vector3 = (path[0]+path[1])*0.5
		var offset := (mid-a).cross(direction).length()
		if offset >= error: continue
		# Finite segments, not infinite rays. A gap between two disconnected
		# passes must not hollow out the intervening smoke.
		var lo := direction.dot(path[0]-a)
		var hi := direction.dot(path[1]-a)
		if minf(lo,hi) > a.distance_to(b)+radius or maxf(lo,hi) < -radius: continue
		best = i
		error = offset
	if best >= 0:
		var old: Array = paths[best]
		var axis: Vector3 = old[0].direction_to(old[1])
		var da := axis.dot(a-old[0])
		var db := axis.dot(b-old[0])
		# A moving beam reports just its tail and tip. Never shorten the
		# previous span when the final segment leaves the cloud.
		var start: Vector3 = old[0]+axis*minf(0.0,minf(da,db))
		var end: Vector3 = old[0]+axis*maxf(old[0].distance_to(old[1]),maxf(da,db))
		var reopen: bool = now-old[3] > HOLD
		paths[best] = [start,end,now if reopen else old[2],now,old[4],
			opening(old,now) if reopen else old[5],maxf(radius,old[6]),old[7]]
	elif paths.size() < LIMIT:
		var recovery := 8.0+4.0*fposmod(seed_value+now*0.381966,1.0)
		paths.append([a,b,now,now,recovery,0.0,radius,-1.0 if pink else 1.0])

static func expire(paths: Array, now: float) -> void:
	for i in range(paths.size()-1,-1,-1):
		if now-paths[i][3] >= paths[i][4]: paths.remove_at(i)
