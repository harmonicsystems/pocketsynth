extends Node2D

# PocketSynth — sample-playback pocket synthesizer for the R36S.
# MIDI in via MidiInput (UDP bridge), sound via Sampler, calm cream UI.
#
# Controls: Left/Right = instrument, Up/Down = volume,
#           Z (A) = demo note, X (B) = all notes off, Esc (Start) = quit.

const NOTE_NAMES = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

var held_count = 0
var last_note_text = ""

func _ready():
	$Midi.connect("note_on", self, "_on_note_on")
	$Midi.connect("note_off", self, "_on_note_off")
	$Midi.connect("state_changed", self, "_on_midi_state")
	$Midi.connect("disconnected", self, "_on_midi_disconnected")
	_refresh_hud()

func _on_note_on(pitch, velocity):
	$Sampler.note_on(pitch, velocity)
	$Strip.press(pitch, velocity)
	held_count += 1
	last_note_text = _note_name(pitch)
	$NoteName.text = last_note_text
	$NoteName.modulate.a = 1.0

func _on_note_off(pitch):
	$Sampler.note_off(pitch)
	$Strip.release(pitch)
	held_count = int(max(0, held_count - 1))

func _on_midi_state(text):
	$Status.text = text

func _on_midi_disconnected():
	$Sampler.all_notes_off()
	$Strip.clear_all()
	held_count = 0

func _note_name(pitch):
	return "%s%d" % [NOTE_NAMES[int(posmod(pitch, 12))], int(pitch / 12) - 1]

func _refresh_hud():
	$Instrument.text = "< %s >" % $Sampler.instrument_name()
	var steps = int(round(($Sampler.master_db + 30.0) / 3.0))  # 0..10
	var bar = ""
	for i in range(10):
		bar += "#" if i < steps else "-"
	$Volume.text = "volume %s" % bar

func _process(delta):
	if Input.is_action_just_pressed("ui_cancel"):
		get_tree().quit()
	if Input.is_action_just_pressed("ui_left"):
		$Sampler.next_instrument(-1)
		_refresh_hud()
	if Input.is_action_just_pressed("ui_right"):
		$Sampler.next_instrument(1)
		_refresh_hud()
	if Input.is_action_just_pressed("ui_up"):
		$Sampler.change_volume(3.0)
		_refresh_hud()
	if Input.is_action_just_pressed("ui_down"):
		$Sampler.change_volume(-3.0)
		_refresh_hud()
	# big note name fades gently once nothing is held
	if held_count == 0 and $NoteName.modulate.a > 0.25:
		$NoteName.modulate.a = max(0.25, $NoteName.modulate.a - 0.8 * delta)

func _input(event):
	if event is InputEventKey and event.pressed and not event.echo:
		if event.scancode == KEY_Z:
			_demo_note()
		elif event.scancode == KEY_X:
			$Sampler.all_notes_off()
			$Strip.clear_all()
			held_count = 0

func _demo_note():
	# proves sound works with no keyboard attached
	_on_note_on(60, 96)
	yield(get_tree().create_timer(0.4), "timeout")
	_on_note_off(60)
