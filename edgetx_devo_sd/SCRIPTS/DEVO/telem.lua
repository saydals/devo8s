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

-- EdgeTX names both CRSF RPM sensors "RPM" (legacy rpm1/rpm2, instances
-- 0 and 1), so name lookup cannot tell Main RPM from Tail RPM. Resolve
-- them through the model sensor slots instead.
function M.rpmValue(which)
  if model.getSensor then
    local slots={}
    for i=0,98 do
      local s=model.getSensor(i)
      if not s then break end
      if s.id and s.id%256==12 then
        slots[#slots+1]={slot=i,inst=s.instance or 0,name=s.name}
      end
    end
    local pick
    for _,r in ipairs(slots) do
      if r.inst==which then pick=r break end
    end
    if not pick then pick=slots[which+1] end
    if pick then
      local f=getFieldInfo("telem"..(pick.slot+1))
      return getValue(f and f.id or pick.name)
    end
  end
  return getValue(which==0 and "Hspd" or "TSpd")
end

function M.satsValue()
  local v=getValue("Sats")
  if v~=nil then return v end
  v=getValue("GSta")
  if v~=nil then return v end
  if model.getSensor then
    for i=0,98 do
      local s=model.getSensor(i)
      if not s then break end
      if s.name=="Sats" or s.name=="GSta" then
        local f=getFieldInfo("telem"..(i+1))
        return getValue(f and f.id or s.name)
      end
    end
  end
end

-- Text colors available for main page boxes (index 1 is the default).
M.colors={
  {name="Black",   rgb=lcd.RGB(0,0,0)},
  {name="Red",     rgb=lcd.RGB(240,0,0)},
  {name="Blue",    rgb=lcd.RGB(0,64,255)},
  {name="Green",   rgb=lcd.RGB(0,160,0)},
  {name="Cyan",    rgb=lcd.RGB(0,180,180)},
  {name="Magenta", rgb=lcd.RGB(200,0,160)},
  {name="Orange",  rgb=lcd.RGB(255,128,0)},
  {name="Yellow",  rgb=lcd.RGB(220,180,0)},
  {name="White",   rgb=lcd.RGB(255,255,255)},
}
function M.colorOf(idx)
  local c=M.colors[idx]
  return c and c.rgb or M.colors[1].rgb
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
    local val
    if sensor == "Hspd" then val = M.rpmValue(0)
    elseif sensor == "TSpd" then val = M.rpmValue(1)
    elseif sensor == "Sats" then val = M.satsValue()
    else val = getValue(sensor) end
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
