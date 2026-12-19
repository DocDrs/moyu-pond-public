## Shared approved activity boundary: night is 20:00 through 06:00.
class_name PondClock
extends RefCounted

static func is_night(hour: float) -> bool:
	var local := fposmod(hour,24.0)
	return local>=20.0 or local<6.0

static func activity(hour: float) -> String:
	return "nocturnal" if is_night(hour) else "diurnal"
