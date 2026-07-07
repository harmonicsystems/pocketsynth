extends Node

# Sample-playback synth: a pool of AudioStreamPlayers, one per voice.
# Each instrument ships one WAV every 6 semitones (n24.wav .. n102.wav);
# a note picks the nearest sample and pitch_scales it (max +/-3 semitones,
# so stretch artifacts stay inaudible). Velocity maps to volume.

const NUM_VOICES = 10
const RELEASE_DB_PER_SEC = 150.0
const SILENCE_DB = -60.0

const INSTRUMENTS = ["keys", "marimba", "pad"]

var instrument_index = 0
var master_db = -6.0

var _streams = {}       # instrument name -> { midi_note -> AudioStream }
var _sample_notes = []  # sorted midi notes that have samples
var _voices = []        # { player, pitch, releasing, stamp }
var _stamp = 0

func _ready():
	for m in range(24, 103, 6):
		_sample_notes.append(m)
	for name in INSTRUMENTS:
		var dict = {}
		for m in _sample_notes:
			var stream = load("res://samples/%s/n%d.wav" % [name, m])
			if stream != null:
				dict[m] = stream
		_streams[name] = dict
	for _i in range(NUM_VOICES):
		var p = AudioStreamPlayer.new()
		add_child(p)
		_voices.append({"player": p, "pitch": -1, "releasing": false, "stamp": 0})

func instrument_name():
	return INSTRUMENTS[instrument_index]

func next_instrument(step):
	instrument_index = int(posmod(instrument_index + step, INSTRUMENTS.size()))

func change_volume(delta_db):
	master_db = clamp(master_db + delta_db, -30.0, 0.0)

func note_on(pitch, velocity, sound_pitch = -1):
	# `pitch` is the tracking id note_off will use (the key actually pressed);
	# `sound_pitch` is what to sound (differs when scale-quantized or arp'd).
	var sp = sound_pitch if sound_pitch >= 0 else pitch
	var dict = _streams[instrument_name()]
	if dict.empty():
		return
	var nearest = _sample_notes[0]
	for m in _sample_notes:
		if abs(m - sp) < abs(nearest - sp):
			nearest = m
	if not dict.has(nearest):
		return
	var v = _pick_voice()
	_stamp += 1
	v["pitch"] = pitch
	v["releasing"] = false
	v["stamp"] = _stamp
	var vel = clamp(velocity / 127.0, 0.0, 1.0)
	var loudness = 0.25 + 0.75 * pow(vel, 1.5)
	v["player"].stream = dict[nearest]
	v["player"].pitch_scale = pow(2.0, (sp - nearest) / 12.0)
	v["player"].volume_db = master_db + linear2db(loudness)
	v["player"].play()

func note_off(pitch):
	for v in _voices:
		if v["pitch"] == pitch and not v["releasing"]:
			v["releasing"] = true

func all_notes_off():
	for v in _voices:
		if v["player"].playing:
			v["releasing"] = true

func _pick_voice():
	# free voice first, else steal the oldest
	var oldest = _voices[0]
	for v in _voices:
		if not v["player"].playing:
			return v
		if v["stamp"] < oldest["stamp"]:
			oldest = v
	return oldest

func _process(delta):
	for v in _voices:
		if v["releasing"] and v["player"].playing:
			v["player"].volume_db -= RELEASE_DB_PER_SEC * delta
			if v["player"].volume_db <= SILENCE_DB:
				v["player"].stop()
				v["releasing"] = false
				v["pitch"] = -1
		elif not v["player"].playing and v["pitch"] != -1:
			# sample decayed to its natural end
			v["pitch"] = -1
			v["releasing"] = false
