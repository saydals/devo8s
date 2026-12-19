local M={}
local capture=loadScript("/SCRIPTS/DEVO/capture.lua")()
local reset=loadScript("/SCRIPTS/DEVO/timer_reset.lua")()
local ui,positions,index,row,watch,draft,notice,resetId,resetError,editing
local labels={"Timer","Mode","Start Time","Run Switch","Reset Switch","Reset Timer Now"}
local modes={[0]="OFF","Always","Start","Throttle","Throttle %","Throttle start"}

local function selectTimer(i)
  index=i%3
  local slot
  resetId,slot,resetError=reset.find(index)
end
function M.init(shared)
  ui,positions,row,editing,watch,draft,notice=shared,capture.positions(),1,false,nil,nil,nil
  selectTimer(0)
end
local function clock(sec)
  local s=math.abs(sec or 0)
  return string.format("%s%02d:%02d",sec and sec<0 and "-" or "",math.floor(s/60),s%60)
end
local function name(id)
  return capture.switchName(id)
end
local function switchRow() return row==4 or row==5 end
local function edit(on)
  editing,watch,draft,notice=on,nil,nil,nil
  if not on then return end
  if switchRow() then
    if row==5 and resetError then notice,editing=resetError,false
    elseif row==4 and model.getTimer(index).switch==nil then notice,editing="Timer switch unavailable",false
    else watch=capture.watch(positions) end
  end
end

local function save(sw)
  local t=model.getTimer(index)
  if sw~=0 and ((row==4 and sw==resetId) or (row==5 and sw==t.switch)) then
    notice="Choose separate run and reset positions"
    return
  end
  if row==5 then
    notice=reset.write(index,sw)
    selectTimer(index)
  else
    -- ON + switch pauses when the switch leaves the selected position.
    local mode=sw~=0 and 1 or 0
    model.setTimer(index,{switch=sw,mode=mode})
    local check=model.getTimer(index)
    if check.switch~=sw or check.mode~=mode then
      model.setTimer(index,{switch=t.switch,mode=t.mode})
      notice="Run switch unavailable"
    else notice=nil end
  end
  if not notice then draft,editing,watch=nil,false,nil end
end

local function adjust(d)
  local t=model.getTimer(index)
  if row==1 then selectTimer(index+d)
  elseif row==2 then model.setTimer(index,{mode=(t.mode+d)%6})
  elseif row==3 then
    local start=ui.clamp(t.start+15*d,0,35999)
    model.setTimer(index,{start=start,value=start})
  elseif switchRow() then
    if row==5 and resetError then notice=resetError return end
    if row==4 and t.switch==nil then notice="Timer switch unavailable" return end
    local base=draft or (row==4 and t.switch or resetId)
    local preserved
    draft,preserved=capture.signedStep(positions,base,d)
    if preserved then draft,notice=nil,"Switch kept (not in list)" return end
    editing,watch,notice=true,capture.watch(positions),nil
  end
end
local function draw()
  local t=model.getTimer(index)
  ui.clear()
  ui.drawHeader("Timers","Timer "..(index+1).." ("..clock(t.value)..")")
  local vals={"Timer "..(index+1),t.mode==1 and (t.switch or 0)~=0 and "Switch" or modes[t.mode],
    clock(t.start),name(t.switch),resetId and name(resetId) or "Check","Reset"}
  if draft then vals[row]=name(draft) end
  for i,label in ipairs(labels) do
    ui.drawRow(46+(i-1)*40,36,label,vals[i],row==i,row==i and editing,i~=6)
  end
  local hint=editing and "Wheel: Change    ENT: Done" or "Wheel: Move    ENT: Edit    PAGE: Back"
  if watch then hint="Move switch or turn wheel    ENT: Done" end
  if draft then hint="ENT: Save    PAGE: Cancel" end
  ui.drawFooter(notice or hint)
end
function M.run(act,t)
  local arrow=false
  if act=="TAP" then
    local i,a=ui.rowTap(t,46,40,36,6)
    if not i then return draw() end
    if i~=row then edit(false) end
    row,act=i,a
    arrow=act=="L" or act=="R"
  end
  if act=="EXT" then
    if editing then edit(false) else return "home" end
  elseif act=="ENT" then
    if row==6 then
      if model.resetTimer then model.resetTimer(index)
      else model.setTimer(index,{value=model.getTimer(index).start}) end
    elseif draft then save(draft)
    else edit(not editing) end
  elseif (act=="L" or act=="R") and (editing or arrow) then
    adjust(act=="L" and -1 or 1)
  elseif act=="UP" or act=="DN" or act=="L" or act=="R" then
    edit(false)
    row=(row-1+((act=="UP" or act=="L") and -1 or 1))%6+1
  elseif watch then
    local id=watch()
    if id then draft,notice=(draft and math.abs(draft)==id) and -draft or id,nil end
  end
  draw()
end
return M
