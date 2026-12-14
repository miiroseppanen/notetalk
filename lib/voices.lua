-- voices.lua
-- Voice allocation and output routing.
--
-- Each played note takes a voice slot (1..polyphony). When all slots are
-- busy the oldest note is stolen. Notes go to the internal engine voice,
-- to MIDI, or to both, and every note-on is paired with a note-off.
--
-- Frozen notes (grid FREEZE) hold their slot until unfreeze() and are
-- only stolen when every slot is frozen. The pedal note (K2) is held the
-- same way with frozen = "pedal", so freeze and pedal do not release
-- each other. With latch on, notes have no
-- timed note-off: they ring until the next chord releases them.

local Voices = {}
Voices.__index = Voices

Voices.OUTPUTS = {"synth", "midi", "synth + midi"}

function Voices.new()
  local self = setmetatable({}, Voices)
  self.polyphony = 4
  self.note_length = 0.3      -- seconds
  self.latch = false
  self.output = 1             -- index into Voices.OUTPUTS
  self.midi_dev = nil
  self.midi_ch = 1
  self.chord_ch = 0           -- 0 = same channel as the melody
  self.slots = {}             -- slot -> { note, serial, clock_id, frozen, synth, midi, ch }
  self.serial = 0
  return self
end

function Voices:set_midi_device(n)
  self.midi_dev = midi.connect(n)
end

function Voices:use_synth() return self.output ~= 2 end
function Voices:use_midi() return self.output ~= 1 and self.midi_dev ~= nil end

function Voices:release(slot)
  local v = self.slots[slot]
  if v == nil then return end
  if v.clock_id then clock.cancel(v.clock_id) end
  if v.synth then engine.note_off(slot) end
  if v.midi then self.midi_dev:note_off(v.note, 0, v.ch) end
  self.slots[slot] = nil
end

-- free slot first, then the oldest unfrozen note, then the oldest note
function Voices:pick_slot()
  local oldest, oldest_serial = nil, math.huge
  local any, any_serial = 1, math.huge
  for s = 1, self.polyphony do
    local v = self.slots[s]
    if v == nil then return s end
    if not v.frozen and v.serial < oldest_serial then oldest, oldest_serial = s, v.serial end
    if v.serial < any_serial then any, any_serial = s, v.serial end
  end
  local slot = oldest or any
  self:release(slot)
  return slot
end

-- note: integer midi note, vel: 0..1, frozen: true = hold until
-- unfreeze(), "pedal" = hold until release_pedal(),
-- hold: no timed note-off (chord mode releases the notes itself),
-- opts.role: "melody" (default) or "chord" (harmony, chord mode, pedal;
-- goes to the chord MIDI channel), opts.bend: follows the pitch bend
function Voices:play(note, vel, frozen, hold, opts)
  opts = opts or {}
  -- retrigger instead of stacking: a second note-on for the same MIDI note
  -- would be cut by the first one's note-off. A frozen note is left alone,
  -- and the new note then skips MIDI for the same reason.
  local midi_busy = false
  for s = 1, 8 do
    local v = self.slots[s]
    if v and v.note == note then
      if v.frozen and v.frozen ~= frozen then
        midi_busy = midi_busy or v.midi
      else
        self:release(s)
      end
    end
  end
  local slot = self:pick_slot()
  self.serial = self.serial + 1
  local ch = self.midi_ch
  if opts.role == "chord" and self.chord_ch > 0 then ch = self.chord_ch end
  local v = { note = note, serial = self.serial, ch = ch, frozen = frozen }

  if self:use_synth() then
    engine.note_on(slot, 440 * 2 ^ ((note - 69) / 12), vel, opts.bend and 1 or 0)
    v.synth = true
  end
  if self:use_midi() and not midi_busy then
    self.midi_dev:note_on(note, util.clamp(math.floor(vel * 127 + 0.5), 1, 127), v.ch)
    v.midi = true
  end

  if not (frozen or hold or self.latch) then
    local length = self.note_length
    v.clock_id = clock.run(function()
      clock.sleep(length)
      v.clock_id = nil
      if self.slots[slot] == v then self:release(slot) end
    end)
  end
  self.slots[slot] = v
  return slot
end

-- release slots above a lowered polyphony
function Voices:set_polyphony(n)
  for s = n + 1, 8 do self:release(s) end
  self.polyphony = n
end

-- release every note that is not frozen (latch: before the next chord)
function Voices:release_unfrozen()
  for s = 1, 8 do
    local v = self.slots[s]
    if v and not v.frozen then self:release(s) end
  end
end

-- release the (unfrozen) slots that play one of these notes
function Voices:release_notes(notes)
  for s = 1, 8 do
    local v = self.slots[s]
    if v and not v.frozen then
      for _, n in ipairs(notes) do
        if v.note == n then self:release(s); break end
      end
    end
  end
end

-- hold notes (with their velocities) until unfreeze()
function Voices:freeze(notes, vels)
  self:unfreeze()
  for i, n in ipairs(notes) do self:play(n, vels[i], true, false, { role = i > 1 and "chord" or "melody" }) end
end

function Voices:unfreeze()
  for s = 1, 8 do
    local v = self.slots[s]
    if v and v.frozen == true then self:release(s) end
  end
end

function Voices:release_pedal()
  for s = 1, 8 do
    local v = self.slots[s]
    if v and v.frozen == "pedal" then self:release(s) end
  end
end

function Voices:all_off()
  for s = 1, 8 do self:release(s) end
  engine.all_off()
  if self.midi_dev then
    for ch = 1, 16 do self.midi_dev:cc(123, 0, ch) end
    self.midi_dev:pitchbend(8192, self.midi_ch)
  end
end

-- voices left for new notes while some are frozen (at least one)
function Voices:free_count()
  local n = self.polyphony
  for s = 1, self.polyphony do
    local v = self.slots[s]
    if v and v.frozen then n = n - 1 end
  end
  return math.max(1, n)
end

function Voices:active_count()
  local n = 0
  for s = 1, 8 do if self.slots[s] then n = n + 1 end end
  return n
end

return Voices
