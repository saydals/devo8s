-- SCRIPTS/DEVO/page_monitor.lua
-- Channel Output Bargraph (Ch1-16) & CRSF / Rotorflight Telemetry Monitor
-- Accessible from Home Menu or instantly toggled from any page via the TELE button

local M = {}
local UI = nil

local bank = 0 -- 0 = CH1..CH8, 1 = CH9..CH16

local panel
function M.init(uiRef,id,data)
  UI,bank=uiRef,0
  panel=loadScript("/SCRIPTS/DEVO/sensors.lua")().new(UI,data,true)
end

local function drawChannelBar(x, y, w, h, ch)
  local val = getOutputValue and getOutputValue(ch - 1) or getValue("ch" .. ch)
  local pct = (type(val) == "number") and math.floor((val / 10.24) + 0.5) or 0
  local clamped = UI.clamp(pct, -100, 100)

  local out = model.getOutput(ch - 1)
  local lbl = (out and out.name and out.name ~= "") and ("C" .. ch .. " " .. out.name) or ("CH" .. ch)

  lcd.drawText(x, y + 3, string.sub(lbl,1,8), SMLSIZE + UI.C_TEXT)

  local bx, bw, bh = x + 70, w - 118, h - 6
  lcd.drawFilledRectangle(bx, y + 3, bw, bh, UI.C_PANEL)
  lcd.drawRectangle(bx, y + 3, bw, bh, UI.C_BORDER, 1)

  local mid = bx + math.floor(bw / 2)
  lcd.drawLine(mid, y + 4, mid, y + bh + 1, SOLID, UI.C_MUTED)

  local fw = math.floor((math.abs(clamped) / 100) * (bw / 2 - 2))
  if fw > 0 then
    local fx = (clamped >= 0) and mid or (mid - fw)
    local fc = (clamped >= 0) and UI.C_ACCENT or UI.C_YELLOW
    lcd.drawFilledRectangle(fx, y + 5, fw, bh - 4, fc)
  end

  lcd.drawText(x + w, y + 3, string.format("%+d%%", pct), RIGHT + SMLSIZE + WHITE)
end

function M.run(act,t)
  if act=="EXT" then return "home" end
  if act=="ENT" or (act=="TAP" and UI.hitTest(t,0,44,240,248)) then bank=1-bank end
  UI.clear()
  UI.drawHeader("Channel & Telemetry",bank==0 and "CH1 - CH8" or "CH9 - CH16")
  for i=0,7 do drawChannelBar(5,44+i*31,228,29,bank*8+i+1) end
  panel(act,t)
end
return M
