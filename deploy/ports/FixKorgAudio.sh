#!/bin/bash
# FixKorgAudio.sh — one-time ArkOS system tweak. Run it once from the Ports
# menu (with or without the Korg plugged in); safe to run again; delete it
# from ports/ afterward if you like.
#
# Problem: ArkOS's USB-DAC support has no playback-capability check —
# /etc/udev/rules.d/20-usb-alsa.rules symlinks ANY USB sound-class card to
# /dev/snd/controlC7, and a root cron script (checknswitchforusbdac.sh) then
# rewrites the system-wide ALSA default to that card every second. A MIDI-only
# keyboard like the Korg microKEY2 registers as a USB sound card with no
# speakers, so ALL system audio goes silent and the volume UI reads 0%.
#
# Fix: udev rules use plain assignment for SYMLINK, so a later-named rule
# wins. Exempt Korg devices (USB vendor id 0944) from the symlink — the
# watcher script then never triggers for them. Real USB DACs keep working.

RULE_FILE=/etc/udev/rules.d/21-usbdac-ignore-korg.rules

sudo tee "$RULE_FILE" >/dev/null <<'EOF'
# Exempt Korg (idVendor 0944) MIDI keyboards from the USB-DAC auto-switch
# (20-usb-alsa.rules). They are MIDI-only "sound cards" with no playback.
KERNEL=="controlC[0-9]*", SUBSYSTEMS=="usb", ATTRS{idVendor}=="0944", SYMLINK=""
EOF

sudo udevadm control --reload-rules
sudo udevadm trigger --subsystem-match=sound

# If the Korg is plugged in right now, undo any active hijack too.
# (Removing the symlink makes the watcher run its own unplug-revert path;
# the lines after it are belt and braces.)
sudo rm -f /dev/snd/controlC7
sudo rm -f /etc/asound.conf
sed -i 's/hw:[0-9]/hw:0/' /home/ark/.asoundrc /home/ark/.asoundrcbak 2>/dev/null
sudo systemctl restart oga_events 2>/dev/null

sync
echo "Done: Korg keyboards no longer hijack system audio."
sleep 5
