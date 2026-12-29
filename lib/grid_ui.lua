-- grid_ui.lua
-- Live controls on a 16x8 grid. All settings stay in PARAMS; the grid
-- only plays and performs.
--
-- Rows 1-7: note field. Only notes of the current scale. Columns step
--           up the scale, each row starts one octave above the row below
--           it (bottom row = lowest, starting at the root at or below
--           "lowest note"). Root notes are brighter; played notes flash.
--           tap  = play the note
--           hold = speech rhythm plays the held notes in turn
-- Row 8:    1-4  phrase slots A-D
--                empty: hold and speak to record, release to loop
--                full:  tap = play / stop, hold 1 s = clear,
--                       hold + tap a note = transpose the phrase
--           13   FREEZE  hold the last chord as a drone
--           14   LATCH   notes ring until the next note
--           15   LISTEN  lit = speech plays notes; off = speech is ignored
--                        (loops, taps and freeze keep going)
--           16   PANIC   all notes off, stop loops, release freeze and pedal
--           (LISTEN = norns K3, PANIC = K2 + K3)

local Scales = include("lib/scales")

local GridUI = {}
GridUI.__index = GridUI

local ROWS = 7
local COLS = 16
local SLOTS = 4
local X_FREEZE, X_LATCH, X_LISTEN, X_PANIC = 13, 14, 15, 16
local CLEAR_HOLD = 1.0   -- seconds
local TAP_VEL = 0.8
local BAR = 4            -- beats

-- opts.play(note, vel, source): plays a note that is on the scale
-- opts.voices: the voice allocator (freeze / latch / all_off)
-- opts.panic(): stops everything, including the pedal; calls GridUI:panic()
function GridUI.new(opts)
  local self = setmetatable({}, GridUI)
  self.play = opts.play
  self.voices = opts.voices
  self.on_panic = opts.panic
  self.freeze = false
  self.latch = false
  self.listen = true
  self.held = {}          -- held note cells in press order: { x, y, note }
  self.arp_i = 0
  self.flash = {}         -- midi note -> brightness, decays each frame
  self.last_chord = nil   -- { notes = {}, vels = {} }
  self.panic_flash = 0
  self.slots = {}
  for i = 1, SLOTS do
    self.slots[i] = { events = {}, length = 0, shift = 0, playing = false, clock_id = nil }
  end
  self.rec = nil          -- { slot, start, events } while recording
  self.slot_down = nil    -- { slot, at, touched } while a full slot is held
  self.map_key = nil
  self.frame = 0
  self.dirty = true

  self.g = grid.connect()
  self.g.key = function(x, y, z) self:key(x, y, z) end
  self.metro = metro.init(function() self:tick() end, 1 / 30)
  self.metro:start()
  return self
end

-- scale layout --------------------------------------------------------

-- Rebuilds the note field when scale, root or lowest note change.
function GridUI:update_map()
  local scale = Scales.names[params:get("scale")]
  local root = params:get("root") - 1
  local lo = params:get("note_min")
  local key = scale .. "/" .. root .. "/" .. lo
  if key == self.map_key then return end
  self.map_key = key

  local degrees = Scales.degrees[scale] or Scales.degrees["chromatic"]
  local in_scale = {}
  for _, d in ipairs(degrees) do in_scale[(root + d) % 12] = true end
  self.notes, self.index = {}, {}
  for n = 0, 127 do
    if in_scale[n % 12] then
      self.notes[#self.notes + 1] = n
      self.index[n] = #self.notes
    end
  end
  self.scale, self.root = scale, root

  local base = lo - ((lo - root) % 12)
  if base < 0 then base = base + 12 end
  local base_i = self.index[base]
  self.map = {}
  for y = 1, ROWS do
    self.map[y] = {}
    for x = 1, COLS do
      self.map[y][x] = self.notes[base_i + (ROWS - y) * #degrees + (x - 1)]
    end
  end
  self.dirty = true
end

-- index of a note in the scale (off-scale notes snap to the nearest one)
function GridUI:index_of(note)
  local i = self.index[note]
  if i then return i end
  local q = util.clamp(Scales.quantize(note, self.scale, self.root), 0, 127)
  return self.index[q] or 1
end

-- moves a note by a number of scale steps
function GridUI:shift(note, steps)
  if steps == 0 then return note end
  local i = util.clamp(self:index_of(note) + steps, 1, #self.notes)
  return self.notes[i]
end

-- called by notetalk ----------------------------------------------------

-- With note cells held, the next held note in turn, otherwise nil.
function GridUI:next_held()
  if #self.held == 0 then return nil end
  self.arp_i = self.arp_i % #self.held + 1
  return self.held[self.arp_i].note
end

-- Every played chord, from any source, passes through here.
function GridUI:played(chord, vels, source)
  for _, n in ipairs(chord) do self.flash[n] = 15 end
  self.last_chord = { notes = chord, vels = vels }
  if self.rec and source ~= "phrase" then
    local now = clock.get_beats()
    if self.rec.start == nil then self.rec.start = now end
    local ev = self.rec.events
    ev[#ev + 1] = { t = now - self.rec.start, note = chord[1], vel = vels[1] }
  end
  self.dirty = true
end

function GridUI:panic()
  for i = 1, SLOTS do self:stop_slot(i) end
  self.freeze = false
  self.voices:all_off()
  self.panic_flash = 6
  self.dirty = true
end

-- LISTEN is also on norns K3
function GridUI:toggle_freeze()
  self.freeze = not self.freeze
  if self.freeze and self.last_chord then
    self.voices:freeze(self.last_chord.notes, self.last_chord.vels)
  else
    self.voices:unfreeze()
  end
  self.dirty = true
end

function GridUI:toggle_listen()
  self.listen = not self.listen
  self.dirty = true
end

-- phrases ---------------------------------------------------------------

function GridUI:stop_slot(i)
  local s = self.slots[i]
  if s.clock_id then clock.cancel(s.clock_id) end
  s.clock_id = nil
  s.playing = false
end

function GridUI:start_slot(i)
  local s = self.slots[i]
  self:stop_slot(i)
  s.playing = true
  s.clock_id = clock.run(function()
    clock.sync(BAR)
    local t0 = clock.get_beats()
    while true do
      for _, e in ipairs(s.events) do
        local wait = t0 + e.t - clock.get_beats()
        if wait > 0 then clock.sleep(wait * clock.get_beat_sec()) end
        self.play(self:shift(e.note, s.shift), e.vel, "phrase")
      end
      t0 = t0 + s.length
      local wait = t0 - clock.get_beats()
      if wait > 0 then clock.sleep(wait * clock.get_beat_sec()) end
    end
  end)
  self.dirty = true
end

function GridUI:slot_key(i, z)
  local s = self.slots[i]
  if z == 1 then
    if #s.events == 0 then
      if self.rec == nil then self.rec = { slot = i, start = nil, events = {} } end
    else
      self.slot_down = { slot = i, at = util.time(), touched = false }
    end
  else
    if self.rec and self.rec.slot == i then
      local r = self.rec
      self.rec = nil
      if #r.events > 0 then
        local dur = clock.get_beats() - r.start
        s.events = r.events
        s.length = math.max(1, math.ceil(dur / BAR)) * BAR
        s.shift = 0
        self:start_slot(i)
      end
    elseif self.slot_down and self.slot_down.slot == i then
      local d = self.slot_down
      self.slot_down = nil
      if not d.touched then
        if util.time() - d.at >= CLEAR_HOLD then
          self:stop_slot(i)
          s.events, s.length, s.shift = {}, 0, 0
        elseif s.playing then
          self:stop_slot(i)
        else
          self:start_slot(i)
        end
      end
    end
  end
  self.dirty = true
end

-- keys ------------------------------------------------------------------

function GridUI:note_key(x, y, z)
  self:update_map()
  local note = self.map[y][x]
  if note == nil then return end

  -- full phrase slot held: the tapped note becomes the phrase's new start
  if self.slot_down then
    if z == 1 then
      local s = self.slots[self.slot_down.slot]
      s.shift = self:index_of(note) - self:index_of(s.events[1].note)
      self.slot_down.touched = true
    end
    return
  end

  if z == 1 then
    self.held[#self.held + 1] = { x = x, y = y, note = note }
    self.play(note, TAP_VEL, "grid")
  else
    for i = #self.held, 1, -1 do
      local h = self.held[i]
      if h.x == x and h.y == y then table.remove(self.held, i) end
    end
    if #self.held == 0 then self.arp_i = 0 end
  end
  self.dirty = true
end

function GridUI:key(x, y, z)
  if y <= ROWS then
    self:note_key(x, y, z)
  elseif x <= SLOTS then
    self:slot_key(x, z)
  elseif z == 1 then
    if x == X_FREEZE then
      self:toggle_freeze()
    elseif x == X_LATCH then
      self.latch = not self.latch
      self.voices.latch = self.latch
      if not self.latch then self.voices:release_unfrozen() end
    elseif x == X_LISTEN then
      self:toggle_listen()
    elseif x == X_PANIC then
      self.on_panic()
    end
    self.dirty = true
  end
end

-- drawing ---------------------------------------------------------------

function GridUI:tick()
  self.frame = self.frame + 1
  for n, v in pairs(self.flash) do
    self.flash[n] = (v > 1) and (v - 1) or nil
    self.dirty = true
  end
  if self.panic_flash > 0 then
    self.panic_flash = self.panic_flash - 1
    self.dirty = true
  end
  if self.rec and self.frame % 8 == 0 then self.dirty = true end
  if self.dirty then self:redraw() end
end

function GridUI:redraw()
  self.dirty = false
  self:update_map()
  local g = self.g
  g:all(0)

  local held = {}
  for _, h in ipairs(self.held) do held[h.x .. "," .. h.y] = true end
  local lo, hi = params:get("note_min"), params:get("note_max")
  for y = 1, ROWS do
    for x = 1, COLS do
      local n = self.map[y][x]
      if n then
        local l
        if held[x .. "," .. y] then
          l = 15
        else
          l = (n % 12 == self.root) and 4 or 2
          if n < lo or n > hi then l = l - 1 end
          l = math.max(l, self.flash[n] or 0)
        end
        g:led(x, y, l)
      end
    end
  end

  local blink = (self.frame // 8) % 2 == 0
  for i = 1, SLOTS do
    local s = self.slots[i]
    local l = 2
    if self.rec and self.rec.slot == i then
      l = blink and 15 or 4
    elseif s.playing then
      l = 12
    elseif #s.events > 0 then
      l = 6
    end
    g:led(i, ROWS + 1, l)
  end
  g:led(X_FREEZE, ROWS + 1, self.freeze and 15 or 3)
  g:led(X_LATCH, ROWS + 1, self.latch and 15 or 3)
  g:led(X_LISTEN, ROWS + 1, self.listen and 15 or 3)
  g:led(X_PANIC, ROWS + 1, self.panic_flash > 0 and 15 or 3)
  g:refresh()
end

function GridUI:cleanup()
  if self.metro then self.metro:stop() end
  for i = 1, SLOTS do self:stop_slot(i) end
  self.g:all(0)
  self.g:refresh()
end

return GridUI
