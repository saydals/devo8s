-- SCRIPTS/DEVO/telem.lua
-- Telemetry, channel reading, link-loss detection, and model config loader for Devo

local M = {}

-- Model filename stays stable when the display name changes. Only the screen
-- layout (preset indices) lives here. Never execute files from DEVO_CFG.
function M.getModelCfgPath()
  local info=model.getInfo()
  local key=info.filename
  if not key or key=="" then key=info.name end
  if not key or key=="" then return end
  return "/DEVO_CFG/"..string.gsub(key,"[^%w_%-]","_")..".txt"
end

function M.readChannelPct(chIndex)
  local val = getOutputValue and getOutputValue(chIndex - 1) or getValue("ch" .. tostring(chIndex))
  if type(val) ~= "number" then return 0 end
  return math.floor((val / 10.24) + 0.5)
end

-- Returns (isLinked, lq, rssi)
function M.getLinkStatus()
  local source = getFieldInfo("RQly")
  local lq = getValue(source and source.id or "RQly")
  -- A lost sensor can retain its last reading while other telemetry is live.
  if source and getSourceValue then
    local _,current = getSourceValue(source.id)
    if current==false then lq=0 end
  end
  local rssi = getValue("1RSS")
  if type(rssi) ~= "number" or rssi == 0 then
    rssi = getValue("RSSI")
  end
  local linked = getRSSI and getRSSI() > 0 or false
  if type(lq) == "number" and lq > 0 then
    linked = true
  elseif type(rssi) == "number" and rssi ~= 0 then
    linked = true
  end
  return linked, (type(lq) == "number" and lq or 0), (type(rssi) == "number" and rssi or 0)
end

function M.formatTimer(sec)
  if type(sec) ~= "number" then return "00:00" end
  local neg = sec < 0
  if neg then sec = -sec end
  local m = math.floor(sec / 60)
  local s = math.floor(sec % 60)
  return string.format("%s%02d:%02d", neg and "-" or "", m, s)
end

-- Returns (label, valueText, isAlert)
function M.readBox(box, linked)
  if not box then return "---", "---", false end
  if box.kind == "none" then return box.label or "None", "", false end
  if box.kind == "ch" then
    local pct = M.readChannelPct(box.id or 1)
    local out=model.getOutput(box.id-1)
    local name=out and out.name or ""
    return "CH"..box.id.." "..name, string.format("%+d%%", pct), false
  elseif box.kind == "timer" then
    local tIdx = (box.id or 1) - 1
    local t = model.getTimer(tIdx)
    local val = t and t.value or 0
    return box.label or ("TMR" .. tostring(box.id)), M.formatTimer(val), (val < 0)
  elseif box.kind == "telem" then
    local sensor = box.id or "RQly"
    local val = getValue(sensor)
    if not linked then
      return box.label or sensor, "NO LINK", true
    end
    if type(val) == "string" then return box.label or sensor,val,false end
    if type(val) == "number" then
      if sensor == "RxBt" or sensor == "VBat" or sensor == "Curr" then
        return box.label or sensor, string.format("%.1f", val)..(sensor == "Curr" and "A" or "V"), false
      elseif sensor == "Temp" or string.match(sensor, "^Tmp%d*$") then
        return box.label or sensor, string.format("%dC", math.floor(val + 0.5)), false
      else
        return box.label or sensor, string.format("%d", math.floor(val + 0.5))..((sensor == "RQly" or sensor == "TRly") and "%" or ""), false
      end
    end
    return box.label or sensor, "--", false
  end
  return box.label or "---", "---", false
end

return M
