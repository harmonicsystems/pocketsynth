#!/bin/bash
# PocketSynth (Godot 3.5.2) — PortMaster launcher for Pink/ArkOS (RK3326).
#
# Runs the sampler synth with the MIDI bridge: midi_bridge.sh reads raw MIDI
# from /dev/snd/midiC*D* (Korg microKEY2 etc.) and forwards it to the game
# over UDP 127.0.0.1:9000, because FRT has no MIDI driver.
# Uses PortMaster's shared frt_3.5.2 runtime bundled next to the game.

# --- resolve our own location FIRST (never depends on control.txt) ------------
HERE="$(dirname "$(readlink -f "$0")")"
GAMEDIR="$HERE/pocketsynth"
mkdir -p "$GAMEDIR"
: > "$GAMEDIR/log.txt"
exec > >(tee "$GAMEDIR/log.txt") 2>&1
set -x
trap 'sync' EXIT

XDG_DATA_HOME=${XDG_DATA_HOME:-$HOME/.local/share}

# --- locate the PortMaster control folder (ArkOS keeps it under tools/) --------
controlfolder=""
for d in \
  "/opt/system/Tools/PortMaster" \
  "/opt/tools/PortMaster" \
  "$XDG_DATA_HOME/PortMaster" \
  "/roms/ports/PortMaster" \
  "/roms/tools/PortMaster" \
  "/roms2/ports/PortMaster" \
  "/roms2/tools/PortMaster"; do
  [ -d "$d" ] && controlfolder="$d" && break
done

if [ -z "$controlfolder" ] || [ ! -f "$controlfolder/control.txt" ]; then
  echo "ERROR: PortMaster control.txt not found."
  sleep 8; exit 1
fi

source "$controlfolder/control.txt"
[ -f "$controlfolder/mod_${CFW_NAME}.txt" ] && source "$controlfolder/mod_${CFW_NAME}.txt"

get_controls

cd "$GAMEDIR" || { echo "ERROR: cannot cd $GAMEDIR"; sleep 8; exit 1; }

# --- FRT runtime: bundled next to the game, PortMaster libs as fallback --------
runtime="frt_3.5.2"
godot_file=""
for cand in \
  "$GAMEDIR/${runtime}.squashfs" \
  "$controlfolder/libs/${runtime}.squashfs" \
  "/roms/tools/PortMaster/libs/${runtime}.squashfs" \
  "/roms2/tools/PortMaster/libs/${runtime}.squashfs" \
  "/roms/ports/PortMaster/libs/${runtime}.squashfs"; do
  [ -f "$cand" ] && godot_file="$cand" && break
done
if [ -z "$godot_file" ]; then
  echo "ERROR: ${runtime}.squashfs not found."
  sleep 8; exit 1
fi

godot_dir="$HOME/godot"
$ESUDO mkdir -p "$godot_dir"
$ESUDO umount "$godot_file" 2>/dev/null
$ESUDO mount "$godot_file" "$godot_dir"
PATH="$godot_dir:$PATH"

export FRT_NO_EXIT_SHORTCUTS=1
$ESUDO chmod 666 /dev/uinput 2>/dev/null

# --- audio: pin output to the INTERNAL sound card -----------------------------
# The microKEY2 enumerates as a USB-Audio class device (USB-MIDI is a subclass),
# so ArkOS's USB-DAC auto-switch routes sound to the keyboard (which has no
# speakers) and the volume UI reads 0%. Find the first non-USB card, point
# SDL straight at it (bypassing the ALSA 'default' route), and restore its
# mixer levels. Control names vary per kernel, so try the common ones.
CARD_ID=$(grep -v -i 'usb' /proc/asound/cards | awk -F'[][]' 'NF>1{gsub(/ /,"",$2); print $2; exit}')
CARD_ID=${CARD_ID:-0}
export SDL_AUDIODRIVER=alsa
export AUDIODEV="plughw:CARD=${CARD_ID}"
$ESUDO amixer -c "$CARD_ID" sset 'Playback Path' SPK_HP 2>/dev/null \
  || $ESUDO amixer -c "$CARD_ID" sset 'Playback Path' SPK 2>/dev/null
for ctl in 'Master' 'PCM' 'Playback' 'Speaker' 'Headphone'; do
  $ESUDO amixer -c "$CARD_ID" sset "$ctl" 90% unmute 2>/dev/null
done

# MIDI bridge: rawmidi -> UDP 127.0.0.1:9000. Run as root so the root:audio
# 0660 device node is readable and hot-plugged nodes get chmod'd.
$ESUDO chmod 666 /dev/snd/midiC*D* 2>/dev/null
$ESUDO pkill -f midi_bridge 2>/dev/null
$ESUDO /bin/bash "$GAMEDIR/midi_bridge.sh" &
sync

# pad -> keyboard: d-pad = arrows, A = Z (test note), B = X (quiet), Start = Esc
$GPTOKEYB "$runtime" -c "$GAMEDIR/godot.gptk" &

sync
SDL_GAMECONTROLLERCONFIG="$sdl_controllerconfig" "$runtime" $GODOT_OPTS --main-pack "$GAMEDIR/game.pck"
sync

$ESUDO kill -9 "$(pgrep -f gptokeyb)" 2>/dev/null
$ESUDO pkill -f midi_bridge 2>/dev/null
$ESUDO pkill -f "od -An -v -tu1" 2>/dev/null
$ESUDO umount "$godot_file" 2>/dev/null
