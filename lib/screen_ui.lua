-- screen_ui.lua
-- The 128x64 screen.
--
--  +--------------------------------------------------------------+
--  | mic+level onset [L][P][F][H] 1/16              [ PRESET ]     |  header
--  |                                         |                    |
--  |  voice ribbon: dim line = detected      |   big note name    |
--  |  pitch, bright bars = played notes,     |   voice pips       |
--  |  solid line = pedal, dashed = frozen,   |   root + scale     |
--  |  dotted lines = root notes              |                    |
--  |--------------------------------------------------------------|
--  |  (o) E1          [#] E2              /\ E3                   |  encoders
--  +--------------------------------------------------------------+
--
-- Each encoder has its own shape (E1 circle, E2 square, E3 triangle).
-- Holding K1 inverts the encoder row and shows the shift page. Turning an
-- encoder shows its value as text for a moment.
--
-- Drawing uses only rects, pixels and the default font, so it stays
-- cheap on the Pi 3 of the original norns and the shield.

local Scales = include("lib/scales")

local ScreenUI = {}
ScreenUI.__index = ScreenUI

local RIB_X, RIB_Y, RIB_W, RIB_H = 0, 10, 88, 38
local SPAN = 19            -- semitones shown in the ribbon (2 px each)
local PANEL_X = 92
local ENC_Y = 52
local SHOW_VALUE = 1.0     -- seconds an encoder value stays as text

-- Chunky 3x5 glyphs for the big note name, drawn 4x as rects.
local GLYPHS = {
  A = {"010", "101", "111", "101", "101"},
  B = {"110", "101", "110", "101", "110"},
  C = {"011", "100", "100", "100", "011"},
  D = {"110", "101", "101", "101", "110"},
  E = {"111", "100", "110", "100", "111"},
  F = {"111", "100", "110", "100", "100"},
  G = {"011", "100", "101", "101", "011"},
  ["-"] = {"000", "000", "111", "000", "000"},
}

local SCALE_SHORT = {
  chromatic = "chrom", major = "maj", minor = "min", dorian = "dor",
  mixolydian = "mixo", pentatonic = "pent", ["minor pent"] = "m.pent",
}

function ScreenUI.new(ctx)
  -- ctx: detector, voices, last ({ note, at }), gridui (may be nil),
  --      quantize_name(), preset_name()
  local self = setmetatable({}, ScreenUI)
  self.ctx = ctx
  self.pitch = {}          -- ring buffers, one entry per column
  self.note = {}
  self.drums = {}           -- consonant drum hits per column (0 kick, 1 snare, 2 hat)
  self.drum_pending = nil
  self.toast_text, self.toast_until = nil, 0
  self.head = 0
  self.center = 60         -- ribbon center note, follows the played notes
  self.touched = { 0, 0, 0 }
  self.onset_flash = 0
  for i = 1, RIB_W do self.pitch[i], self.note[i], self.drums[i] = false, false, false end
  return self
end

function ScreenUI:touch(n) self.touched[n] = util.time() end
function ScreenUI:onset() self.onset_flash = 4 end
function ScreenUI:panic() self:toast("ALL NOTES OFF") end
function ScreenUI:drum(kind) self.drum_pending = kind end

-- a short message in an inverted box over the screen
function ScreenUI:toast(text, seconds)
  self.toast_text = text
  self.toast_until = util.time() + (seconds or 1.2)
end

-- Called once per screen frame: push one column into the ribbon.
function ScreenUI:tick()
  local ctx = self.ctx
  local det = ctx.detector
  if self.onset_flash > 0 then self.onset_flash = self.onset_flash - 1 end

  self.head = self.head % RIB_W + 1
  local h = self.head
  local p = false
  if det.hz > 0 and det.clarity >= det.min_clarity then p = Scales.hz_to_midi(det.hz) end
  self.pitch[h] = p
  self.drums[h] = self.drum_pending or false
  self.drum_pending = nil

  -- a note bar lasts for the note length (or until the next note with latch)
  local last = ctx.last
  local n = false
  if last.held then
    n = last.note   -- chord mode: the chord rings until it is released
  elseif last.note then
    local len = ctx.voices.latch and math.huge or math.max(ctx.voices.note_length, 0.08)
    if util.time() - last.at < len then n = last.note end
  end
  self.note[h] = n

  -- follow the played note slowly so the ribbon does not jump
  local target = last.note or (p or self.center)
  self.center = self.center + (target - self.center) * 0.08
end

-- note -> y in the ribbon, or nil when outside
function ScreenUI:note_y(note)
  local lo = self.center - SPAN / 2
  local y = RIB_Y + RIB_H - 1 - math.floor((note - lo) * (RIB_H - 1) / SPAN + 0.5)
  if y < RIB_Y or y > RIB_Y + RIB_H - 1 then return nil end
  return y
end

local function text(x, y, s, l)
  screen.level(l)
  screen.move(x, y)
  screen.text(s)
end

local function text_right(x, y, s, l)
  screen.level(l)
  screen.move(x, y)
  screen.text_right(s)
end

local function rect(x, y, w, h, l)
  screen.level(l)
  screen.rect(x, y, w, h)
  screen.fill()
end

local function box(x, y, w, h, l)
  screen.level(l)
  screen.rect(x + 0.5, y + 0.5, w - 1, h - 1)
  screen.stroke()
end

local function big_glyph(x, y, ch, l, s)
  local g = GLYPHS[ch]
  if g == nil then return x end
  screen.level(l)
  for row = 1, 5 do
    local bits = g[row]
    local c = 1
    while c <= 3 do
      if bits:sub(c, c) == "1" then
        local c2 = c
        while c2 < 3 and bits:sub(c2 + 1, c2 + 1) == "1" do c2 = c2 + 1 end
        screen.rect(x + (c - 1) * s, y + (row - 1) * s, (c2 - c + 1) * s, s)
        screen.fill()
        c = c2 + 1
      else
        c = c + 1
      end
    end
  end
  return x + 4 * s
end

function ScreenUI:draw_header()
  local ctx = self.ctx
  local g = ctx.gridui

  -- source icon (mic = input, reel = sample) and level (7 ticks)
  if ctx.source() == 1 then
    rect(1, 1, 3, 4, 10)
    rect(2, 5, 1, 1, 10)
  else
    box(0, 1, 5, 5, 10)
    rect(2, 3, 1, 1, 10)
  end
  local lvl = math.floor(util.clamp(math.sqrt(ctx.detector.amp) * 2, 0, 1) * 7 + 0.5)
  for i = 0, 6 do rect(6 + i * 2, 2, 1, 3, i < lvl and 13 or 2) end

  -- onset blink
  rect(21, 1, 4, 4, self.onset_flash > 0 and 15 or 2)

  -- mode chips: L(isten) P(edal) F(reeze) H(old = latch)
  local x = 27
  local chips = { { "L", g and g.listen }, { "P", ctx.pedal.on },
    { "F", g and g.freeze }, { "H", g and g.latch } }
  for _, c in ipairs(chips) do
    if c[2] then
      rect(x, 0, 8, 7, 12)
      text(x + 2, 6, c[1], 0)
    else
      box(x, 0, 8, 7, 3)
      text(x + 2, 6, c[1], 3)
    end
    x = x + 9
  end

  -- quantize
  local q = ctx.quantize_name()
  text(64, 6, q, q == "off" and 3 or 10)

  -- preset as an inverted tag
  local name = string.upper(ctx.preset_name())
  local w = screen.text_extents(name) + 4
  rect(128 - w, 0, w, 7, 15)
  text_right(126, 6, name, 0)
end

function ScreenUI:draw_ribbon()
  local ctx = self.ctx

  -- dotted lines on root notes
  local root = params:get("root") - 1
  local lo = math.ceil(self.center - SPAN / 2)
  for n = lo, lo + SPAN do
    if n % 12 == root then
      local y = self:note_y(n)
      if y then
        screen.level(2)
        for x = RIB_X, RIB_X + RIB_W - 1, 3 do screen.pixel(x, y) end
        screen.fill()
      end
    end
  end

  -- pedal note as a solid line, frozen notes as dashed lines
  for s = 1, 8 do
    local v = ctx.voices.slots[s]
    if v and v.frozen == "pedal" then
      -- usually below the view: then it lies on the bottom edge
      local y = self:note_y(v.note)
      if y == nil and v.note < self.center then y = RIB_Y + RIB_H - 1 end
      if y then rect(RIB_X, y, RIB_W, 1, 5) end
    elseif v and v.frozen then
      local y = self:note_y(v.note)
      if y then
        screen.level(6)
        for x = RIB_X, RIB_X + RIB_W - 1, 6 do
          screen.rect(x, y, 4, 1)
        end
        screen.fill()
      end
    end
  end

  -- the note sounding now is drawn taller over its whole run
  local cur = self.note[self.head]
  local run = 0
  while cur and run < RIB_W and self.note[(self.head - run - 1) % RIB_W + 1] == cur do
    run = run + 1
  end

  -- detected pitch: one dim pixel per column, filled in one go
  screen.level(3)
  for i = 1, RIB_W do
    local p = self.pitch[(self.head + i - 1) % RIB_W + 1]
    local y = p and self:note_y(p)
    if y then screen.pixel(RIB_X + i - 1, y) end
  end
  screen.fill()

  -- note bars, oldest on the left; columns with the same note and
  -- brightness are merged into one rect. Newer bars are brighter.
  local start, run_note, run_l, run_tall = nil, nil, nil, nil
  local function flush(i)
    if start then
      local y = self:note_y(run_note)
      if y then
        if run_tall then rect(RIB_X + start - 1, y - 2, i - start, 5, 15)
        else rect(RIB_X + start - 1, y - 1, i - start, 3, run_l) end
      end
    end
    start = nil
  end
  for i = 1, RIB_W do
    local n = self.note[(self.head + i - 1) % RIB_W + 1]
    local tall = n and i > RIB_W - run
    local l = math.floor(4 + 11 * i / RIB_W) // 2 * 2
    if start and not (n == run_note and l == run_l and tall == run_tall) then flush(i) end
    if n and start == nil then start, run_note, run_l, run_tall = i, n, l, tall end
  end
  flush(RIB_W + 1)

  -- consonant drums as ticks along the top edge: hat short, snare
  -- medium, kick long
  for i = 1, RIB_W do
    local k = self.drums[(self.head + i - 1) % RIB_W + 1]
    if k then
      local h = (k == 2) and 1 or ((k == 1) and 2 or 3)
      rect(RIB_X + i - 1, RIB_Y, 1, h, 12)
    end
  end

  rect(RIB_X + RIB_W + 1, RIB_Y, 1, RIB_H, 2)
end

function ScreenUI:draw_panel()
  local ctx = self.ctx
  local last = ctx.last

  -- big note name, bright right after a note
  local age = util.time() - last.at
  local l = age < 0.3 and 15 or 7
  if last.chord then
    -- chord mode: chord name, letter big and the rest (#, m, dim...) small
    local l2 = last.held and l or 4
    local x = big_glyph(PANEL_X + 1, 12, last.chord:sub(1, 1), l2, 4)
    local rest = last.chord:sub(2)
    local sharp = rest:sub(1, 1) == "#"
    if sharp then text(x, 17, "#", l2); rest = rest:sub(2) end
    text(x, sharp and 25 or 17, rest, l2)
  elseif last.note then
    local name = Scales.note_names[(last.note % 12) + 1]
    local x = big_glyph(PANEL_X + 1, 12, name:sub(1, 1), l, 4)
    if #name > 1 then text(x, 17, "#", l) end
    text(x, 31, tostring(last.note // 12 - 1), math.max(l - 6, 3))
  else
    big_glyph(PANEL_X + 1, 12, "-", 4, 4)
  end

  -- voice pips: filled = sounding, dot = frozen, outline = free
  local poly = params:get("polyphony")
  local size, step = 6, 8
  if poly > 4 then size, step = 3, 4 end
  for s = 1, poly do
    local x, y = PANEL_X + 1 + (s - 1) * step, 35
    local v = ctx.voices.slots[s]
    if v and v.frozen and size < 6 then
      rect(x, y, size, size, 6)
    elseif v and v.frozen then
      box(x, y, size, size, 9)
      rect(x + size // 2 - 1, y + size // 2 - 1, 2, 2, 9)
    elseif v then
      rect(x, y, size, size, 15)
    else
      box(x, y, size, size, 4)
    end
  end

  -- key and scale
  local scale = Scales.names[params:get("scale")]
  text(PANEL_X + 1, 48, Scales.note_names[params:get("root")] .. " " .. (SCALE_SHORT[scale] or scale), 5)
end

-- encoder shapes: 1 circle, 2 square, 3 triangle
local function enc_icon(n, x, y, l)
  screen.level(l)
  if n == 1 then
    screen.circle(x + 2.5, y + 2.5, 2.5)
    screen.fill()
  elseif n == 2 then
    screen.rect(x, y, 5, 5)
    screen.fill()
  else
    for j = 0, 4 do
      local half = j // 2
      screen.rect(x + 2 - half, y + j, 1 + 2 * half, 1)
    end
    screen.fill()
  end
end

local function meter(x, y, w, v, frame_l, fill_l)
  box(x, y, w, 7, frame_l)
  local fw = math.floor((w - 2) * util.clamp(v, 0, 1) + 0.5)
  if fw > 0 then rect(x + 1, y + 1, fw, 5, fill_l) end
end

function ScreenUI:draw_encoders(shift, values)
  local y = ENC_Y
  local fg, dim = 15, 5
  if shift then
    rect(0, y - 2, 128, 14, 15)
    fg, dim = 0, 8
  end
  local now = util.time()
  local xs = { 1, 44, 87 }
  for n = 1, 3 do
    local x = xs[n]
    enc_icon(n, x, y + 2, fg)
    local v = values[n]
    if now - self.touched[n] < SHOW_VALUE or v.draw == nil then
      text(x + 7, y + 7, v.text, fg)
    else
      v.draw(x + 7, y, fg, dim)
    end
  end
end

-- values: { {text=, draw=fn(x, y, fg, dim) or nil}, x3 }
function ScreenUI:redraw(shift, values)
  screen.clear()
  screen.aa(0)
  screen.font_face(1)
  screen.font_size(8)
  screen.line_width(1)

  self:draw_header()
  self:draw_ribbon()
  self:draw_panel()
  self:draw_encoders(shift, values)

  if self.toast_text and util.time() < self.toast_until then
    local w = screen.text_extents(self.toast_text) + 10
    rect(64 - w // 2, 22, w, 15, 15)
    text(64 - (w - 10) // 2, 32, self.toast_text, 0)
  end
  screen.update()
end

ScreenUI.meter = meter
ScreenUI.rect = rect
ScreenUI.box = box

return ScreenUI
