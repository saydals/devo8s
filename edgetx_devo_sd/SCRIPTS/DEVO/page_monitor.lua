-- SCRIPTS/DEVO/page_monitor.lua
-- Channel Output Bargraph (Ch1-16) only, 4 x 4 on one page.

local M = {}
local UI = nil

local function drawChannelBar(x, y, w, h, ch)
  local val = getOutputValue and getOutputValue(ch - 1) or getValue("ch" .. ch)
  local pct = (type(val) == "number") and math.floor((val / 10.24) + 0.5) or 0
  local clamped = UI.clamp(pct, -100, 100)

  local out = model.getOutput(ch - 1)
  local lbl = (out and out.name and out.name ~= "") and ("C" .. ch .. " " .. out.name) or ("CH" .. ch)
  if out and out.revert == 1 then lbl = lbl .. " REV" end

  lcd.drawText(x + 2, y + 2, string.sub(lbl, 1, 12), SMLSIZE + UI.C_TEXT)

  local bx, bw, bh = x + 6, w - 12, h - 26
  lcd.drawFilledRectangle(bx, y + 18, bw, bh, UI.C_PANEL)
  lcd.drawRectangle(bx, y + 18, bw, bh, UI.C_BORDER, 1)

  local mid = bx + math.floor(bw / 2)
  lcd.drawLine(mid, y + 19, mid, y + bh + 17, SOLID, UI.C_MUTED)

  local fw = math.floor((math.abs(clamped) / 100) * (bw / 2 - 2))
  if fw > 0 then
    local fx = (clamped >= 0) and mid or (mid - fw)
    local fc = (clamped >= 0) and UI.C_ACCENT or UI.C_YELLOW
    lcd.drawFilledRectangle(fx, y + 19, fw, bh - 2, fc)
  end

  lcd.drawText(x + w - 2, y + 2, string.format("%+d%%", pct), RIGHT + SMLSIZE + WHITE)
end

function M.init(uiRef, id, data)
  UI = uiRef
end

function M.run(act, t)
  if act == "EXT" then return "home" end
  UI.clear()
  UI.drawHeader("Channel Monitor")
  local cols, rows = 4, 4
  local cw = math.floor((480 - 10) / cols)
  local chh = math.floor((292 - 46) / rows)
  for i = 0, 15 do
    local col = i % cols
    local row = math.floor(i / cols)
    local x = 5 + col * cw
    local y = 46 + row * chh
    drawChannelBar(x, y, cw - 5, chh - 4, i + 1)
  end
end
return M
