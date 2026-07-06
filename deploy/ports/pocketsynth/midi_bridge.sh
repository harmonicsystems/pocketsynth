#!/bin/bash
# midi_bridge.sh — read raw MIDI bytes from the first /dev/snd/midiC*D* device
# and forward them (one decimal byte per line/datagram) to UDP 127.0.0.1:9000,
# where the Godot scene picks them up with PacketPeerUDP.
#
# FRT has no MIDI driver, and Godot 3 can't open char devices, so this bridge
# IS the MIDI input path. Run as root (launcher uses $ESUDO) so the 0660
# root:audio rawmidi node is readable and hot-plugged nodes can be chmod'd.
#
# Only ONE process may read a rawmidi device — nothing else (cat/amidi) may
# touch it while this runs.
#
# Optional arg: an explicit device path (used for desktop testing).

PORT=9000
FORCED_DEV="$1"

# stdbuf keeps od's stdout unbuffered so notes arrive with no latency;
# fall back to plain od if missing (only affects buffering, not correctness).
STDBUF=""
command -v stdbuf >/dev/null 2>&1 && STDBUF="stdbuf -o0 -i0"

# -w1 (one byte per output line) is GNU-od only; it matters on a live char
# device so a 3-byte note isn't stuck waiting to fill od's default 16-byte
# line. BSD od (dev testing on macOS) lacks it -- detect and degrade.
W1="-w1"
od -An -v -tu1 -w1 </dev/null >/dev/null 2>&1 || W1=""

while true; do
  dev=""
  if [ -n "$FORCED_DEV" ]; then
    [ -e "$FORCED_DEV" ] && dev="$FORCED_DEV"
  else
    for d in /dev/snd/midiC*D*; do
      [ -e "$d" ] && dev="$d" && break
    done
  fi

  exec 3>/dev/udp/127.0.0.1/$PORT || { sleep 2; continue; }

  if [ -z "$dev" ]; then
    echo "WAITING" >&3
    exec 3>&-
    sleep 2
    continue
  fi

  chmod 666 "$dev" 2>/dev/null
  if [ ! -r "$dev" ]; then
    echo "NOPERM $dev" >&3
    exec 3>&-
    sleep 2
    continue
  fi

  echo "START $dev" >&3
  # od: unsigned decimal bytes, one per line with -w1, unbuffered; blocks until
  # bytes arrive. Exits when the device disappears (unplug) -> outer loop
  # resumes waiting. Each line (1+ space-separated byte values) = 1 datagram.
  $STDBUF od -An -v -tu1 $W1 "$dev" 2>/dev/null | while read -r line; do
    [ -n "$line" ] && echo "$line" >&3
  done
  echo "STOP $dev" >&3
  exec 3>&-
  sleep 1
done
