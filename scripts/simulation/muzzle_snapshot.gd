extends RefCounted
## Immutable-after-publication observation of the visible rigid rifle this tick.
var tick_id := -1
var transform := Transform3D.IDENTITY
var forward := Vector3.FORWARD
var valid := false
var raised := false
var source := "unbound"
var alignment_error := PI
var aim_limit := false

func authorizes(tick: int) -> bool:
	return valid and raised and tick == tick_id and transform.origin.is_finite() and forward.is_normalized()
