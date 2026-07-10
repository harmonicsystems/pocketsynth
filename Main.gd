extends Node2D

# PocketSynth v2 -- sample-playback pocket synthesizer for the R36S.
# MIDI in via MidiInput (UDP bridge), sound via Sampler, calm cream UI.
#
# v2 adds:
#  - "Can't Go Wrong" scale quantize: incoming notes snap to the nearest
#    tone of the selected key/scale (pentatonic default -- every key on the
#    keyboard sounds right, in any combination).
#  - Arpeggiator: held keys play as a pattern instead of sounding directly.
#
# Controls (pad -> key via godot.gptk):
#   D-pad L/R = instrument      D-pad U/D = volume
#   A (z) = test note           B (x) = quiet / panic
#   X (d) = arpeggiator on/off  Y (c) = cycle scale
#   L1/R1 (a/s) = key root down/up
#   L2/R2 (q/w) = arp tempo     Select (e) = arp pattern
#   Start (esc) = quit

const NOTE_NAMES = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

const SCALES = [
	{"name": "free play", "set": []},
	{"name": "penta major", "set": [0, 2, 4, 7, 9]},
	{"name": "penta minor", "set": [0, 3, 5, 7, 10]},
	{"name": "major", "set": [0, 2, 4, 5, 7, 9, 11]},
	{"name": "minor", "set": [0, 2, 3, 5, 7, 8, 10]},
]
const ARP_PATTERNS = ["up", "down", "up-down", "random"]
const ARP_TRACK_BASE = 1000  # sampler track ids for arp steps live above MIDI range

var scale_index = 1  # default: penta major
var key_root = 0     # C

var arp_on = false
var arp_bpm = 100
var arp_pattern = 0
var arp_acc = 0.0
var arp_step_i = 0
var arp_last_key = -1
var arp_sounding = -1  # sampler track id of the sounding arp note, -1 = none

var held_notes = {}  # original (played) pitch -> {"q": quantized pitch, "vel": velocity}

func _ready():
	randomize()
	$Midi.connect("note_on", self, "_on_note_on")
	$Midi.connect("note_off", self, "_on_note_off")
	$Midi.connect("state_changed", self, "_on_midi_state")
	$Midi.connect("disconnected", self, "_on_midi_disconnected")
	_refresh_hud()

# --- scale quantize ----------------------------------------------------------

func _requantize_held():
	# scale/root changed mid-hold: the arp (and the arp-off hand-back) must
	# pick up the new mapping. Sounding direct voices stay put -- notes
	# shouldn't bend under your fingers.
	for p in held_notes:
		held_notes[p]["q"] = quantize(p)
		$Viz.requantize(p, held_notes[p]["q"])

func quantize(pitch):
	var scale_set = SCALES[scale_index]["set"]
	if scale_set.empty():
		return pitch
	var rel = int(posmod(pitch - key_root, 12))
	for d in range(7):
		for s in [-d, d]:  # tie between neighbors resolves downward
			if scale_set.has(int(posmod(rel + s, 12))):
				return int(clamp(pitch + s, 0, 127))
	return pitch

# --- note flow ---------------------------------------------------------------

func _on_note_on(pitch, velocity):
	var q = quantize(pitch)
	var first_of_phrase = held_notes.empty()
	held_notes[pitch] = {"q": q, "vel": velocity}
	$Viz.press(pitch, q, velocity)
	if arp_on:
		if first_of_phrase:
			arp_acc = 60.0 / arp_bpm  # new phrase: first step fires immediately
	else:
		$Sampler.note_on(pitch, velocity, q)
		_show_note(q)

func _on_note_off(pitch):
	held_notes.erase(pitch)
	$Viz.release(pitch)
	if not arp_on:
		$Sampler.note_off(pitch)

func _show_note(q):
	$NoteName.text = "%s%d" % [NOTE_NAMES[int(posmod(q, 12))], int(q / 12) - 1]
	$NoteName.modulate.a = 1.0

func _panic():
	$Sampler.all_notes_off()
	$Viz.clear_all()
	held_notes.clear()
	arp_sounding = -1

func _on_midi_state(text):
	$Status.text = text

func _on_midi_disconnected():
	_panic()

# --- arpeggiator -------------------------------------------------------------

func _arp_step():
	var keys = held_notes.keys()
	keys.sort()
	var n = keys.size()
	var i = 0
	var pat = ARP_PATTERNS[arp_pattern]
	if pat == "up":
		i = arp_step_i % n
	elif pat == "down":
		i = n - 1 - (arp_step_i % n)
	elif pat == "up-down":
		if n <= 2:
			i = arp_step_i % n
		else:
			var cycle = 2 * n - 2
			var p = arp_step_i % cycle
			i = p if p < n else cycle - p
	else:  # random, avoiding an immediate repeat
		i = randi() % n
		if n > 1 and keys[i] == arp_last_key:
			i = (i + 1) % n
	arp_step_i += 1
	arp_last_key = keys[i]
	var e = held_notes[keys[i]]
	if arp_sounding != -1:
		$Sampler.note_off(arp_sounding)
	arp_sounding = ARP_TRACK_BASE + e["q"]
	$Sampler.note_on(arp_sounding, e["vel"], e["q"])
	$Viz.arp_step(arp_last_key)
	_show_note(e["q"])

func _toggle_arp():
	arp_on = not arp_on
	arp_step_i = 0
	if arp_on:
		# held keys hand over to the arp: silence their direct voices
		for p in held_notes:
			$Sampler.note_off(p)
		arp_acc = 60.0 / arp_bpm  # first step fires immediately
	else:
		# hand back: silence the arp voice, re-sound whatever is held
		if arp_sounding != -1:
			$Sampler.note_off(arp_sounding)
			arp_sounding = -1
		for p in held_notes:
			$Sampler.note_on(p, held_notes[p]["vel"], held_notes[p]["q"])

# --- main loop / controls ----------------------------------------------------

func _process(delta):
	if Input.is_action_just_pressed("ui_cancel"):
		get_tree().quit()
	if Input.is_action_just_pressed("ui_left"):
		$Sampler.next_instrument(-1)
		$Viz.set_mode($Sampler.instrument_index)
		_refresh_hud()
	if Input.is_action_just_pressed("ui_right"):
		$Sampler.next_instrument(1)
		$Viz.set_mode($Sampler.instrument_index)
		_refresh_hud()
	if Input.is_action_just_pressed("ui_up"):
		$Sampler.change_volume(3.0)
		_refresh_hud()
	if Input.is_action_just_pressed("ui_down"):
		$Sampler.change_volume(-3.0)
		_refresh_hud()

	if arp_on and not held_notes.empty():
		arp_acc += delta
		var step = 60.0 / arp_bpm
		while arp_acc >= step:
			arp_acc -= step
			_arp_step()
	elif arp_sounding != -1:
		$Sampler.note_off(arp_sounding)
		arp_sounding = -1

	if held_notes.empty() and $NoteName.modulate.a > 0.25:
		$NoteName.modulate.a = max(0.25, $NoteName.modulate.a - 0.8 * delta)

func _input(event):
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	match event.scancode:
		KEY_Z:
			_demo_note()
		KEY_X:
			_panic()
		KEY_D:
			_toggle_arp()
		KEY_C:
			scale_index = int(posmod(scale_index + 1, SCALES.size()))
			_requantize_held()
		KEY_A:
			key_root = int(posmod(key_root - 1, 12))
			_requantize_held()
		KEY_S:
			key_root = int(posmod(key_root + 1, 12))
			_requantize_held()
		KEY_Q:
			arp_bpm = int(clamp(arp_bpm - 10, 60, 180))
		KEY_W:
			arp_bpm = int(clamp(arp_bpm + 10, 60, 180))
		KEY_E:
			arp_pattern = int(posmod(arp_pattern + 1, ARP_PATTERNS.size()))
	_refresh_hud()

func _refresh_hud():
	$Instrument.text = "< %s >" % $Sampler.instrument_name()
	var steps = int(round(($Sampler.master_db + 30.0) / 3.0))  # 0..10
	var bar = ""
	for i in range(10):
		bar += "#" if i < steps else "-"
	$Volume.text = "volume %s" % bar
	var mode
	if SCALES[scale_index]["set"].empty():
		mode = "free play (no snap)"
	else:
		mode = "key %s · %s" % [NOTE_NAMES[key_root], SCALES[scale_index]["name"]]
	if arp_on:
		mode += "    arp: %s %d" % [ARP_PATTERNS[arp_pattern], arp_bpm]
	$Mode.text = mode

func _demo_note():
	# proves sound works with no keyboard attached
	_on_note_on(60, 96)
	yield(get_tree().create_timer(0.4), "timeout")
	_on_note_off(60)
