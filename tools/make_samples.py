#!/usr/bin/env python3
"""Generate instrument note samples for PocketSynth (Godot 3.5 sampler).

Additive synthesis tuned for a calm, low-stimulation feel (school
speech-therapy setting): soft keys, woody marimba, warm slow pad.

One WAV per 6 semitones (MIDI 24..102); Godot picks the nearest sample and
pitch_scales the rest, so stretch never exceeds +/-3 semitones.

Output: ../samples/<instrument>/n<midi>.wav  (22050 Hz, 16-bit mono)
Run:    python3 make_samples.py
"""

import os
import wave

import numpy as np

SR = 22050
SAMPLE_NOTES = list(range(24, 103, 6))  # C1..F#7, every 6 semitones
OUT_ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "samples")


def midi_to_freq(m):
    return 440.0 * 2.0 ** ((m - 69) / 12.0)


def envelope(n_samples, attack_s, out=None):
    env = np.ones(n_samples) if out is None else out
    atk = max(1, int(attack_s * SR))
    env[:atk] *= np.linspace(0.0, 1.0, atk)
    # short fade-out so the sample never clicks at the end
    fade = max(1, int(0.05 * SR))
    env[-fade:] *= np.linspace(1.0, 0.0, fade)
    return env


def synth_keys(f0):
    """Soft piano-ish keys: decaying harmonic stack, slight inharmonicity."""
    dur = 3.0
    t = np.arange(int(SR * dur)) / SR
    out = np.zeros_like(t)
    base_decay = 2.8 * (220.0 / f0) ** 0.4
    for n in range(1, 9):
        fn = f0 * n * (1.0 + 0.0004 * n * n)
        if fn > SR * 0.45:
            break
        amp = 1.0 / n ** 1.6
        dec = base_decay / (1.0 + 0.6 * (n - 1))
        out += amp * np.exp(-t / dec) * np.sin(2 * np.pi * fn * t)
    return out * envelope(len(t), 0.004)


def synth_marimba(f0):
    """Marimba: bar partials (1, 3.9, 9.2), fast decay, soft mallet click."""
    dur = 1.6
    t = np.arange(int(SR * dur)) / SR
    out = np.zeros_like(t)
    base_decay = 0.9 * (220.0 / f0) ** 0.5
    for ratio, amp, dec_mul in [(1.0, 1.0, 1.0), (3.9, 0.30, 0.35), (9.2, 0.10, 0.2)]:
        fn = f0 * ratio
        if fn > SR * 0.45:
            continue
        out += amp * np.exp(-t / (base_decay * dec_mul)) * np.sin(2 * np.pi * fn * t)
    # mallet contact: a few ms of soft filtered noise
    click_len = int(0.006 * SR)
    rng = np.random.default_rng(int(f0))  # deterministic per note
    click = rng.standard_normal(click_len) * np.linspace(1, 0, click_len) ** 2
    click = np.convolve(click, np.ones(8) / 8.0, mode="same")  # crude lowpass
    out[:click_len] += 0.12 * click
    return out * envelope(len(t), 0.002)


def synth_pad(f0):
    """Warm pad: two detuned harmonic layers, slow attack, long release."""
    dur = 5.0
    t = np.arange(int(SR * dur)) / SR
    out = np.zeros_like(t)
    for detune in (-0.0015, 0.0015):
        for n, amp in [(1, 1.0), (2, 0.45), (3, 0.22), (4, 0.12)]:
            fn = f0 * n * (1.0 + detune)
            if fn > SR * 0.45:
                break
            out += amp * np.sin(2 * np.pi * fn * t)
    out *= np.exp(-t / 3.5)
    return out * envelope(len(t), 0.08)


INSTRUMENTS = {
    "keys": synth_keys,
    "marimba": synth_marimba,
    "pad": synth_pad,
}


def write_wav(path, data):
    data = data / max(1e-9, np.max(np.abs(data))) * 0.88
    pcm = (data * 32767).astype(np.int16)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


def main():
    total = 0
    for name, synth in INSTRUMENTS.items():
        out_dir = os.path.join(OUT_ROOT, name)
        os.makedirs(out_dir, exist_ok=True)
        for m in SAMPLE_NOTES:
            path = os.path.join(out_dir, "n%d.wav" % m)
            write_wav(path, synth(midi_to_freq(m)))
            total += 1
        print("%-8s -> %d samples" % (name, len(SAMPLE_NOTES)))
    print("done: %d WAVs in %s" % (total, os.path.abspath(OUT_ROOT)))


if __name__ == "__main__":
    main()
