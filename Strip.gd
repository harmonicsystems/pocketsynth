extends Node2D

# Soft note visualization: one gentle circle per key press, positioned by
# pitch along a horizontal strip, fading out slowly after release.
# Low-stimulation by design: muted terracotta on cream, no flashing.

const LOW_PITCH = 21
const HIGH_PITCH = 108
const STRIP_LEFT = 40.0
const STRIP_RIGHT = 600.0
const BASE_COLOR = Color(0.72, 0.45, 0.33)  # muted terracotta
const FADE_PER_SEC = 1.4

var _glow = {}  # pitch -> {"alpha": float, "held": bool, "vel": float}

func press(pitch, velocity):
	_glow[pitch] = {"alpha": 1.0, "held": true, "vel": velocity / 127.0}
	update()

func release(pitch):
	if _glow.has(pitch):
		_glow[pitch]["held"] = false

func clear_all():
	for pitch in _glow:
		_glow[pitch]["held"] = false

func _process(delta):
	var dirty = false
	var gone = []
	for pitch in _glow:
		var g = _glow[pitch]
		if not g["held"]:
			g["alpha"] -= FADE_PER_SEC * delta
			dirty = true
			if g["alpha"] <= 0.0:
				gone.append(pitch)
	for pitch in gone:
		_glow.erase(pitch)
	if dirty:
		update()

func _draw():
	# faint guide line
	draw_line(Vector2(STRIP_LEFT, 0), Vector2(STRIP_RIGHT, 0), Color(0.8, 0.75, 0.68), 2.0)
	for pitch in _glow:
		var g = _glow[pitch]
		var f = clamp(float(pitch - LOW_PITCH) / float(HIGH_PITCH - LOW_PITCH), 0.0, 1.0)
		var x = lerp(STRIP_LEFT, STRIP_RIGHT, f)
		var radius = 10.0 + 14.0 * g["vel"]
		var col = BASE_COLOR
		col.a = 0.65 * clamp(g["alpha"], 0.0, 1.0)
		draw_circle(Vector2(x, 0), radius, col)
