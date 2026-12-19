-- SCRIPTS/DEVO/page_timers.lua
-- Devo firmware timer page, adapted to the EdgeTX timer model.
-- Devo types map to EdgeTX (mode, start): start>0 counts down.
--   Stopwatch   ON + switch, start=0        Countdown   ON + switch, start=len
--   Stop-prop   THR% + switch, start=0      Cntdn-prop  THR% + switch, start=len
--   Permanent   ON, no switch, persistent
-- EdgeTX has no timer reset-switch field, so Reset sw uses the existing
-- custom-function slot mechanism (timer_reset.lua).
local M={}
local capture=loadScript("/SCRIPTS/DEVO/capture.lua")()
local reset=loadScript("/SCRIPTS/DEVO/timer_reset.lua")()

local ui,positions,watch,draft,notice,editing
local focusTimer,focusField=1,1
local scroll=0 -- vertical pixel offset, follows the focused field
local TYPES={"Stopwatch","Countdown","Stop-prop","Cntdn-prop","Permanent"}
local FIELDS={"Type","Switch","Reset sw","Start","Reset"}
local lens={}       -- remembered countdown length per timer (seconds)
local resetIds={}   -- reset switch id per timer (nil while checking)
local resetErrs={}
local hot={}        -- tap targets rebuilt on every draw

local function clock(sec)
  local s=math.abs(sec or 0)
  return string.format("%s%02d:%02d",sec and sec<0 and "-" or "",math.floor(s/60),s%60)
end

local function devoType(t)
  if t.mode==1 and (t.switch or 0)==0 and t.persistent and t.persistent~=0 then return 5 end
  if t.mode==4 then return (t.start or 0)>0 and 4 or 3 end
  return (t.start or 0)>0 and 2 or 1
end

local function refreshReset(idx) -- zero-based timer index
  local id,_,err=reset.find(idx)
  resetIds[idx+1]=id
  resetErrs[idx+1]=err
end

local function applyType(idx,typ) -- idx is zero-based
  local t=model.getTimer(idx)
  if not t then notice="Timer unavailable" return end
  local isCount=(typ==2 or typ==4)
  local start=isCount and math.max(15,lens[idx+1] or 600) or 0
  local mode=(typ==3 or typ==4) and 4 or 1
  local sw=typ==5 and 0 or (t.switch or 0)
  local persistent=typ==5 and 1 or 0
  model.setTimer(idx,{mode=mode,start=start,value=start,switch=sw,persistent=persistent})
  if model.resetTimer then model.resetTimer(idx) end
  local chk=model.getTimer(idx)
  if chk.mode~=mode or chk.start~=start or chk.switch~=sw then
    model.setTimer(idx,{mode=t.mode,start=t.start,switch=t.switch,persistent=t.persistent})
    if model.resetTimer then model.resetTimer(idx) end
    notice="Timer write failed"
    return
  end
  notice=nil
end

local function enabled(i,f) -- i is 1-based
  local typ=devoType(model.getTimer(i-1))
  if f==4 then return typ==2 or typ==4 end -- Start only for countdown types
  if f==2 then return typ~=5 end           -- Permanent has no switch
  return true
end

local function move(d)
  local i,f=focusTimer,focusField
  repeat
    f=f+d
    if f<1 then f=5 i=i-1 elseif f>5 then f=1 i=i+1 end
    if i<1 then i=3 elseif i>3 then i=1 end
  until enabled(i,f)
  focusTimer,focusField=i,f
end

local function cancelEdit()
  editing,watch,draft=false,nil,nil
end

local function saveSwitch(i,isReset,sw)
  if sw~=0 then
    if isReset and (model.getTimer(i).switch or 0)==sw then
      notice="Choose separate run and reset positions" return
    end
    if not isReset and resetIds[i+1]==sw then
      notice="Choose separate run and reset positions" return
    end
  end
  if isReset then
    notice=reset.write(i,sw)
    refreshReset(i)
  else
    local t=model.getTimer(i)
    model.setTimer(i,{switch=sw})
    local chk=model.getTimer(i)
    if chk.switch~=sw then
      model.setTimer(i,{switch=t.switch})
      notice="Run switch unavailable" return
    end
    notice=nil
  end
  if not notice then cancelEdit() end
end

local function adjust(d)
  local i,f=focusTimer,focusField
  local t=model.getTimer(i-1)
  if f==1 then
    local typ=devoType(t)
    applyType(i-1,(typ-1+d)%5+1)
  elseif f==4 then
    local start=ui.clamp((lens[i] or t.start or 600)+15*d,15,35999)
    lens[i]=start
    model.setTimer(i-1,{start=start,value=start})
    notice=nil
  elseif f==2 or f==3 then
    if f==2 and devoType(t)==5 then notice="Permanent timer has no switch" return end
    if f==3 and resetErrs[i] then notice=resetErrs[i] return end
    local base=draft or (f==2 and (t.switch or 0) or (resetIds[i] or 0))
    local preserved
    draft,preserved=capture.signedStep(positions,base,d)
    if preserved then draft,notice=nil,"Switch kept (not in list)" return end
    editing,watch,notice=true,capture.watch(positions),nil
  end
end

local function enterEdit()
  local i,f=focusTimer,focusField
  if f==2 then
    if devoType(model.getTimer(i-1))==5 then notice="Permanent timer has no switch" return end
    editing,watch,draft=true,capture.watch(positions),nil
  elseif f==3 then
    if resetErrs[i] then notice=resetErrs[i] return end
    editing,watch,draft=true,capture.watch(positions),nil
  elseif f==1 or f==4 then
    editing=true
  end
end

local function doReset(i)
  if model.resetTimer then model.resetTimer(i)
  else model.setTimer(i,{value=model.getTimer(i).start}) end
end

local function draw()
  ui.clear()
  ui.drawHeader("Timers")
  hot={}
  -- Timers stacked vertically (Timer 1, 2, 3); scroll follows focus.
  local fy0=46+(focusTimer-1)*216+40+(focusField-1)*34
  if fy0-scroll<48 then scroll=fy0-48 end
  if fy0-scroll+30>292 then scroll=fy0+30-292 end
  scroll=ui.clamp(scroll or 0,0,392)
  for i=1,3 do
    local idx=i-1
    local t=model.getTimer(idx)
    local typ=devoType(t)
    local by=46-scroll+idx*216
    local x,w=10,460
    lcd.drawText(x+8,by+18,"Timer "..i,VCENTER+BOLD+WHITE)
    local valColor=t.mode==0 and ui.C_MUTED or ((t.value or 0)<0 and ui.C_RED or WHITE)
    lcd.drawText(x+w-8,by+17,clock(t.value),RIGHT+VCENTER+DBLSIZE+valColor)
    lcd.drawLine(x,by+36,x+w,by+36,SOLID,ui.C_BORDER)
    for f=1,5 do
      local fy=by+40+(f-1)*34
      local on=(focusTimer==i and focusField==f)
      local can=enabled(i,f)
      local value
      if f==1 then value=TYPES[typ]
      elseif f==2 then value=typ==5 and "Always" or capture.switchName((on and draft) or t.switch or 0)
      elseif f==3 then value=resetErrs[i] and "Check" or capture.switchName((on and draft) or resetIds[i] or 0)
      elseif f==4 then value=can and clock(lens[i] or t.start) or "--"
      else value="Reset" end
      lcd.drawText(x+10,fy+15,FIELDS[f],VCENTER+BOLD+(can and WHITE or ui.C_MUTED))
      local bx,bw=x+w-190,180
      ui.drawButton(bx,fy,bw,30,value,on and can,on and editing and can)
      if can and fy>=44 and fy<296 then hot[#hot+1]={x=bx,y=fy,w=bw,h=30,timer=i,field=f} end
    end
  end
  local hint
  if draft then hint="ENT: Save    PAGE: Cancel"
  elseif editing and watch then hint="Move switch / wheel / UPDN    ENT: Save"
  elseif editing then hint="Wheel/UPDN: Change    ENT: Done"
  elseif focusField==5 then hint="ENT: Reset timer    PAGE: Back"
  else hint="Move    ENT: Edit    PAGE: Back" end
  ui.drawFooter(notice or hint)
end

function M.init(shared)
  ui,positions=shared,capture.positions()
  focusTimer,focusField=1,1
  scroll=0
  cancelEdit()
  notice=nil
  lens,resetIds,resetErrs={},{},{}
  for i=0,2 do
    local t=model.getTimer(i)
    lens[i+1]=(t and t.start and t.start>0) and t.start or 600
    refreshReset(i)
  end
end

function M.run(act,t)
  if act=="TAP" and t then
    for _,h in ipairs(hot) do
      if ui.hitTest(t,h.x,h.y,h.w,h.h) then
        if h.timer~=focusTimer or h.field~=focusField then cancelEdit() end
        focusTimer,focusField=h.timer,h.field
        act="ENT"
        break
      end
    end
  end
  if act=="EXT" then
    if editing or draft then cancelEdit() else return "home" end
  elseif act=="ENT" then
    if focusField==5 then doReset(focusTimer-1)
    elseif draft then saveSwitch(focusTimer-1,focusField==3,draft)
    elseif editing then cancelEdit()
    else enterEdit() end
  elseif editing and (act=="L" or act=="R" or act=="UP" or act=="DN") then
    adjust((act=="L" or act=="UP") and -1 or 1)
  elseif act=="UP" or act=="L" then
    cancelEdit()
    move(-1)
  elseif act=="DN" or act=="R" then
    cancelEdit()
    move(1)
  elseif watch then
    local id=watch()
    if id then draft,notice=id,nil end
  end
  draw()
end
return M
