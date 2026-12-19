class_name TailFlipSwim
extends RefCounted

## Original visual controller: fast abdominal flexion produces backward thrust;
## slower extension occurs during drag-driven coasting. Not a physics-engine port.
const PERIOD := 0.46
const POWER := 0.10
const HOLD := 0.14
const EXTENDED := 0.36
var active := false
var curl := 0.0
var velocity := 0.0
var elapsed := 0.0
var remaining := 0
var completed := 0

func start(strokes: int = 1) -> void:
	active = true
	curl = 0.0
	velocity = 0.0
	elapsed = 0.0
	remaining = maxi(1,strokes)
	completed = 0

func stop() -> void:
	active = false
	curl = 0.0
	velocity = 0.0
	remaining = 0

static func smooth01(t: float) -> float:
	t = clampf(t,0.0,1.0)
	return t*t*t*(10.0+t*(-15.0+6.0*t))

func advance(dt: float) -> float:
	var distance := 0.0
	var budget := maxf(0.0,dt)
	while active and budget>0.000001:
		var h := minf(budget,1.0/240.0)
		if remaining>0: h = minf(h,PERIOD-elapsed)
		var t := elapsed+h*0.5
		var acceleration := 820.0*sin(PI*t/POWER) if remaining>0 and t<POWER else 0.0
		var drag := 3.8 if remaining>0 else 7.0
		var decay := exp(-drag*h)
		var before := velocity
		velocity = velocity*decay+acceleration/drag*(1.0-decay)
		distance += (before+velocity)*0.5*h
		budget -= h
		elapsed += h
		if remaining>0:
			curl = smooth01(elapsed/POWER) if elapsed<POWER else 1.0 if elapsed<HOLD else 1.0-smooth01((elapsed-HOLD)/(EXTENDED-HOLD))
			if elapsed>=PERIOD-0.000001:
				remaining -= 1
				completed += 1
				elapsed = 0.0
				curl = 0.0
		elif velocity<0.2: stop()
	return distance
