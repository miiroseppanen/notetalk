-- detector.lua
-- Turns the engine's analysis stream into note events.
--
-- Input:  onset(now, amp)                  -- from /notetalk/onset
--         pitch(now, hz, clarity, amp)     -- from /notetalk/pitch (~50 Hz)
-- Output: pitch() returns a note event when an onset window closes, and
--         onset() returns one when a new onset cuts an open window short
--         (so fast syllables are not lost):
--         { midi = <fractional midi>, hz = <hz>, clarity = <0..1>, amp = <peak amp> }
--
-- Phase 0 implements the "onset" trigger mode: every onset opens a short
-- window, and the median pitch of the confident frames in that window
-- becomes the note. This suits speech, where pitch glides constantly.

local Scales = include("lib/scales")

local Detector = {}
Detector.__index = Detector

local function median(t)
  local n = #t
  if n == 0 then return nil end
  table.sort(t)
  if n % 2 == 1 then return t[(n + 1) // 2] end
  return (t[n // 2] + t[n // 2 + 1]) / 2
end

function Detector.new()
  local self = setmetatable({}, Detector)
  self.window = 0.08       -- seconds of pitch collected after an onset
  self.min_clarity = 0.6   -- frames below this clarity are ignored
  self.window_open = false
  self.window_end = 0
  self.frames = {}
  self.peak_amp = 0
  -- live values for the UI
  self.hz = 0
  self.clarity = 0
  self.amp = 0
  return self
end

-- Builds a note event from the frames collected so far, or nil.
function Detector:close_window()
  self.window_open = false
  local m = median(self.frames)
  self.frames = {}
  if m == nil then return nil end
  return {
    midi = m,
    hz = Scales.midi_to_hz(m),
    clarity = self.clarity,
    amp = self.peak_amp,
  }
end

function Detector:onset(now, amp)
  -- an onset during an open window closes it early: if it already has
  -- confident pitch frames, that note is played now instead of dropped
  local ev = nil
  if self.window_open then ev = self:close_window() end
  self.window_open = true
  self.window_end = now + self.window
  self.frames = {}
  self.peak_amp = amp or 0
  return ev
end

function Detector:pitch(now, hz, clarity, amp)
  self.hz, self.clarity, self.amp = hz, clarity, amp
  if not self.window_open then return nil end

  if amp > self.peak_amp then self.peak_amp = amp end
  if clarity >= self.min_clarity and hz > 0 then
    self.frames[#self.frames + 1] = Scales.hz_to_midi(hz)
  end

  if now < self.window_end then return nil end
  return self:close_window()
end

return Detector
