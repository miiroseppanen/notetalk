-- scales.lua
-- Pitch helpers: hz <-> midi, scale quantization, note names.

local Scales = {}

Scales.names = {"chromatic", "major", "minor", "dorian", "mixolydian", "pentatonic", "minor pent"}

Scales.degrees = {
  ["chromatic"] = {0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11},
  ["major"] = {0, 2, 4, 5, 7, 9, 11},
  ["minor"] = {0, 2, 3, 5, 7, 8, 10},
  ["dorian"] = {0, 2, 3, 5, 7, 9, 10},
  ["mixolydian"] = {0, 2, 4, 5, 7, 9, 10},
  ["pentatonic"] = {0, 2, 4, 7, 9},
  ["minor pent"] = {0, 3, 5, 7, 10},
}

local NOTE_NAMES = {"C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"}
Scales.note_names = NOTE_NAMES

function Scales.hz_to_midi(hz)
  if hz == nil or hz <= 0 then return nil end
  return 69 + 12 * math.log(hz / 440, 2)
end

function Scales.midi_to_hz(note)
  return 440 * 2 ^ ((note - 69) / 12)
end

function Scales.note_name(note)
  if note == nil then return "--" end
  local n = math.floor(note + 0.5)
  return NOTE_NAMES[(n % 12) + 1] .. tostring(n // 12 - 1)
end

-- Snap a fractional midi note to the nearest note of the scale.
function Scales.quantize(note, scale_name, root)
  if note == nil then return nil end
  local degrees = Scales.degrees[scale_name] or Scales.degrees["chromatic"]
  root = root or 0
  local best, best_dist = nil, math.huge
  local octave = math.floor((note - root) / 12)
  for o = octave - 1, octave + 1 do
    for _, d in ipairs(degrees) do
      local candidate = o * 12 + root + d
      local dist = math.abs(candidate - note)
      if dist < best_dist then
        best, best_dist = candidate, dist
      end
    end
  end
  return best
end

-- Harmony presets. Each entry is a list of target intervals in semitones
-- above the played note. Fractional targets (3.5 = "a third") are snapped
-- to the nearest note of the current scale, so the harmony follows the key:
-- in major a third above C is E, above D it is F.
-- "chord" is not a list of intervals: see Scales.chord() and chord mode in
-- notetalk.lua (diatonic chord with voice leading, held like a pad).
Scales.harmony_names = {"off", "3rd", "5th", "triad", "7th chord", "octave", "power", "open triad", "chord"}

Scales.harmony = {
  ["off"] = {},
  ["3rd"] = {3.5},
  ["5th"] = {7},
  ["triad"] = {3.5, 7},
  ["7th chord"] = {3.5, 7, 10.5},
  ["octave"] = {12},
  ["power"] = {7, 12},
  ["open triad"] = {7, 15.5},
}

-- in chromatic there is no key to follow, so use major-chord intervals
local CHROMATIC_TARGET = { [3.5] = 4, [10.5] = 11, [15.5] = 16 }

-- Returns the harmony notes (not including note itself) for a note that is
-- already on the scale. Notes are ascending and never repeat note.
function Scales.harmonize(note, harmony_name, scale_name, root)
  local targets = Scales.harmony[harmony_name]
  local out = {}
  if note == nil or targets == nil then return out end
  local chromatic = (scale_name == "chromatic") or Scales.degrees[scale_name] == nil
  local prev = note
  for _, t in ipairs(targets) do
    local h
    if chromatic then
      h = note + (CHROMATIC_TARGET[t] or math.floor(t + 0.5))
    else
      h = Scales.quantize(note + t, scale_name, root)
    end
    if h > prev then
      out[#out + 1] = h
      prev = h
    end
  end
  return out
end

-- Chord mode ------------------------------------------------------------

local TRIAD_SUFFIX = { ["4,7"] = "", ["3,7"] = "m", ["3,6"] = "dim", ["4,8"] = "+",
  ["2,7"] = "sus2", ["5,7"] = "sus4", ["4,9"] = "6", ["3,8"] = "m+5", ["2,5"] = "sus", ["5,10"] = "sus" }

-- The diatonic triad built on a scale note: every other note of the scale,
-- so in major C gives C E G, D gives D F A. Pentatonic scales give their
-- own open chords (C E A). In chromatic there is no key, so a major triad.
-- Returns the pitch classes {root, 3rd, 5th} and a suffix for the name
-- ("" major, "m" minor, "dim", ...).
function Scales.chord(note, scale_name, root)
  local degrees = Scales.degrees[scale_name]
  local intervals
  if degrees == nil or scale_name == "chromatic" then
    intervals = {0, 4, 7}
  else
    local pc = (note - root) % 12
    local i = 1
    for k, d in ipairs(degrees) do if d == pc then i = k end end
    local n = #degrees
    intervals = {}
    for step = 0, 2 do
      local k = i + step * 2
      local d = degrees[(k - 1) % n + 1] + 12 * ((k - 1) // n)
      intervals[#intervals + 1] = d - degrees[i]
    end
  end
  local pcs = {}
  for k, iv in ipairs(intervals) do pcs[k] = (note + iv) % 12 end
  local suffix = TRIAD_SUFFIX[intervals[2] .. "," .. intervals[3]] or "~"
  return pcs, suffix
end

local function sorted(t)
  local c = {}
  for i, v in ipairs(t) do c[i] = v end
  table.sort(c)
  return c
end

-- Voice the pitch classes with the least movement from the previous chord.
-- Tries every close-position inversion in every octave inside lo..hi.
-- Cost = total movement of the voices (sorted, top to top) plus a light
-- pull towards anchor (the spoken note), so the chord follows the
-- register of the voice and does not drift away over time.
-- Without a previous chord the chord is built in root position on anchor.
function Scales.voice_lead(pcs, prev, anchor, lo, hi)
  local n = #pcs
  if prev == nil or #prev == 0 then
    local base = anchor - ((anchor - pcs[1]) % 12)
    local out = {}
    local last = base - 1
    for _, pc in ipairs(pcs) do
      local v = last + 1 + ((pc - (last + 1)) % 12)
      out[#out + 1] = v
      last = v
    end
    return out
  end
  local p = sorted(prev)
  local best, best_cost = nil, math.huge
  for inv = 0, n - 1 do
    for oct = math.floor(lo / 12) - 1, math.ceil(hi / 12) + 1 do
      local v = {}
      local first = pcs[inv + 1] + 12 * oct
      local last = first - 1
      for k = 0, n - 1 do
        local pc = pcs[(inv + k) % n + 1]
        local note = last + 1 + ((pc - (last + 1)) % 12)
        v[#v + 1] = note
        last = note
      end
      if v[1] >= lo and v[n] <= hi then
        local cost, mean = 0, 0
        for k = 1, n do
          -- match voices from the top, so a smaller previous chord still
          -- compares its upper voices
          local pv = p[#p - n + k] or p[1]
          cost = cost + math.abs(v[k] - pv)
          mean = mean + v[k] / n
        end
        cost = cost + 0.25 * math.abs(mean - anchor)
        if cost < best_cost then best, best_cost = v, cost end
      end
    end
  end
  return best or Scales.voice_lead(pcs, nil, anchor, lo, hi)
end

-- Key from voice --------------------------------------------------------

-- Krumhansl-Kessler key profiles (major, minor), from the tonic up.
local PROFILE = {
  major = {6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88},
  minor = {6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17},
}

local function correlation(a, b)
  local n, ma, mb = #a, 0, 0
  for i = 1, n do ma, mb = ma + a[i] / n, mb + b[i] / n end
  local num, da, db = 0, 0, 0
  for i = 1, n do
    num = num + (a[i] - ma) * (b[i] - mb)
    da = da + (a[i] - ma) ^ 2
    db = db + (b[i] - mb) ^ 2
  end
  if da == 0 or db == 0 then return 0 end
  return num / math.sqrt(da * db)
end

-- hist: pitch class (0..11) -> weight. Returns root (0..11), "major" or
-- "minor" and the correlation (-1..1), or nil when there is no data.
function Scales.estimate_key(hist)
  local h, total = {}, 0
  for pc = 0, 11 do h[pc + 1] = hist[pc] or 0; total = total + h[pc + 1] end
  if total == 0 then return nil end
  local best_root, best_mode, best_r = nil, nil, -2
  for root = 0, 11 do
    for _, mode in ipairs({"major", "minor"}) do
      local rot = {}
      for i = 0, 11 do rot[i + 1] = h[((i + root) % 12) + 1] end
      local r = correlation(rot, PROFILE[mode])
      if r > best_r then best_root, best_mode, best_r = root, mode, r end
    end
  end
  return best_root, best_mode, best_r
end

return Scales
