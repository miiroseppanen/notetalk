-- presets.lua
-- Synth sound presets. Each preset sets a group of synth params (and note
-- length, since a pad wants long notes and a pluck short ones).

local Presets = {}

Presets.names = {"classic", "soft keys", "pluck", "pad", "bass", "bell", "chip"}

Presets.values = {
  ["classic"] = {
    synth_amp = 0.55, synth_wave = 0, synth_detune = 8, synth_sub = 0.3, synth_sine = 0,
    synth_fm = 0, synth_ratio = 2, synth_cutoff = 2400, synth_res = 0.3, synth_fenv = 1,
    synth_attack = 0.005, synth_decay = 0.3, synth_sustain = 0.7, synth_release = 0.4,
    synth_reverb = 0.15, note_length = 0.3,
  },
  ["soft keys"] = {
    synth_amp = 0.4, synth_wave = 0.3, synth_detune = 4, synth_sub = 0, synth_sine = 0.75,
    synth_fm = 1.2, synth_ratio = 1, synth_cutoff = 1800, synth_res = 0.1, synth_fenv = 1.5,
    synth_attack = 0.002, synth_decay = 0.8, synth_sustain = 0.3, synth_release = 0.6,
    synth_reverb = 0.25, note_length = 0.4,
  },
  ["pluck"] = {
    synth_amp = 0.75, synth_wave = 0.2, synth_detune = 6, synth_sub = 0.2, synth_sine = 0,
    synth_fm = 0, synth_ratio = 2, synth_cutoff = 500, synth_res = 0.45, synth_fenv = 3,
    synth_attack = 0.001, synth_decay = 0.25, synth_sustain = 0, synth_release = 0.3,
    synth_reverb = 0.2, note_length = 0.2,
  },
  ["pad"] = {
    synth_amp = 0.6, synth_wave = 0.1, synth_detune = 20, synth_sub = 0.2, synth_sine = 0.2,
    synth_fm = 0, synth_ratio = 2, synth_cutoff = 1200, synth_res = 0.2, synth_fenv = 0.5,
    synth_attack = 0.4, synth_decay = 1, synth_sustain = 0.8, synth_release = 2,
    synth_reverb = 0.5, note_length = 1.2,
  },
  ["bass"] = {
    synth_amp = 0.35, synth_wave = 0.6, synth_detune = 3, synth_sub = 0.8, synth_sine = 0,
    synth_fm = 0, synth_ratio = 2, synth_cutoff = 450, synth_res = 0.5, synth_fenv = 2,
    synth_attack = 0.003, synth_decay = 0.2, synth_sustain = 0.5, synth_release = 0.15,
    synth_reverb = 0, note_length = 0.25,
  },
  ["bell"] = {
    synth_amp = 0.4, synth_wave = 0, synth_detune = 0, synth_sub = 0, synth_sine = 1,
    synth_fm = 3, synth_ratio = 3.5, synth_cutoff = 8000, synth_res = 0, synth_fenv = 0,
    synth_attack = 0.001, synth_decay = 1.5, synth_sustain = 0, synth_release = 1.5,
    synth_reverb = 0.4, note_length = 0.5,
  },
  ["chip"] = {
    synth_amp = 0.25, synth_wave = 1, synth_detune = 0, synth_sub = 0, synth_sine = 0,
    synth_fm = 0, synth_ratio = 2, synth_cutoff = 9000, synth_res = 0, synth_fenv = 0,
    synth_attack = 0.001, synth_decay = 0.1, synth_sustain = 0.8, synth_release = 0.05,
    synth_reverb = 0.05, note_length = 0.15,
  },
}

function Presets.apply(name)
  local p = Presets.values[name]
  if p == nil then return end
  for id, v in pairs(p) do params:set(id, v) end
end

return Presets
