# notetalk

A [norns](https://monome.org/docs/norns/) script that turns incoming sound into notes in real time. Talk, sing or play into the input, and notetalk detects each syllable or attack, finds its pitch, quantizes it to a scale and plays it on the built-in synth or an external MIDI synth.

Runs on the original norns and on norns shield.

> **Status: phase 0 prototype.** The analysis pipeline, a polyphonic test synth and MIDI out work. Harmony mode (derived chords) and live grid controls are implemented. File playback, extra trigger modes and polyphonic detection are planned.

## How it works

- **Engine (`lib/Engine_Notetalk.sc`)** reads the norns input, detects onsets (`Onsets`, 512-point FFT) and tracks pitch (`Pitch` with clarity). It sends `/notetalk/onset` and a ~50 Hz `/notetalk/pitch` stream to Lua over OSC. It also hosts a polyphonic synth voice (detuned saws / square, sub, 2-operator FM, ladder filter with its own envelope) followed by a reverb, and passes the input through at the dry/wet level.
- **Lua** opens a short window at each onset, takes the median of the confident pitch frames, quantizes it and plays it through a voice allocator (oldest note is stolen when all voices are busy).

## Controls

The controls are set up for playing live: what you change while speaking is on the encoders, set-and-forget settings are in PARAMS.

| Control | Action |
| --- | --- |
| E1 | harmony (single, 3rd, 5th, triad, 7th, octave, power, open triad, chord) |
| E2 | sensitivity |
| E3 | octave up / down (transpose in 12-semitone steps; semitones in PARAMS > pitch > transpose) |
| K2 | PEDAL on/off: one long low note under everything, retriggered every pedal period |
| K3 | LISTEN on/off: when off, speech plays nothing (same as grid key 15) |
| K2 + K3 | all notes off, stop grid loops, release freeze and pedal |
| K1 (hold) + E1 | polyphony (1–8) |
| K1 (hold) + E2 | note length (chord length in chord mode) |
| K1 (hold) + E3 | dry/wet |
| K1 (hold) + K2 | quantize on/off |
| K1 (hold) + K3 | next synth preset |

K2 and K3 act when released, so pressing both for all notes off does not also toggle the pedal or listen. norns passes K1 to scripts only after it has been held for about a quarter second (a short press opens the menu), so hold K1 first, wait a moment until the encoder row turns white, then press or turn.

## Screen

- **Top row:** input level, onset blink, mode chips `L` (listen), `P` (pedal), `F` (freeze, grid only), `H` (latch, "hold", grid only), quantize division and the synth preset.
- **Voice ribbon (left):** the last ~4 seconds. The dim line is the detected pitch, bright bars are the notes it played (newest brightest, the sounding note taller), the solid line is the pedal note, dashed lines are frozen notes, dotted lines are root notes. The view follows the notes you play.
- **Right:** the last note in big letters, one pip per voice (filled = sounding, dot = frozen, outline = free), root and scale.
- **Bottom row:** the encoders, each with its own shape (E1 circle, E2 square, E3 triangle). The sensitivity meter shows the live input level, and the bright marker is the level gate that sensitivity sets. Turning an encoder shows its exact value for a moment. Holding K1 inverts the row and shows the shift page.

Everything else is in the PARAMS menu: input gain, harmony level, dry/wet, reverb, test note, pitch confidence, pitch window, minimum gap between notes, input pitch range, scale, root, note range, note length, output (synth / MIDI / both), MIDI device and channel, synth preset and synth settings.

## Grid

A 16x8 grid is a live surface: it plays and performs, and all settings stay in PARAMS.

| Grid | Action |
| --- | --- |
| rows 1–7 | note field: only notes of the current scale. Columns step up the scale, each row is one octave above the row below it, the bottom row starts at the root at or below *lowest note*. Root notes are brighter, played notes flash. |
| tap a note | play it (with harmony, to synth and/or MIDI) |
| hold notes | speech gives only the rhythm: each syllable plays the next held note in turn |
| row 8, keys 1–4 | phrase loops A–D. Empty slot: hold it and speak, release to start the loop (rounded up to whole bars, starts on the next bar). Full slot: tap = play / stop, hold 1 s = clear, hold + tap a note = move the phrase to start from that note. |
| row 8, key 13 | FREEZE: hold the last chord as a drone; speech keeps playing on top with the remaining voices |
| row 8, key 14 | LATCH: notes ring until the next note |
| row 8, key 15 | LISTEN: lit = speech plays notes, dark = speech is ignored (loops, taps and freeze keep going) |
| row 8, key 16 | PANIC: all notes off, stop loops, release freeze (K2 + K3 does the same) |

Phrases record notes, not audio, so they cost almost no CPU. They are not saved with PSETs.

## Tips

- Start with sensitivity around 50% and raise input gain until the input meter (top left) moves well when you speak.
- If notes trigger on background noise, lower sensitivity. If syllables are missed, raise it.
- If notes come out at random pitches, raise pitch confidence (PARAMS > detection).
- Quantize (PARAMS > timing) delays each note to the next 1/4, 1/8, 1/8T, 1/16 or 1/16T step of the norns clock. Tempo and sync source (internal, MIDI, Ableton Link, crow) are set in PARAMS > CLOCK. If several notes arrive within one step, only the latest plays.
- Synth presets: classic, soft keys, pluck, pad, bass, bell, chip. Choosing a preset sets the synth params and note length; tweak from there in PARAMS > synth.
- Dry/wet crossfades between the input itself and the synth. At 100% only the synth (and/or MIDI) is heard. While the script runs it mutes norns' own input monitor and the input send to the system reverb, and restores both when you leave the script, so dry/wet is the only way the input reaches the output. Changing the monitor level in SYSTEM > LEVELS while the script runs brings the input back until the script is reloaded.
- Harmony adds scale-aware notes (3rd, 5th, triad, 7th chord, octave, power, open triad) above each detected note. The chord is limited by polyphony, so set polyphony to at least the chord size.
- **Pedal note** (K2): a long low note that plays under your voice and is retriggered on the norns clock every *pedal period* (1 beat to 8 bars, default 1 bar). *Pedal note* chooses its pitch: *follow* takes the root of the last chord (chord mode) or the last note at each period, *key root* and *key fifth* stay put. It sits in the lowest octave of the note range and uses one voice, so give it polyphony to spare. Settings are in PARAMS > pedal note.
- **Chord mode** (harmony = chord): the pitch of your voice picks a degree of the scale, and the diatonic triad on that degree plays like a pad (in C major: C, Dm, Em, F, G, Am, Bdim). Each new chord is voiced with the least movement from the previous one, loosely following the register of your voice. A chord rings until the next one, or for *chord length* (PARAMS > voices, K1 + E2) without a new one; the same chord again just keeps ringing. With 4 or more voices the chord root is added below as a bass note. The screen shows the chord name. Pair it with the pad preset and quantize for slow chord changes.
- Above about 75% sensitivity the onset detector gets very sensitive. If you want many notes, also lower min note gap.

## Install

Copy the folder to `~/dust/code/notetalk` on norns, or from a computer on the same network:

```bash
./loitsu.sh              # defaults to norns-shield.local
./loitsu.sh norns.local
```

Restart norns (SYSTEM > RESTART) after the first install so the new engine is compiled, then load the script.

## Debugging

Open maiden (`http://norns.local`) to see Lua errors. For SuperCollider errors, SSH in and run `journalctl -f`.
