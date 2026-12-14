-- expression.lua
-- Everything that follows the voice between and around the notes:
--
-- * pitch bend: while a melody note sounds, the speech keeps gliding; the
--   difference from the note's detected pitch bends the note (internal
--   synth through the engine's bend bus, MIDI as pitch bend)
-- * MIDI CC: loudness and brightness ("vowel") as two CCs
-- * consonant drums: onsets with no pitch (s, t, k, breaths) play kick,
--   snare or hat by how bright they are
-- * key from voice: a decaying histogram of the sung pitch classes,
--   matched against major / minor key profiles
--
-- The filter following loudness and vowels runs in the engine itself.

local Scales = include("lib/scales")

local Expression = {}
Expression.__index = Expression

local DRUM_NOTES = { [0] = 36, [1] = 38, [2] = 42 }   -- GM kick, snare, closed hat
local DRUM_NAMES = { [0] = "kick", [1] = "snare", [2] = "hat" }
Expression.DRUM_NAMES = DRUM_NAMES

function Expression.new(voices)
  local self = setmetatable({}, Expression)
  self.voices = voices
  self.ref = nil          -- detected (fractional) midi of the bending note
  self.active_until = 0
  self.bend = 0           -- semitones, last sent
  self.midi_bend = 8192
  self.cc_loud, self.cc_bright = -1, -1
  self.hist = {}
  self.last_drum = nil    -- { kind, at } for the screen
  return self
end

-- A new melody note started. ref: its detected pitch (before the scale),
-- bendable: false in chord mode or for grid / loop notes.
function Expression:note_started(ref, bendable, length)
  self.ref = bendable and ref or nil
  self.active_until = util.time() + length
  self:send_bend(0)
end

function Expression:learn(midi, weight)
  -- older notes fade, so the estimate follows a change of key
  for pc, w in pairs(self.hist) do self.hist[pc] = w * 0.97 end
  local pc = math.floor(midi + 0.5) % 12
  self.hist[pc] = (self.hist[pc] or 0) + (weight or 1)
end

function Expression:estimate_key()
  return Scales.estimate_key(self.hist)
end

function Expression:send_bend(b)
  if math.abs(b - self.bend) < 0.03 and not (b == 0 and self.bend ~= 0) then return end
  self.bend = b
  engine.bend(b)
  local v = self.voices
  if v:use_midi() then
    local range = params:get("midi_bend_range")
    local value = util.clamp(math.floor(8192 + b / range * 8191 + 0.5), 0, 16383)
    if value ~= self.midi_bend then
      self.midi_bend = value
      v.midi_dev:pitchbend(value, v.midi_ch)
    end
  end
end

-- Called for every pitch frame (~50 Hz).
function Expression:frame(det, amp_floor)
  -- pitch bend
  local range = params:get("bend_range")
  -- (not while a new syllable is being measured, and not for jumps beyond
  -- the range: those are the next note, not a glide)
  if self.ref and range > 0 and util.time() < self.active_until and not det.window_open then
    if det.hz > 0 and det.clarity >= det.min_clarity then
      local b = Scales.hz_to_midi(det.hz) - self.ref
      if math.abs(b) <= range + 0.5 then self:send_bend(util.clamp(b, -range, range)) end
    end
  end

  -- loudness and brightness CCs (only when sound is there for brightness)
  local v = self.voices
  if params:get("cc_out") == 2 and v:use_midi() then
    local db = det.amp > 0 and 20 * math.log(det.amp, 10) or -100
    local loud = math.floor(util.clamp((db + 50) / 40, 0, 1) * 127 + 0.5)
    if math.abs(loud - self.cc_loud) >= 2 then
      self.cc_loud = loud
      v.midi_dev:cc(params:get("cc_loud"), loud, v.midi_ch)
    end
    if det.amp > amp_floor and det.centroid > 0 then
      local c = util.clamp(det.centroid, 300, 4000)
      local bright = math.floor(math.log(c / 300) / math.log(4000 / 300) * 127 + 0.5)
      if math.abs(bright - self.cc_bright) >= 2 then
        self.cc_bright = bright
        v.midi_dev:cc(params:get("cc_bright"), bright, v.midi_ch)
      end
    end
  end
end

-- kind 0 kick / 1 snare / 2 hat from the brightness of the consonant
function Expression.drum_kind(centroid)
  local split = params:get("drum_split")
  if centroid < split then return 0 end
  if centroid < split * 2.5 then return 1 end
  return 2
end

function Expression:drum(kind, vel)
  local v = self.voices
  vel = vel * params:get("drum_level")
  if v:use_synth() then engine.drum(kind, vel) end
  if v:use_midi() then
    local ch = params:get("drum_channel")
    local note = DRUM_NOTES[kind]
    v.midi_dev:note_on(note, util.clamp(math.floor(vel * 127 + 0.5), 1, 127), ch)
    clock.run(function()
      clock.sleep(0.05)
      v.midi_dev:note_off(note, 0, ch)
    end)
  end
  self.last_drum = { kind = kind, at = util.time() }
end

return Expression
