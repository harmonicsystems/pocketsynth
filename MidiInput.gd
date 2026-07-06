extends Node

# MIDI input via the launcher-side bridge (midi_bridge.sh).
#
# FRT has no MIDI driver and Godot 3 can't open /dev/snd char devices, so the
# bridge reads /dev/snd/midiC*D* and forwards raw bytes as UDP datagrams to
# 127.0.0.1:9000 (space-separated decimal byte values, or status words like
# WAITING / START <dev> / NOPERM <dev>). Proven end-to-end on the device.

signal note_on(pitch, velocity)
signal note_off(pitch)
signal state_changed(text)
signal disconnected

const UDP_PORT = 9000

var udp = PacketPeerUDP.new()
var listening = false
var keyboard_seen = false

# MIDI parser state (running status supported)
var _status_byte = 0
var _data_bytes = []

func _ready():
	listening = udp.listen(UDP_PORT, "127.0.0.1") == OK
	emit_signal("state_changed", "waiting for keyboard" if listening else "UDP listen failed")

func _process(_delta):
	while udp.get_available_packet_count() > 0:
		var line = udp.get_packet().get_string_from_utf8().strip_edges()
		if line == "":
			continue
		if line.substr(0, 1).is_valid_integer():
			# one datagram = one od output line = 1+ space-separated byte values
			for tok in line.split(" ", false):
				if tok.is_valid_integer():
					_feed_byte(tok.to_int())
			if not keyboard_seen:
				keyboard_seen = true
				emit_signal("state_changed", "keyboard connected")
		elif line.begins_with("START"):
			keyboard_seen = true
			_reset_parser()
			emit_signal("state_changed", "keyboard connected")
		elif line.begins_with("STOP") or line.begins_with("WAITING"):
			if keyboard_seen:
				# unplugged mid-note: note_offs will never arrive
				emit_signal("disconnected")
			keyboard_seen = false
			_reset_parser()
			emit_signal("state_changed", "waiting for keyboard")
		elif line.begins_with("NOPERM"):
			emit_signal("state_changed", "keyboard found, permission problem")

func _reset_parser():
	_status_byte = 0
	_data_bytes = []

func _feed_byte(b):
	if b >= 0xF8:
		return  # real-time bytes (clock, active sensing) -- ignore
	if b >= 0x80:
		_status_byte = b
		_data_bytes = []
		return
	if _status_byte == 0:
		return  # data byte before any status -- discard
	_data_bytes.append(b)
	var kind = _status_byte >> 4
	var need = 1 if (kind == 0xC or kind == 0xD) else 2
	if _data_bytes.size() >= need:
		_handle_message(kind, _data_bytes)
		_data_bytes = []  # keep _status_byte: running status

func _handle_message(kind, data):
	if kind == 0x9 and data[1] > 0:
		emit_signal("note_on", data[0], data[1])
	elif kind == 0x8 or (kind == 0x9 and data[1] == 0):
		emit_signal("note_off", data[0])
	# CC / pitch bend / program change ignored for now
