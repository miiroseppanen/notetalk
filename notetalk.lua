-- notetalk
-- voice in, notes out
--
-- Speak, sing or play into
-- the input. Each syllable
-- becomes a note on the
-- internal synth and/or MIDI.
--
-- E1 harmony (incl. chord)
-- E2 sensitivity
-- E3 octave
-- K2 pedal note on/off
-- K3 listen on/off
-- K2+K3 all notes off
--
-- hold K1:
-- E1 polyphony
-- E2 note / chord length
-- E3 dry/wet
-- K2 quantize on/off
-- K3 next synth preset
--
-- grid (16x8):
-- rows 1-7 notes of the scale
--   tap plays, hold = speech
--   plays the held notes
-- row 8: 1-4 phrase loops,
--   13 freeze, 14 latch,
--   15 listen, 16 panic

engine.name = "Notetalk"

local Scales = include("lib/scales")
local Detector = include("lib/detector")
local Voices = include("lib/voices")
local Presets = include("lib/presets")
local GridUI = include("lib/grid_ui")
local ScreenUI = include("lib/screen_ui")
local Expression = include("lib/expression")

local detector
local voices
local gridui
local ui
local expr
local redraw_metro
local dirty = true

local last = { note = nil, hz = 0, at = -10 }
local shift = false
local initialized = false
local last_quantize = nil
local keys_down = { false, false, false }
local panic               -- all notes off, defined with the keys below
local combo_used = false   -- K2+K3 was pressed together; skip the single-key action

-- Onsets frames are 512 samples at 48 kHz.
local FRAME_MS = 512 / 48

-- Sensitivity 0..1 drives both the onset threshold and the level gate.
-- The lower half keeps the original linear curve (0% = 1.0, 50% = 0.525);
-- the upper half falls exponentially to 0.005 at 100%, so the top of the
-- range gets far more sensitive than before (old 100% is now about 75%).
local function onset_threshold(s)
  if s <= 0.5 then return 1.0 - 0.95 * s end
  return 0.525 * (0.005 / 0.525) ^ ((s - 0.5) / 0.5)
end

local function amp_floor(s) return 0.0005 + 0.05 * (1 - s) ^ 2 end

local function apply_sensitivity(s)
  engine.onset_threshold(onset_threshold(s))
  engine.amp_floor(amp_floor(s))
end

-- Sample loops bundled with the script (see README for sources)
local SAMPLE_DIR = _path.code .. "notetalk/samples/"
local DEFAULT_SAMPLE = SAMPLE_DIR .. "japanese_akai_rosoku.wav"
-- the synth starts on this preset; its values are the synth param defaults
local DEFAULT_PRESET = "soft keys"
local DEFAULTS = Presets.values[DEFAULT_PRESET]

local function index_of(list, value)
  for i, v in ipairs(list) do
    if v == value then return i end
  end
  return 1
end

local SOURCES = {"input", "sample", "input + sample"}

local function fold_into_range(note, lo, hi)
  if hi - lo < 12 then return util.clamp(note, lo, hi) end
  while note < lo do note = note + 12 end
  while note > hi do note = note - 12 end
  return note
end

-- Tempo quantize divisions in beats (quarter notes) of the norns clock.
local QUANTIZE_NAMES = {"off", "1/4", "1/8", "1/8T", "1/16", "1/16T"}
local QUANTIZE_BEATS = { ["1/4"] = 1, ["1/8"] = 1 / 2, ["1/8T"] = 1 / 3, ["1/16"] = 1 / 4, ["1/16T"] = 1 / 6 }
local quantize_clock = nil
local quantized_pending = nil

-- Chord mode: the played note picks a scale degree and the diatonic triad
-- on it plays like a pad. The chord is voiced with the least movement from
-- the previous one, holds until the next chord (or chord length without a
-- new one), and the same chord again only extends it instead of
-- retriggering. With 4+ free voices the root is added an octave below.
local chord = { notes = nil, root = nil, clock_id = nil }

local function release_chord()
  if chord.clock_id then clock.cancel(chord.clock_id) end
  chord.clock_id = nil
  if chord.notes then voices:release_notes(chord.notes) end
  chord.root = nil
  last.held = false
  dirty = true
end

local function hold_chord()
  if chord.clock_id then clock.cancel(chord.clock_id) end
  local length = params:get("chord_length")
  chord.clock_id = clock.run(function()
    clock.sleep(length)
    chord.clock_id = nil
    release_chord()
  end)
end

-- Move the sounding chord by d semitones at once (octave shift on E3),
-- so the change is heard now and the next chord is voice-led from the
-- new register instead of pulling back to the old one.
local function shift_chord(d)
  if d == 0 or not chord.notes then return end
  local moved = {}
  for i, n in ipairs(chord.notes) do moved[i] = n + d end
  if math.min(table.unpack(moved)) < 0 or math.max(table.unpack(moved)) > 127 then return end
  voices:release_notes(chord.notes)
  for i, n in ipairs(moved) do
    voices:play(n, chord.vels[i], false, true, { role = "chord" })
  end
  for i, n in ipairs(chord.upper) do chord.upper[i] = n + d end
  chord.notes = moved
  if last.note then last.note = last.note + d end
  dirty = true
end

local function play_chord(q, vel, source)
  local scale = Scales.names[params:get("scale")]
  local root = params:get("root") - 1
  local lo, hi = params:get("note_min"), params:get("note_max")
  local pcs, suffix = Scales.chord(q, scale, root)

  if chord.root == pcs[1] and chord.notes and not voices.latch then
    -- same chord: keep it ringing
    hold_chord()
    last.at = util.time()
    if gridui then gridui:played(chord.notes, chord.vels, source) end
    return
  end

  local free = voices:free_count()
  local upper = {}
  for i = 1, math.min(#pcs, free) do upper[i] = pcs[i] end
  local prev = chord.notes and chord.upper or nil
  local notes = Scales.voice_lead(upper, prev, q, lo, hi)
  local voiced = {}
  for i, n in ipairs(notes) do voiced[i] = n end
  if free >= 4 then
    -- bass: the chord root below the lowest voice
    local bass = notes[1] - 1 - ((notes[1] - 1 - pcs[1]) % 12)
    if bass >= lo - 12 then table.insert(voiced, 1, bass) end
  end

  if chord.notes then voices:release_notes(chord.notes) end
  if voices.latch then voices:release_unfrozen() end
  local vels = {}
  for i, n in ipairs(voiced) do
    vels[i] = vel * ((n == q or i == 1) and 1 or params:get("harmony_level"))
    voices:play(n, vels[i], false, true, { role = "chord" })
  end
  chord.notes, chord.upper, chord.vels, chord.root = voiced, notes, vels, pcs[1]
  hold_chord()

  if gridui then gridui:played(voiced, vels, source) end
  last.note, last.at, last.held = pcs[1] + 12 * ((notes[1] - pcs[1]) // 12), util.time(), true
  last.chord = Scales.note_names[pcs[1] + 1] .. suffix
  dirty = true
end

-- Pedal note: one long low note under everything, retriggered every
-- pedal period on the norns clock. "follow" takes the root of the last
-- chord (chord mode) or the last played note, "key root" / "key fifth"
-- stay on the key. It sits in the lowest octave of the note range.
local PEDAL_PERIODS = {"1 beat", "2 beats", "1 bar", "2 bars", "4 bars", "8 bars"}
local PEDAL_BEATS = {1, 2, 4, 8, 16, 32}
local PEDAL_NOTES = {"follow", "key root", "key fifth"}
local pedal = { on = false, clock_id = nil, note = nil }

local function pedal_pick()
  local key_root = params:get("root") - 1
  local mode = PEDAL_NOTES[params:get("pedal_note")]
  local pc = key_root
  if mode == "key fifth" then
    pc = (key_root + 7) % 12
  elseif mode == "follow" and last.note then
    pc = last.note % 12
  end
  local lo = params:get("note_min")
  return lo + ((pc - lo) % 12)
end

local function pedal_strike()
  voices:release_pedal()
  pedal.note = pedal_pick()
  voices:play(pedal.note, params:get("pedal_level"), "pedal", false, { role = "chord" })
  dirty = true
end

local function pedal_stop()
  if pedal.clock_id then clock.cancel(pedal.clock_id) end
  pedal.clock_id = nil
  pedal.on = false
  pedal.note = nil
  voices:release_pedal()
  dirty = true
end

local function pedal_start()
  pedal_stop()
  pedal.on = true
  pedal_strike()
  pedal.clock_id = clock.run(function()
    while true do
      clock.sync(PEDAL_BEATS[params:get("pedal_period")])
      pedal_strike()
    end
  end)
end

-- Plays a note that is already on the scale, with its harmony notes.
-- source: "voice" (speech), "grid" (tap) or "phrase" (grid loop)
local function play_note(q, vel, source, ref)
  if Scales.harmony_names[params:get("harmony")] == "chord" then
    play_chord(q, vel, source)
    if expr then expr:note_started(nil, false, 0) end
    return
  end
  last.chord = nil
  -- harmony notes come from the played note, so they follow the scale;
  -- the chord never uses more notes than there are free voices
  local chord = {q}
  local max_notes = voices:free_count()
  local scale = Scales.names[params:get("scale")]
  local harmony = Scales.harmony_names[params:get("harmony")]
  for _, h in ipairs(Scales.harmonize(q, harmony, scale, params:get("root") - 1)) do
    h = fold_into_range(h, params:get("note_min"), params:get("note_max"))
    local dup = false
    for _, c in ipairs(chord) do if c == h then dup = true end end
    if not dup and #chord < max_notes then chord[#chord + 1] = h end
  end

  local hvel = vel * params:get("harmony_level")
  local vels = {}
  -- latch: the new chord replaces the ringing one
  if voices.latch then voices:release_unfrozen() end
  -- speech notes follow the voice's glide (pitch bend); harmony notes
  -- bend along on the synth, and go to the chord MIDI channel
  local bend = ref ~= nil and params:get("bend_range") > 0
  if expr then
    expr:note_started(ref, bend, voices.latch and math.huge or voices.note_length)
  end
  for i, n in ipairs(chord) do
    vels[i] = (i == 1) and vel or hvel
    voices:play(n, vels[i], false, false, { role = (i == 1) and "melody" or "chord", bend = bend })
  end
  if gridui then gridui:played(chord, vels, source) end
  last.note, last.at = q, util.time()
  dirty = true
end

local sticky = nil   -- { m = detected midi + transpose, q = note } of the last speech note

local function handle_note(ev)
  if gridui and not gridui.listen then return end
  local vel = util.clamp(util.linlin(0, 0.3, 0.25, 1, ev.amp), 0.25, 1)
  local div = QUANTIZE_BEATS[QUANTIZE_NAMES[params:get("quantize")]]

  -- consonants (no pitch) play drums, if they are on
  if ev.unvoiced then
    if params:get("drums") == 1 then return end
    local kind = Expression.drum_kind(ev.centroid)
    if div then
      clock.run(function() clock.sync(div); expr:drum(kind, vel) end)
    else
      expr:drum(kind, vel)
    end
    if ui then ui:drum(kind) end
    return
  end

  expr:learn(ev.midi)
  -- with notes held on the grid, speech only gives the rhythm
  local q = gridui and gridui:next_held()
  local ref = nil
  if q == nil then
    local m = ev.midi + params:get("transpose")
    -- stickiness: stay on the last note while the voice is near it
    local reach = 0.5 + params:get("stickiness")
    if sticky and params:get("stickiness") > 0 and math.abs(m - sticky.m) < reach then
      q = sticky.q
    else
      q = Scales.quantize(m, Scales.names[params:get("scale")], params:get("root") - 1)
      q = fold_into_range(q, params:get("note_min"), params:get("note_max"))
      sticky = { m = m, q = q }
    end
    ref = ev.midi
  end
  local hz = ev.hz
  local function play()
    play_note(q, vel, "voice", ref)
    last.hz = hz
  end

  if div == nil then
    play()
    return
  end
  -- Quantized: wait for the next grid point of the norns clock. If more
  -- notes arrive before it, the latest one wins, so each grid step plays
  -- at most one note (or chord).
  quantized_pending = play
  if quantize_clock == nil then
    quantize_clock = clock.run(function()
      clock.sync(div)
      quantize_clock = nil
      local p = quantized_pending
      quantized_pending = nil
      if p then p() end
    end)
  end
end

local function osc_in(path, args, from)
  if path == "/notetalk/pitch" then
    local ev = detector:pitch(util.time(), args[1], args[2], args[3], args[4], args[5])
    if ev then handle_note(ev) end
    if expr then expr:frame(detector, amp_floor(params:get("sensitivity"))) end
  elseif path == "/notetalk/onset" then
    local ev = detector:onset(util.time(), args[3])
    if ev then handle_note(ev) end
    if ui then ui:onset() end
  end
end

local function add_params()
  params:add_separator("notetalk_input", "source")
  params:add_option("source", "source", SOURCES, 3)
  params:set_action("source", function(v)
    engine.in_level(v ~= 2 and 1 or 0)
    engine.file_level(v ~= 1 and 1 or 0)
    if v ~= 1 then engine.file_restart() end
    dirty = true
  end)
  params:add_file("sample_file", "sample", DEFAULT_SAMPLE)
  params:set_action("sample_file", function(path)
    if path and path ~= "" and path ~= "-" and util.file_exists(path) then engine.file_load(path) end
  end)
  params:add_control("sample_speed", "sample speed", controlspec.new(0.25, 2, "exp", 0, 1, "x"))
  params:set_action("sample_speed", function(v) engine.file_rate(v) end)
  params:add_trigger("sample_restart", "restart sample")
  params:set_action("sample_restart", function() engine.file_restart() end)
  params:add_control("gain", "input gain", controlspec.new(0, 8, "lin", 0, 1, "x"))
  params:set_action("gain", function(v) engine.gain(v) end)

  params:add_separator("notetalk_mix", "mix")
  -- 0 = only the input, 1 = only the synth; equal-power crossfade
  params:add_control("mix", "dry/wet", controlspec.new(0, 1, "lin", 0.01, 0.79, ""))
  params:set_action("mix", function(v)
    -- exact zeros at the ends: 100% must not leak any input
    engine.dry(v >= 1 and 0 or math.cos(v * math.pi / 2))
    engine.wet(v <= 0 and 0 or math.sin(v * math.pi / 2))
    dirty = true
  end)
  params:add_control("synth_reverb", "reverb", controlspec.new(0, 1, "lin", 0.01, DEFAULTS.synth_reverb, ""))
  params:set_action("synth_reverb", function(v) engine.reverb(v) end)
  params:add_control("synth_room", "reverb size", controlspec.new(0, 1, "lin", 0.01, 0.7, ""))
  params:set_action("synth_room", function(v) engine.room(v) end)

  params:add_separator("notetalk_detect", "detection")
  params:add_control("sensitivity", "sensitivity", controlspec.new(0, 1, "lin", 0.01, 0.5, ""))
  params:set_action("sensitivity", function(v) apply_sensitivity(v); dirty = true end)
  params:add_control("min_clarity", "pitch confidence", controlspec.new(0, 1, "lin", 0.01, 0.6, ""))
  params:set_action("min_clarity", function(v) detector.min_clarity = v end)
  params:add_number("window_ms", "pitch window", 20, 300, 80, function(p) return p:get() .. " ms" end)
  params:set_action("window_ms", function(v) detector.window = v / 1000 end)
  params:add_number("min_gap_ms", "min note gap", 10, 500, 100, function(p) return p:get() .. " ms" end)
  params:set_action("min_gap_ms", function(v) engine.onset_mingap(math.max(1, math.floor(v / FRAME_MS))) end)
  params:add_number("pitch_min_hz", "lowest input hz", 40, 400, 60)
  params:add_number("pitch_max_hz", "highest input hz", 200, 2000, 800)
  local function send_range() engine.pitch_range(params:get("pitch_min_hz"), params:get("pitch_max_hz")) end
  params:set_action("pitch_min_hz", send_range)
  params:set_action("pitch_max_hz", send_range)

  params:add_separator("notetalk_pitch", "pitch")
  params:add_number("transpose", "transpose", -36, 36, 0, function(p) return string.format("%+d st", p:get()) end)
  local prev_transpose = 0
  params:set_action("transpose", function(v)
    if Scales.harmony_names[params:get("harmony")] == "chord" then shift_chord(v - prev_transpose) end
    prev_transpose = v
    dirty = true
  end)
  params:add_option("scale", "scale", Scales.names, 4)
  params:add_option("root", "root", Scales.note_names, 1)
  params:add_number("note_min", "lowest note", 0, 127, 36, function(p) return Scales.note_name(p:get()) end)
  params:add_number("note_max", "highest note", 0, 127, 84, function(p) return Scales.note_name(p:get()) end)

  params:add_trigger("test_note", "test note")
  params:set_action("test_note", function()
    local note = fold_into_range(60 + params:get("transpose"), params:get("note_min"), params:get("note_max"))
    play_note(Scales.quantize(note, Scales.names[params:get("scale")], params:get("root") - 1), 0.6, "voice")
  end)

  params:add_separator("notetalk_expr", "expression")
  params:add_control("stickiness", "stickiness", controlspec.new(0, 1, "lin", 0.01, 0.2, ""))
  params:add_number("bend_range", "bend range", 0, 12, 2, function(p)
    return p:get() == 0 and "off" or (p:get() .. " st") end)
  params:set_action("bend_range", function(v) if v == 0 and expr then expr:send_bend(0) end end)
  params:add_control("glide", "bend smoothing", controlspec.new(0.005, 0.5, "exp", 0, 0.04, "s"))
  params:set_action("glide", function(v) engine.glide(v) end)
  params:add_control("loud_filter", "loudness > filter", controlspec.new(0, 2, "lin", 0.01, 0.5, "oct"))
  params:set_action("loud_filter", function(v) engine.loud_amt(v) end)
  params:add_control("vowel_filter", "vowel > filter", controlspec.new(0, 2, "lin", 0.01, 1, "oct"))
  params:set_action("vowel_filter", function(v) engine.bright_amt(v) end)
  params:add_option("cc_out", "midi cc out", {"off", "on"}, 1)
  params:add_number("cc_loud", "loudness cc", 0, 127, 11)
  params:add_number("cc_bright", "vowel cc", 0, 127, 74)
  params:add_number("midi_bend_range", "midi bend range", 1, 24, 2, function(p) return p:get() .. " st" end)
  params:add_trigger("key_from_voice", "key from voice")
  params:set_action("key_from_voice", function()
    local root, mode = expr:estimate_key()
    if root == nil then
      ui:toast("SPEAK FIRST")
      return
    end
    params:set("root", root + 1)
    for i, n in ipairs(Scales.names) do if n == mode then params:set("scale", i) end end
    ui:toast("KEY " .. Scales.note_names[root + 1] .. (mode == "minor" and " MIN" or " MAJ"))
  end)

  params:add_separator("notetalk_drums", "consonant drums")
  params:add_option("drums", "drums", {"off", "on"}, 1)
  params:add_number("drum_split", "kick / snare split", 800, 4000, 1800, function(p) return p:get() .. " hz" end)
  params:add_control("drum_level", "drum level", controlspec.new(0, 1, "lin", 0.01, 0.7, ""))
  params:add_number("drum_channel", "drum midi channel", 1, 16, 10)

  params:add_separator("notetalk_timing", "timing")
  -- tempo and sync source (internal, MIDI, link, crow) are in PARAMS > CLOCK
  params:add_option("quantize", "quantize", QUANTIZE_NAMES, 1)
  params:set_action("quantize", function(v)
    if v == 1 and quantize_clock then
      clock.cancel(quantize_clock)
      quantize_clock = nil
      if quantized_pending then quantized_pending() end
      quantized_pending = nil
    end
    dirty = true
  end)

  params:add_separator("notetalk_voice", "voices")
  params:add_number("polyphony", "polyphony", 1, 8, 4)
  params:set_action("polyphony", function(v) voices:set_polyphony(v); dirty = true end)
  params:add_option("harmony", "harmony", Scales.harmony_names, #Scales.harmony_names)
  params:set_action("harmony", function(v)
    if Scales.harmony_names[v] ~= "chord" then release_chord(); last.chord = nil end
    dirty = true
  end)
  params:add_control("harmony_level", "harmony level", controlspec.new(0, 1, "lin", 0.01, 0.94, ""))
  params:add_control("chord_length", "chord length", controlspec.new(0.2, 16, "exp", 0, 0.77, "s"))
  params:add_control("note_length", "note length", controlspec.new(0.02, 4, "exp", 0, DEFAULTS.note_length, "s"))
  params:set_action("note_length", function(v) voices.note_length = v end)
  params:add_option("output", "output", Voices.OUTPUTS, 1)
  params:set_action("output", function(v) voices:all_off(); voices.output = v end)

  local names = {}
  for i, port in ipairs(midi.vports) do names[i] = i .. ": " .. (port.name or "") end
  params:add_option("midi_device", "midi device", names, 1)
  params:set_action("midi_device", function(v) voices:all_off(); voices:set_midi_device(v) end)
  params:add_number("midi_channel", "midi channel", 1, 16, 1)
  params:set_action("midi_channel", function(v) voices:all_off(); voices.midi_ch = v end)
  params:add_number("chord_channel", "chord midi channel", 0, 16, 0, function(p)
    return p:get() == 0 and "same" or tostring(p:get()) end)
  params:set_action("chord_channel", function(v) voices:all_off(); voices.chord_ch = v end)

  params:add_separator("notetalk_pedal", "pedal note (K2)")
  params:add_option("pedal_period", "pedal period", PEDAL_PERIODS, 3)
  params:add_option("pedal_note", "pedal note", PEDAL_NOTES, 1)
  params:add_control("pedal_level", "pedal level", controlspec.new(0, 1, "lin", 0.01, 0.5, ""))

  params:add_separator("notetalk_synth", "synth")
  params:add_option("synth_preset", "preset", Presets.names, index_of(Presets.names, DEFAULT_PRESET))
  params:set_action("synth_preset", function(v)
    -- not on load, so a saved PSET keeps its own synth settings
    if initialized then Presets.apply(Presets.names[v]) end
    dirty = true
  end)
  local function synth_control(id, name, spec, cmd)
    -- start from the default preset's value where it has one
    if DEFAULTS[id] ~= nil then spec.default = DEFAULTS[id] end
    params:add_control(id, name, spec)
    params:set_action(id, function(v) engine[cmd](v) end)
  end
  synth_control("synth_amp", "level", controlspec.new(0, 1, "lin", 0, 0.55, ""), "amp")
  synth_control("synth_wave", "saw > square", controlspec.new(0, 1, "lin", 0, 0, ""), "wave")
  synth_control("synth_detune", "detune", controlspec.new(0, 30, "lin", 0, 8, "ct"), "detune")
  synth_control("synth_sub", "sub", controlspec.new(0, 1, "lin", 0, 0.3, ""), "sub")
  synth_control("synth_sine", "analog > fm", controlspec.new(0, 1, "lin", 0, 0, ""), "sine")
  synth_control("synth_fm", "fm amount", controlspec.new(0, 6, "lin", 0, 0, ""), "fm")
  synth_control("synth_ratio", "fm ratio", controlspec.new(0.5, 8, "lin", 0.5, 2, ""), "ratio")
  synth_control("synth_cutoff", "cutoff", controlspec.new(100, 12000, "exp", 0, 2400, "hz"), "cutoff")
  synth_control("synth_res", "resonance", controlspec.new(0, 1, "lin", 0, 0.3, ""), "res")
  synth_control("synth_fenv", "filter env", controlspec.new(0, 4, "lin", 0, 1, "oct"), "fenv")
  synth_control("synth_attack", "attack", controlspec.new(0.001, 2, "exp", 0, 0.005, "s"), "attack")
  synth_control("synth_decay", "decay", controlspec.new(0.01, 4, "exp", 0, 0.3, "s"), "decay")
  synth_control("synth_sustain", "sustain", controlspec.new(0, 1, "lin", 0, 0.7, ""), "sustain")
  synth_control("synth_release", "release", controlspec.new(0.01, 4, "exp", 0, 0.4, "s"), "release")
  synth_control("synth_spread", "stereo spread", controlspec.new(0, 1, "lin", 0, 0.5, ""), "spread")
end

function init()
  detector = Detector.new()
  voices = Voices.new()
  voices:set_midi_device(1)
  expr = Expression.new(voices)

  add_params()
  params:bang()
  initialized = true

  -- norns passes the input straight to the output on its own (SYSTEM >
  -- AUDIO > monitor, 0 dB by default) and can feed it to the system
  -- reverb. Mute both while the script runs, so the dry/wet param is the
  -- only way the input reaches the output. This runs after params:bang(),
  -- which would otherwise re-apply the system monitor level. cleanup()
  -- restores the system values.
  audio.level_monitor(0)
  audio.level_monitor_rev(0)

  gridui = GridUI.new({ play = play_note, voices = voices, panic = function() panic() end })
  ui = ScreenUI.new({
    pedal = pedal,
    detector = detector,
    voices = voices,
    last = last,
    gridui = gridui,
    quantize_name = function() return QUANTIZE_NAMES[params:get("quantize")] end,
    preset_name = function() return Presets.names[params:get("synth_preset")] end,
    source = function() return params:get("source") end,
  })

  osc.event = osc_in
  engine.pitch_rate(50)

  redraw_metro = metro.init(function()
    ui:tick()
    redraw()
  end, 1 / 20)
  redraw_metro:start()
end

local function chord_mode()
  return Scales.harmony_names[params:get("harmony")] == "chord"
end

function enc(n, d)
  ui:touch(n)
  if shift then
    if n == 1 then
      params:delta("polyphony", d)
    elseif n == 2 then
      params:delta(chord_mode() and "chord_length" or "note_length", d)
    elseif n == 3 then
      params:delta("mix", d)
    end
    return
  end
  if n == 1 then
    params:delta("harmony", d)
  elseif n == 2 then
    params:delta("sensitivity", d)
  elseif n == 3 then
    -- whole octaves; a semitone offset set in PARAMS is kept
    local t = params:get("transpose") + 12 * d
    if t >= -36 and t <= 36 then params:set("transpose", t) end
  end
end

-- K2 + K3 and the grid's PANIC key
function panic()
  pedal_stop()
  release_chord()
  chord.notes = nil
  gridui:panic()
  ui:panic()
end

-- norns only passes K1 to the script after it has been held for about
-- 0.25 s (a shorter press opens the menu). So K1 + K2 / K3 decide on
-- release: a key counts as shifted if K1 was held when it went down or
-- when it comes up. K2 / K3 alone also act on release, so pressing both
-- for panic does not also toggle the pedal or listen.
local shifted = { false, false, false }

function key(n, z)
  if n == 1 then shift = (z == 1); return end
  keys_down[n] = (z == 1)

  if z == 1 then
    shifted[n] = shift
    -- K2 + K3 together: all notes off
    if keys_down[2] and keys_down[3] then
      combo_used = true
      panic()
    end
    return
  end

  if not combo_used then
    if shift or shifted[n] then
      if n == 2 then
        -- toggle between off and the last division used (default 1/16)
        local q = params:get("quantize")
        if q == 1 then
          params:set("quantize", last_quantize or 5)
        else
          last_quantize = q
          params:set("quantize", 1)
        end
      else
        params:set("synth_preset", params:get("synth_preset") % #Presets.names + 1)
      end
    elseif n == 2 then
      if pedal.on then pedal_stop() else pedal_start() end
    else
      gridui:toggle_listen()
    end
  end
  if not keys_down[2] and not keys_down[3] then combo_used = false end
end

local function pct(v) return string.format("%d%%", math.floor(v * 100 + 0.5)) end

local HARMONY_SHORT = {
  ["off"] = "single", ["7th chord"] = "7th", ["open triad"] = "open",
}

local function encoder_values()
  local M = ScreenUI
  if shift then
    local poly = params:get("polyphony")
    return {
      { text = "poly " .. poly, draw = function(x, y, fg, dim)
        for i = 1, 8 do
          if i <= poly then M.rect(x + (i - 1) * 4, y + 1, 3, 6, fg)
          else M.box(x + (i - 1) * 4, y + 1, 3, 6, dim) end
        end
      end },
      { text = chord_mode() and string.format("chd %.1fs", params:get("chord_length"))
        or string.format("%.2fs", params:get("note_length")) },
      { text = "wet " .. pct(params:get("mix")), draw = function(x, y, fg, dim)
        M.meter(x, y, 32, params:get("mix"), fg, fg)
      end },
    }
  end
  local h = Scales.harmony_names[params:get("harmony")]
  local sens = params:get("sensitivity")
  return {
    { text = HARMONY_SHORT[h] or h },
    { text = "sens " .. pct(sens), draw = function(x, y, fg, dim)
      -- live input level against the level gate set by sensitivity
      local amp_floor = 0.0005 + 0.05 * (1 - sens) ^ 2
      M.meter(x, y, 32, math.sqrt(detector.amp) * 2, dim, 6)
      local mx = x + 1 + math.floor(30 * util.clamp(math.sqrt(amp_floor) * 2, 0, 1) + 0.5)
      M.rect(mx, y - 1, 2, 9, 15)
    end },
    { text = (function()
      local t = params:get("transpose")
      if t % 12 == 0 then return string.format("oct %+d", t // 12) end
      return string.format("%+d st", t)
    end)() },
  }
end

function redraw()
  ui:redraw(shift, encoder_values())
end

function cleanup()
  audio.level_monitor(util.dbamp(norns.state.mix.monitor))
  audio.level_monitor_rev(util.dbamp(norns.state.mix.rev_monitor_input))
  if redraw_metro then redraw_metro:stop() end
  if gridui then gridui:cleanup() end
  if pedal.clock_id then clock.cancel(pedal.clock_id) end
  if voices then voices:all_off() end
end
