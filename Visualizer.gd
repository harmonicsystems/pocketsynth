extends Node2D

# Visualizer -- three abstract sound-scenes, one per instrument:
#   keys    -> RIPPLES: notes drop stones in a pond; rings spread and fade
#   marimba -> WHEEL:   12 pitch classes on a circle; chords draw geometry
#   pad     -> ORBITS:  held notes orbit a warm sun; the arp step flashes
# Notes are keyed by the ORIGINAL played pitch (id) so releases always match;
# the QUANTIZED pitch (q) decides position/color -- same convention as Sampler.
# All drawing is _draw() primitives -- safe for the RK3326 GPU budget.

const MODE_RIPPLES = 0
const MODE_WHEEL = 1
const MODE_ORBITS = 2

const TERRA = Color(0.72, 0.45, 0.33)
const INK_SOFT = Color(0.6, 0.53, 0.46)
const BODY_COLORS = [
	Color(0.49, 0.58, 0.68),  # dusk blue
	Color(0.56, 0.64, 0.51),  # sage
	Color(0.79, 0.64, 0.34),  # ochre
	Color(0.66, 0.54, 0.62),  # mauve
]

const WHEEL_CENTER = Vector2(320, 240)
const WHEEL_RADIUS = 118.0
const ORBIT_CENTER = Vector2(320, 235)

var mode = MODE_RIPPLES
var held = {}       # id -> {"q", "vel" (0..1), "t" (ripple re-emit timer)}
var ripples = []    # {"pos", "r", "alpha", "speed"}
var wheel = []      # 12 intensities, 0..1
var bodies = {}     # id -> orbit body {"q","vel","rx","ry","angle","speed","flash"}
var fading = []     # released orbit bodies, alpha winding down
var time_passed = 0.0

var _unit = []      # precomputed unit-circle points for ellipse strokes

func _ready():
	for i in range(25):
		var a = TAU * i / 24.0
		_unit.append(Vector2(cos(a), sin(a)))
	for _i in range(12):
		wheel.append(0.0)

func set_mode(m):
	if m == mode:
		return
	mode = m
	ripples.clear()
	bodies.clear()
	fading.clear()
	for i in range(12):
		wheel[i] = 0.0
	for id in held:
		_enter(id)  # re-seed current holds into the new scene
	update()

func press(id, q, velocity):
	held[id] = {"q": q, "vel": clamp(velocity / 127.0, 0.0, 1.0), "t": 0.0}
	_enter(id)

func release(id):
	if mode == MODE_ORBITS and bodies.has(id):
		var b = bodies[id]
		b["alpha"] = 1.0
		fading.append(b)
		bodies.erase(id)
	held.erase(id)

func arp_step(id):
	if not held.has(id):
		return
	var h = held[id]
	if mode == MODE_RIPPLES:
		_spawn_ripple(h["q"], h["vel"], 0.5)
	elif mode == MODE_WHEEL:
		wheel[int(posmod(h["q"], 12))] = 1.0
	elif bodies.has(id):
		bodies[id]["flash"] = 1.0

func requantize(id, q):
	# scale/root changed mid-hold: adopt the new quantized pitch so the wheel
	# lights the right class and arp flashes match the sound. Orbit geometry
	# (rx/ry/angle) deliberately stays put -- bodies don't jump mid-orbit.
	if held.has(id):
		held[id]["q"] = q
	if bodies.has(id):
		bodies[id]["q"] = q

func clear_all():
	for id in held:
		if mode == MODE_ORBITS and bodies.has(id):
			var b = bodies[id]
			b["alpha"] = 1.0
			fading.append(b)
	bodies.clear()
	held.clear()

func _enter(id):
	var h = held[id]
	if mode == MODE_RIPPLES:
		_spawn_ripple(h["q"], h["vel"], 1.0)
	elif mode == MODE_WHEEL:
		wheel[int(posmod(h["q"], 12))] = 1.0
	else:
		var rx = lerp(205.0, 42.0, clamp((h["q"] - 24.0) / 78.0, 0.0, 1.0))
		bodies[id] = {
			"q": h["q"], "vel": h["vel"],
			"rx": rx, "ry": rx * 0.62,
			"angle": float(posmod(id * 47, 360)) * TAU / 360.0,
			"speed": 0.9 * pow(60.0 / rx, 0.8),  # smaller orbits run faster
			"flash": 0.0,
		}

func _spawn_ripple(q, vel, scale):
	var f = clamp((q - 21.0) / 87.0, 0.0, 1.0)
	ripples.append({
		"pos": Vector2(lerp(50.0, 590.0, f), 150.0 + float(posmod(q * 37, 170))),
		"r": 4.0 + 10.0 * vel * scale,
		"alpha": 0.85 * scale,
		"speed": 40.0 + 35.0 * vel,
	})
	while ripples.size() > 36:
		ripples.pop_front()

func _process(delta):
	time_passed += delta
	var busy = false

	if mode == MODE_RIPPLES:
		for i in range(ripples.size() - 1, -1, -1):
			var rp = ripples[i]
			rp["r"] += rp["speed"] * delta
			rp["alpha"] -= 0.45 * delta
			if rp["alpha"] <= 0.0:
				ripples.remove(i)
		for id in held:
			held[id]["t"] += delta
			if held[id]["t"] > 0.9:  # sustained notes keep gently rippling
				held[id]["t"] = 0.0
				_spawn_ripple(held[id]["q"], held[id]["vel"] * 0.5, 0.6)
		busy = not ripples.empty() or not held.empty()

	elif mode == MODE_WHEEL:
		for i in range(12):
			if wheel[i] > 0.0:
				wheel[i] = max(0.0, wheel[i] - 0.8 * delta)
				busy = true
		for id in held:  # held notes stay lit
			wheel[int(posmod(held[id]["q"], 12))] = 1.0
			busy = true

	else:
		for id in bodies:
			var b = bodies[id]
			b["angle"] += b["speed"] * delta
			b["flash"] = max(0.0, b["flash"] - 3.0 * delta)
		for i in range(fading.size() - 1, -1, -1):
			fading[i]["angle"] += fading[i]["speed"] * delta
			fading[i]["alpha"] -= 1.2 * delta
			if fading[i]["alpha"] <= 0.0:
				fading.remove(i)
		busy = not bodies.empty() or not fading.empty()

	if busy:
		update()

func _draw():
	if mode == MODE_RIPPLES:
		for rp in ripples:
			var c = TERRA
			c.a = clamp(rp["alpha"], 0.0, 1.0) * 0.7
			draw_arc(rp["pos"], rp["r"], 0, TAU, 32, c, 2.0)
			c.a *= 0.4
			draw_arc(rp["pos"], rp["r"] * 0.62, 0, TAU, 24, c, 1.5)

	elif mode == MODE_WHEEL:
		var pts = []
		for k in range(12):
			pts.append(WHEEL_CENTER + Vector2(cos(-PI / 2 + k * TAU / 12.0), sin(-PI / 2 + k * TAU / 12.0)) * WHEEL_RADIUS)
		var ring = INK_SOFT
		ring.a = 0.3
		draw_arc(WHEEL_CENTER, WHEEL_RADIUS, 0, TAU, 48, ring, 2.0)
		# chord shape through the lit classes
		var active = []
		for k in range(12):
			if wheel[k] > 0.15:
				active.append(k)
		if active.size() >= 2:
			var avg = 0.0
			var poly = []
			for k in active:
				poly.append(pts[k])
				avg += wheel[k]
			avg /= active.size()
			var fill = TERRA
			if active.size() >= 3:
				fill.a = 0.16 * avg
				draw_colored_polygon(PoolVector2Array(poly), fill)
			var edge = TERRA
			edge.a = 0.55 * avg
			for i in range(poly.size()):
				draw_line(poly[i], poly[int(posmod(i + 1, poly.size()))], edge, 2.0)
		for k in range(12):
			var v = wheel[k]
			var dot = INK_SOFT
			dot.a = 0.5
			draw_circle(pts[k], 4.0, dot)
			if v > 0.0:
				var lit = TERRA
				lit.a = 0.35 + 0.65 * v
				draw_circle(pts[k], 4.0 + 5.0 * v, lit)

	else:
		var sun = TERRA
		sun.a = 0.75
		draw_circle(ORBIT_CENTER, 15.0 + 2.0 * sin(time_passed * 1.3), sun)
		for id in bodies:
			_draw_body(bodies[id], 1.0)
		for b in fading:
			_draw_body(b, b["alpha"])

func _draw_body(b, alpha):
	var track = INK_SOFT
	track.a = 0.22 * alpha
	var pts = []
	for u in _unit:
		pts.append(ORBIT_CENTER + Vector2(u.x * b["rx"], u.y * b["ry"]))
	draw_polyline(PoolVector2Array(pts), track, 1.0)
	var pos = ORBIT_CENTER + Vector2(cos(b["angle"]) * b["rx"], sin(b["angle"]) * b["ry"])
	var col = BODY_COLORS[int(posmod(b["q"], BODY_COLORS.size()))]
	col.a = alpha
	draw_circle(pos, 4.0 + 5.0 * b["vel"] + 4.0 * b["flash"], col)
	if b["flash"] > 0.0:
		var halo = TERRA
		halo.a = 0.5 * b["flash"] * alpha
		draw_arc(pos, 12.0 + 6.0 * b["flash"], 0, TAU, 24, halo, 2.0)
