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
      else
        return box.label or sensor, string.format("%d", math.floor(val + 0.5))..((sensor == "RQly" or sensor == "TRly") and "%" or ""), false
      end
    end
    return box.label or sensor, "--", false
  end
  return box.label or "---", "---", false
end

function M.getFlightModeLabel(switchName)
  local v = getValue(switchName or "sa")
  if type(v) ~= "number" then return "F0" end
  if v < -300 then
    return "F0"
  elseif v > 300 then
    return "F2"
  else
    return "F1"
  end
end

-- getTimer exposes values and conditions, but not the native running flag.
-- Cache reset assignments only while the flight screen is open.
local resetSwitches,history
function M.leaveFlight()
  resetSwitches,history=nil,nil
end

local function switched(id)
  if not id or id==0 then return true end
  if not getSwitchValue then return nil end
  local on=getSwitchValue(id)
  if on~=nil then return on==true or on==1 end
end

local function readResets()
  resetSwitches,history={},{}
  if not (model.getCustomFunction and FUNC_RESET) then return end
  for i=0,63 do
    local f=model.getCustomFunction(i)
    if not f then break end
    if f.func==FUNC_RESET and f.active==1 and f.switch and f.switch~=0 and
        f.value and f.value>=0 and f.value<3 then
      local list=resetSwitches[f.value] or {}
      list[#list+1]=f.switch
      resetSwitches[f.value]=list
    end
  end
end

function M.timerRunning(i,timer)
  if not resetSwitches then readResets() end
  if not timer or not timer.mode or timer.mode==0 then history[i]=nil return false end
  local mode,value,start=timer.mode,timer.value,timer.start or 0
  if resetSwitches[i] then
    for _,sw in ipairs(resetSwitches[i]) do
      if switched(sw) then history[i]=nil return false end
    end
  end
  local enabled=switched(timer.switch)
  -- Start latches after the first native tick, even after switch release.
  if mode==2 then return value~=start end
  if enabled==false then history[i]=nil return false end
  if mode==1 and enabled then return true end
  if mode==5 and enabled then return value~=start end

  -- Throttle timers can use a model-specific throttle source. Observe
  -- actual ticks instead of assuming a particular stick or trim direction.
  local now=getTime()
  local h=history[i]
  if not h or h.mode~=mode or h.start~=start then
    history[i]={mode=mode,start=start,value=value}
    return false
  end
  if value==start then
    h.value,h.tick=value,nil
    return false
  end
  if value~=h.value then
    h.value,h.tick=value,now
  end
  if not h.tick then return false end
  -- Proportional throttle can take several seconds per displayed second.
  local window=130
  if mode==4 then
    local thr=getValue("thr")
    if type(thr)=="number" and thr> -1024 then
      window=math.min(12830,30+204800/(thr+1024))
    end
  end
  return now-h.tick<window
end

-- Only label a Hold when a native override line is actually switched on.
function M.isHoldActive()
  if not getSwitchValue then return false end
  local max=getFieldInfo("max")
  if not max then return false end
  for ch=0,15 do
    local n=model.getMixesCount(ch)
    local m=n>0 and model.getMix(ch,n-1)
    if m and m.name=="Hold" and m.source==max.id and m.multiplex==2 and
        (m.switch or 0)~=0 and getSwitchValue(m.switch) then return true end
  end
  return false
end

return M
