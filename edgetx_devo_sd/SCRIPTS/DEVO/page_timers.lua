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
  ui,positions,row=shared,capture.positions(),1
  selectTimer(0)
end
local function clock(sec)
  local s=math.abs(sec or 0)
  return string.format("%s%02d:%02d",sec and sec<0 and "-" or "",math.floor(s/60),s%60)
end
local function name(id)
  if not id or id==0 then return "None" end
  return getSwitchName(id) or tostring(id)
end
local function switchRow() return row==4 or row==5 end
local function focus(i)
  row,watch,draft,notice,editing=i,nil,nil,nil,false
  if switchRow() then
    if row==5 and resetError then notice=resetError
    elseif row==4 and model.getTimer(index).switch==nil then notice="Timer switch unavailable"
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
  if not notice then draft,editing=nil,false end
end

local function adjust(d)
  local t=model.getTimer(index)
  if row==1 then selectTimer(index+d)
  elseif row==2 then model.setTimer(index,{mode=(t.mode+d)%6})
  elseif row==3 then
    local start=ui.clamp(t.start+15*d,0,35999)
    model.setTimer(index,{start=start,value=start})
  elseif switchRow() and (watch or draft or editing) then
    draft=capture.step(positions,draft or (row==4 and t.switch or resetId),d)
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
  ui.drawFooter(notice or (draft and "Confirm: Save     PAGE: Cancel" or
    watch and "Move switch or use wheel, then confirm" or "MDL/RTN: Move    Wheel: Change    PAGE: Back"))
end
function M.run(act,t)
  if act=="TAP" then
    local i,a=ui.rowTap(t,46,40,36,6)
    if i then
      if i~=row or (switchRow() and not draft and not watch) then focus(i) end
      act=a
    end
  end
  if act=="UP" or act=="DN" then focus((row-1+(act=="UP" and -1 or 1))%6+1)
  elseif act=="EXT" then
    if editing then focus(row) else return "home" end
  elseif act=="L" or act=="R" then
    if switchRow() and not draft and not watch then focus(row) end
    adjust(act=="L" and -1 or 1)
  elseif act=="ENT" then
    if row==1 then selectTimer(index+1)
    elseif row==6 then
      if model.resetTimer then model.resetTimer(index)
      else model.setTimer(index,{value=model.getTimer(index).start}) end
    elseif draft then save(draft)
    elseif switchRow() then focus(row)
    else editing=not editing end
  elseif watch then
    local id=watch()
    if id then draft,editing,notice=id,true,nil end
  end
  draw()
end
return M
