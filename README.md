# notetalk

*voice in, notes out*

A [norns](https://monome.org/docs/norns/) script that turns incoming sound into notes in real time. Talk, sing or play into the input: notetalk detects each syllable or attack, finds its pitch, snaps it to a scale and plays it on the built-in synth, an external MIDI synth, or both. On top of that it can harmonize, play whole chords with voice leading, hold a pedal note on the clock, and be played from a grid.

Runs on the original norns and on norns shield (Raspberry Pi 3). Speech is the main use case.

## Features

- **Speech to notes.** Onset detection and pitch tracking run in SuperCollider; each syllable becomes one note.
- **Sample loops.** Besides the input, notetalk can analyse a looping sample file, so you can try it without a microphone. Four short loops are included (Apollo 11 radio, an English and a Japanese reading, and crowd chatter), and any WAV works. With dry/wet below 100% you hear the speech with its own harmony, in the spirit of Hermeto Pascoal's *Som da Aura*.
- **Glides and stickiness.** The voice's glide between syllables bends the sounding note (synth and MIDI pitch bend), and stickiness keeps a note from flickering when the voice wobbles around it.
- **Voice as a controller.** Loudness and vowel brightness ("oo" is dark, "ee" bright) open and close the synth filter, and can go out as two MIDI CCs.
- **Consonant drums.** Syllables with no pitch (s, t, k, breaths) can play kick, snare or hat, sorted by how bright they are.
- **Key from voice.** notetalk listens to the pitches you speak and can set the root and scale (major or minor) that fit them best.
- **Scales.** chromatic, major, minor, dorian, mixolydian, pentatonic, minor pentatonic, any root, with a note range and octave shift.
- **Harmony.** Scale-aware 3rd, 5th, triad, 7th chord, octave, power and open triad above each note.
- **Chord mode.** Your pitch picks a scale degree and the diatonic triad on it plays like a pad, voiced with the least movement from the previous chord.
- **Pedal note.** A long low note under everything, retriggered every beat, bar or few bars of the norns clock.
- **Built-in synth.** Polyphonic (up to 8 voices) saw/square, sub, 2-operator FM and ladder filter with its own envelope, plus reverb and an input dry/wet. Seven presets: classic, soft keys, pluck, pad, bass, bell, chip.
- **MIDI out.** To any MIDI device and channel, alone or together with the synth. Harmony, chords and the pedal note can go to their own channel, drums to another.
- **Tempo quantize.** Notes wait for the next 1/4, 1/8, 1/8T, 1/16 or 1/16T step of the norns clock (internal, MIDI, Link or crow).
- **Grid (16x8).** In-scale note field, "rhythm from voice, pitch from grid", four phrase loops, freeze, latch, listen and panic.

## Controls

What you change while speaking is on the keys and encoders. Set-and-forget settings are in PARAMS.

| Control | Action |
| --- | --- |
| E1 | harmony: single, 3rd, 5th, triad, 7th, octave, power, open triad, chord |
| E2 | sensitivity |
| E3 | octave up / down |
| K2 | pedal note on / off |
| K3 | listen on / off (when off, speech plays nothing) |
| K2 + K3 | all notes off: stops loops, freeze and pedal |
| K1 (hold) + E1 | polyphony (1–8) |
| K1 (hold) + E2 | note length (chord length in chord mode) |
| K1 (hold) + E3 | dry/wet |
| K1 (hold) + K2 | quantize on / off |
| K1 (hold) + K3 | next synth preset |

norns passes K1 to scripts only after it has been held for about a quarter second (a short press opens the menu). Hold K1 until the encoder row turns white, then turn or press. K2 and K3 act when released, so pressing both for all notes off does not also toggle the pedal or listen.

## Screen

```
 mic level  onset  [L][P][F][H]  1/16                [ PRESET ]
 ------------------------------------------+------------------
  voice ribbon                             |  big note or chord
  dim line = detected pitch                |  voice pips
  bright bars = played notes               |  root + scale
  solid line = pedal, dashed = frozen      |
 ------------------------------------------+------------------
  (o) E1 value       [#] E2 meter          /\ E3 value
```

- **Top row:** source (microphone = input, reel = sample) and level, onset blink, mode chips `L` listen, `P` pedal, `F` freeze, `H` latch ("hold"), quantize division and the synth preset.
- **Voice ribbon:** the last ~4 seconds. Newest notes are brightest and the sounding note is taller. Dotted lines mark the root. Ticks along the top edge are consonant drums (short = hat, medium = snare, long = kick). The view follows what you play.
- **Right panel:** the last note (or chord name in chord mode), one pip per voice (filled = sounding, dot = frozen or pedal, outline = free), root and scale.
- **Encoder row:** each encoder has its own shape (E1 circle, E2 square, E3 triangle). The sensitivity meter shows the live input level, and the bright marker is the level gate that sensitivity sets. Turning an encoder shows its exact value for a moment. Holding K1 inverts the row and shows the shift page.

## Grid

The grid is a live surface: it plays and performs, and all settings stay in PARAMS. Only the 16x8 layout is supported.

| Grid | Action |
| --- | --- |
| rows 1–7 | note field: only notes of the current scale. Columns step up the scale, each row is one octave above the row below it, the bottom row starts at the root at or below *lowest note*. Root notes are brighter, played notes flash. |
| tap a note | play it (with harmony, to synth and/or MIDI) |
| hold notes | speech gives only the rhythm: each syllable plays the next held note in turn |
| row 8, keys 1–4 | phrase loops A–D. Empty slot: hold it and speak, release to start the loop (rounded up to whole bars, starts on the next bar). Full slot: tap = play / stop, hold 1 s = clear, hold + tap a note = move the phrase to start from that note. |
| row 8, key 13 | FREEZE: hold the last chord as a drone; speech keeps playing on top with the remaining voices |
| row 8, key 14 | LATCH: notes ring until the next note |
| row 8, key 15 | LISTEN: lit = speech plays notes, dark = speech is ignored (same as K3) |
| row 8, key 16 | PANIC: all notes off (same as K2 + K3) |

Phrases record notes, not audio, so they cost almost no CPU. They are not saved with PSETs.

## Params

| Section | Params |
| --- | --- |
| source | source (input / sample / input + sample), sample file, sample speed, restart sample, input gain |
| mix | dry/wet, reverb, reverb size |
| detection | sensitivity, pitch confidence, pitch window, min note gap, lowest / highest input hz |
| pitch | transpose (semitones), scale, root, lowest / highest note, test note |
| expression | stickiness, bend range (off – 12 st), bend smoothing, loudness > filter, vowel > filter, midi cc out, loudness cc (11), vowel cc (74), midi bend range, key from voice |
| consonant drums | drums on / off, kick / snare split, drum level, drum midi channel (10) |
| timing | quantize (tempo and sync source are in PARAMS > CLOCK) |
| voices | polyphony, harmony, harmony level, chord length, note length, output (synth / midi / both), midi device, midi channel, chord midi channel (same or 1–16) |
| pedal note | pedal period (1 beat – 8 bars), pedal note (follow / key root / key fifth), pedal level |
| synth | preset, level, saw > square, detune, sub, analog > fm, fm amount, fm ratio, cutoff, resonance, filter env, attack, decay, sustain, release, stereo spread |

## Tips

- Start with sensitivity around 50% and raise input gain until the input meter (top left) moves well when you speak.
- If notes trigger on background noise, lower sensitivity. If syllables are missed, raise it. Above about 75% the onset detector gets very sensitive; for many notes also lower *min note gap*.
- If notes come out at random pitches, raise *pitch confidence*.
- **Chord mode** (harmony = chord): in C major your voice picks from C, Dm, Em, F, G, Am and Bdim. A chord rings until the next one, or for *chord length* without a new one, and the same chord again just keeps ringing. With 4 or more free voices the chord root is added below as a bass note. Try it with the pad preset and quantize.
- **Pedal note** (K2): *follow* takes the root of the last chord (or the last note) at the start of each period; *key root* and *key fifth* stay put. It sits in the lowest octave of the note range and uses one voice, so give it polyphony to spare (5+ in chord mode).
- **Starting point.** The script starts with source *input + sample*: the Japanese reading loops alongside the input and plays chords in C dorian on the *soft keys* preset, dry/wet 0.79, chord length 0.77 s. Set source to *input* to play with your own voice only. Pick another loop in *sample*, or load any WAV from `dust/audio`. *sample speed* below 1 slows the voice down (and lowers it), which gives slower, lower melodies.
- **Pitch bend** follows the glide of the voice after each syllable, up to *bend range*. Jumps bigger than the range are treated as the next note, not as a bend. Set *midi bend range* to match your MIDI synth. Notes from the grid, loops and chord mode do not bend.
- **Stickiness** stays on the previous note while the voice is within half a semitone plus the stickiness amount of it. Raise it if notes flicker; set 0 to turn it off.
- **Loudness / vowel > filter** move the filter up to that many octaves; *vowel* works best with presets that have some resonance. *midi cc out* sends the same two measures as CCs on the melody channel (defaults: 11 expression, 74 brightness).
- **Consonant drums:** turn PARAMS > consonant drums > drums *on*. Consonants darker than *kick / snare split* play the kick, up to 2.5 times the split the snare, above that the hat. On MIDI they go out as GM notes 36, 38 and 42 on the drum channel. They follow quantize.
- **Key from voice:** speak or play for a while, then trigger PARAMS > expression > key from voice. The screen shows the key it chose (major or minor).
- Choosing a synth preset sets the synth params and note length; tweak from there in PARAMS > synth.
- Dry/wet crossfades between the input itself and the synth. While the script runs it mutes norns' own input monitor and the input send to the system reverb (restored when you leave the script), so dry/wet is the only way the input reaches the output.

## Samples

The `samples` folder holds four short mono loops (48 kHz WAV), trimmed and level-matched for notetalk:

| File | Source | License |
| --- | --- | --- |
| `apollo11_eagle_landed.wav` | Apollo 11 lunar landing, 20 July 1969: air-to-ground radio, "Houston, Tranquility Base here. The Eagle has landed." 15 s, from [NASA historical sounds](https://www.nasa.gov/historical-sounds/) | Public domain (NASA material is generally not subject to copyright) |
| `austen_reading.wav` | Jane Austen, *Sense and Sensibility*, chapter 18, read by Heather Barnett for LibriVox; from the [LibriSpeech](https://www.openslr.org/12/) corpus (198-209-0000) via [librosa/data](https://github.com/librosa/data), 14 s | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) (LibriSpeech, Panayotov et al.) |
| `japanese_akai_rosoku.wav` | Ogawa Mimei, *Akai Rōsoku to Ningyo* (The Red Candle and the Mermaid), read in Japanese by ekzemplaro for LibriVox ([archive.org](https://archive.org/details/akai_rosoku_um_librivox)), 18 s | Public domain (LibriVox recording and text) |
| `crowd_chatter.wav` | "1 minute at the alexa mall in berlin" by thore, [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:1_minute_at_the_alexa_mall_in_berlin.ogg), 20 s excerpt | Public domain (released by the author) |

## Install

Copy the folder to `~/dust/code/notetalk` on norns, or deploy from a computer on the same network with `loitsu.sh` (needs `rsync` and SSH access to norns, user `we` by default):

```bash
./loitsu.sh                 # defaults to norns-shield.local
./loitsu.sh norns.local
N_USER=we ./loitsu.sh 192.168.1.20
```

The script copies the files and tries to load notetalk through maiden's REPL. After the first install (or any change to `lib/Engine_Notetalk.sc`) restart norns with SYSTEM > RESTART so the engine is recompiled, then load the script.

## Files

```
notetalk.lua             main script: params, keys, encoders, note logic
lib/Engine_Notetalk.sc   SuperCollider engine: source, analysis, synth voices, drums, fx
lib/detector.lua         onset + pitch stream -> note events
lib/scales.lua           scales, quantize, harmony, chords, voice leading, key estimation
lib/expression.lua       pitch bend, MIDI CC, consonant drums, key from voice
lib/voices.lua           voice allocation, synth / MIDI output, freeze, pedal
lib/presets.lua          synth presets
lib/grid_ui.lua          16x8 grid
lib/screen_ui.lua        128x64 screen
samples/                 bundled sample loops
loitsu.sh                deploy script
```

## Debugging

Open maiden (`http://norns.local`, or `norns-shield.local`) to see Lua errors. For SuperCollider errors, SSH in and run `journalctl -f`.

## Related work

notetalk is a real-time **pitch-to-MIDI** (also called audio-to-MIDI or voice-to-MIDI) tool built on **onset detection** and **pitch tracking**. Musically it sits close to the idea of the **speech melody**: hearing the pitch contour of ordinary speech as a tune.

Inspiration:

- **Leoš Janáček** spent decades notating the melodies of everyday speech (*nápěvky mluvy*, "speech tunes") and used them in his operas. ([Language Log](https://languagelog.ldc.upenn.edu/nll/?p=3421))
- **Steve Reich, *Different Trains*** (1988), for string quartet and tape, doubles recorded interview speech with the instruments.
- **Hermeto Pascoal, *Som da Aura*** ("sound of the aura"): pieces that harmonize recorded speech as melody, starting with "Tiruliruli" (1984), a football commentator's goal call. ([IASPM Journal](https://iaspmjournal.net/index.php/IASPM_Journal/article/view/1005))

Similar tools:

- **[Vochlea Dubler 2](https://vochlea.com)**: real-time voice to MIDI with key lock, chords that follow the sung melody, pitch bend, CCs from vowels and loudness, and trained beatbox triggers.
- **[Jam Origin MIDI Guitar](https://jamorigin.com)**: polyphonic guitar (and other instrument) to MIDI/MPE.
- **[imitone](https://imitone.itch.io/imitone)**: sing, hum or whistle to MIDI.
- **Sonuus i2M musicport**: hardware converter from any monophonic instrument or voice to MIDI.
- **Ableton Live, Convert Melody to MIDI** and **[Celemony Melodyne](https://www.celemony.com)**: offline audio-to-note conversion.

Unlike these, notetalk runs standalone on norns, aims at speech rather than singing, and turns the result straight into music on the device: scales, harmony, chords with voice leading, a pedal note, loops and a grid.

## Roadmap

- More trigger modes (continuous pitch, sustained notes)
- Polyphonic pitch detection and MPE out (heavy for a Pi 3)
