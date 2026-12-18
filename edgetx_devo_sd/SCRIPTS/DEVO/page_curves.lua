-- SCRIPTS/DEVO/page_curves.lua
-- Shared point curve editor. Edits are staged until mixer OK.

local M = {}
local UI = nil

local curveIdx = 0    -- zero-based EdgeTX curve index
local ptSel = 1       -- 1..numPoints
-- Count, smooth, one stop per point, reset, cancel, OK.
local draft,curveMath,baseline,param
local focus,editing=1,false
local origin,dragged
local function onPoint() return not param and focus>=3 and focus<=#draft.y+2 end

local function resizeCurvePoints(c,n)
  baseline=baseline or c
  draft=curveMath.resize(baseline,n)
end

function M.init(uiRef,idx,curve,mathRef)
  curveMath=mathRef or loadScript("/SCRIPTS/DEVO/curve_math.lua")()
  baseline,origin,dragged=nil,nil,false
  UI = uiRef
  if type(idx)=="table" then
    param,draft,curveIdx = idx,nil,0
  else
    param,draft,curveIdx = nil,curve,idx
  end
  ptSel = 1
  focus,editing=1,false
end

local function pointX(c,i)
  if c.x then return (c.x[i]+100)/200 end
  return (i-1)/(#c.y-1)
end

local function drawGraph(gx, gy, gw, gh, c)
  lcd.drawFilledRectangle(gx, gy, gw, gh, BLACK)
  lcd.drawRectangle(gx, gy, gw, gh, UI.C_BORDER, 1)

  -- Grid center lines
  local midX = gx + math.floor(gw / 2)
  local midY = gy + math.floor(gh / 2)
  lcd.drawLine(gx, midY, gx + gw, midY, DOTTED, WHITE)
  lcd.drawLine(midX, gy, midX, gy + gh, DOTTED, WHITE)

  local n = #c.y
  local prepared=curveMath.prepare(c)
  local function pixel(x,y)
    return gx+10+math.floor((x+100)*(gw-20)/200),
           gy+10+math.floor((100-y)*(gh-20)/200)
  end
  local prevX,prevY
  curveMath.trace(prepared,gw-20,function(x,y)
    local px,py=pixel(x,y)
    if prevX then lcd.drawLine(prevX,prevY,px,py,SOLID,WHITE) end
    prevX,prevY=px,py
  end)

  for i = 1, n do
    local px,py=pixel(prepared.x[i],prepared.y[i])
    local isSel = (onPoint() and i==ptSel)
    if isSel then
      lcd.drawFilledCircle(px, py, 6, UI.C_YELLOW)
      lcd.drawCircle(px, py, 7, WHITE)
    else
      lcd.drawFilledCircle(px, py, 4, UI.C_ACCENT)
    end
  end
end

local function drawPage()
  UI.clear()
  local c = draft
  if ptSel > #c.y then ptSel = #c.y end

  lcd.drawFilledRectangle(0,0,480,40,UI.C_HEADER)
  lcd.drawText(12,20,"Curve "..(curveIdx+1),VCENTER+WHITE)
  local n=#c.y
  UI.drawButton(244,4,132,31,"Cancel",focus==n+4)
  UI.drawButton(388,4,84,31,"OK",focus==n+5)

  -- Left controls (x=10..186)
  local lx, lw = 10, 176
  lcd.drawText(12,54,"Shared curve",WHITE)
  local pointLabel="<  "..UI.pointCount(c).."  >"
  UI.drawButton(lx,86,lw,34,pointLabel,focus==1,focus==1 and editing)
  UI.drawButton(lx, 126, lw, 34, "Smooth: " .. (c.smooth and "ON" or "OFF"), focus==2,focus==2 and editing)

  local selected=onPoint()
  local active=selected and editing
  local color=active and BLACK or WHITE
  lcd.drawFilledRectangle(lx,170,lw,76,active and UI.C_EDIT or UI.C_PANEL)
  lcd.drawRectangle(lx,170,lw,76,selected and UI.C_RED or UI.C_BORDER,selected and 2 or 1)
  lcd.drawText(lx+10,176,"Selected Point",SMLSIZE+color)
  lcd.drawText(lx+10,196,"P"..ptSel.." / "..n,BOLD+color)
  lcd.drawText(lx+lw-10,196,string.format("%+d%%",c.y[ptSel]),RIGHT+BOLD+color)
  lcd.drawText(lx+10,224,active and "Wheel: Set Y" or "ENT: Edit Y",SMLSIZE+color)
  UI.drawButton(lx,252,lw,32,"Reset Linear",focus==n+3)

  -- Right visual curve graph (x=196..470, y=46..284)
  drawGraph(196, 46, UI.W - 206, 238, c)

  UI.drawFooter(editing and "Wheel: Change    ENT: Done" or "Wheel: Move    ENT: Edit / Select    PAGE: Back")
end

local function inGraph(t)
  return UI.hitTest(t,196,46,UI.W-206,238)
end

-- Snap each sample to a control point. EdgeTX can coalesce slide events,
-- so fill skipped points by their actual X positions, including custom curves.
local function setPoint(c,x,y,previous)
  local rx=UI.clamp((x-206)/(UI.W-226),0,1)
  local ry=UI.clamp((y-56)/218,0,1)
  local index=1
  for i=2,#c.y do
    if math.abs(rx-pointX(c,i))<math.abs(rx-pointX(c,index)) then index=i end
  end
  local value=math.floor(100-ry*200+0.5)
  if previous and math.abs(index-previous)>1 then
    local x0,y0=pointX(c,previous),c.y[previous]
    local dx=pointX(c,index)-x0
    if dx~=0 then
      for i=math.min(index,previous)+1,math.max(index,previous)-1 do
        c.y[i]=math.floor(y0+(value-y0)*(pointX(c,i)-x0)/dx+0.5)
      end
    end
  end
  c.y[index]=value
  ptSel,focus,editing=index,index+2,true
  baseline=nil
end

local function paramEval(u)
  local v=u
  if param.kind=="fixed" then
    return UI.clamp(param.value/100,-1,1)
  elseif param.kind=="linear" then
    return UI.clamp((u*param.value+(param.offset or 0))/100,-1,1)
  elseif param.kind=="expo" then
    local cv=param.value
    local a=math.abs(cv)/100
    local t=cv<0 and 1-math.abs(u) or math.abs(u)
    v=t*(1-a)+t*t*t*a
    if cv<0 then v=1-v end
    if u<0 then v=-v end
    return UI.clamp((v*(param.weight or 100)+(param.offset or 0))/100,-1,1)
  end
  return UI.clamp(v,-1,1)
end

local function drawParamGraph(gx, gy, gw, gh)
  lcd.drawFilledRectangle(gx, gy, gw, gh, BLACK)
  lcd.drawRectangle(gx, gy, gw, gh, UI.C_BORDER, 1)
  local midX = gx + math.floor(gw / 2)
  local midY = gy + math.floor(gh / 2)
  lcd.drawLine(gx, midY, gx + gw, midY, DOTTED, WHITE)
  lcd.drawLine(midX, gy, midX, gy + gh, DOTTED, WHITE)
  local function pixel(u,v)
    return gx+10+math.floor((u+1)*(gw-20)/2),
           gy+10+math.floor((1-v)*(gh-20)/2)
  end
  local prevX,prevY
  for i=0,40 do
    local u=i/20-1
    local px,py=pixel(u,paramEval(u))
    if prevX then lcd.drawLine(prevX,prevY,px,py,SOLID,WHITE) end
    prevX,prevY=px,py
  end
  local hu = param.kind=="fixed" and 0 or (param.kind=="expo" and 0.5 or 1)
  local hx,hy = pixel(hu,paramEval(hu))
  lcd.drawFilledCircle(hx, hy, 6, UI.C_YELLOW)
  lcd.drawCircle(hx, hy, 7, WHITE)
end

local function drawParamPage()
  UI.clear()
  lcd.drawFilledRectangle(0,0,480,40,UI.C_HEADER)
  lcd.drawText(12,20,param.title,VCENTER+WHITE)
  UI.drawButton(244,4,132,31,"Cancel",focus==5)
  UI.drawButton(388,4,84,31,"OK",focus==6)

  local lx, lw = 10, 176
  lcd.drawText(12,54,param.title.." curve",WHITE)

  local selected = (focus == 1)
  local active = selected and editing
  local color = active and BLACK or WHITE
  lcd.drawFilledRectangle(lx,86,lw,76,active and UI.C_EDIT or UI.C_PANEL)
  lcd.drawRectangle(lx,86,lw,76,selected and UI.C_RED or UI.C_BORDER,selected and 2 or 1)
  lcd.drawText(lx+10,92,param.label,SMLSIZE+color)
  lcd.drawText(lx+10,112,string.format("%+d%%",param.value),BOLD+color)
  lcd.drawText(lx+lw-10,112,param.min..".."..param.max,RIGHT+SMLSIZE+color)
  lcd.drawText(lx+10,140,active and "Wheel: Set %" or "ENT: Edit %",SMLSIZE+color)

  UI.drawButton(lx,170,84,34,"-5%",focus==2)
  UI.drawButton(lx+92,170,84,34,"+5%",focus==3)
  UI.drawButton(lx,252,lw,32,"Reset",focus==4)

  drawParamGraph(196, 46, UI.W - 206, 238)
  UI.drawFooter(editing and "Wheel: Change    ENT: Done" or "Wheel: Move    ENT: Edit / Select    PAGE: Back")
end

local function setParamFromTouch(y)
  local ry=UI.clamp((y-56)/218,0,1)
  param.value=UI.clamp(math.floor(param.max-ry*(param.max-param.min)+0.5),param.min,param.max)
  focus,editing=1,true
end

local function runParam(act,t,event)
  if event and event==EVT_TOUCH_FIRST then
    origin,dragged=t,false
  elseif event and event==EVT_TOUCH_SLIDE and t then
    if not origin and t.startX and t.startY then origin={x=t.startX,y=t.startY} end
    if inGraph(origin) then setParamFromTouch(t.y) end
    dragged=true
  elseif event and event==EVT_TOUCH_BREAK then
    origin=nil
  elseif act=="TAP" and dragged then
    act,dragged=nil,false
  end
  if act=="TAP" and t then
    if UI.hitTest(t,388,4,84,31) then return "save",param.value
    elseif UI.hitTest(t,244,4,132,31) then return "cancel"
    elseif UI.hitTest(t,10,86,176,76) then
      focus,editing=1,not (focus==1 and editing)
    elseif UI.hitTest(t,10,170,84,34) then
      focus,editing=2,false
      param.value=UI.clamp(param.value-5,param.min,param.max)
    elseif UI.hitTest(t,102,170,84,34) then
      focus,editing=3,false
      param.value=UI.clamp(param.value+5,param.min,param.max)
    elseif UI.hitTest(t,10,252,176,32) then
      focus,editing,act=4,false,"ENT"
    elseif inGraph(t) then
      setParamFromTouch(t.y)
    end
  end
  if act=="ENT_LONG" then return "save",param.value
  elseif act=="EXT" then
    if editing then editing=false else return "cancel" end
  elseif act=="ENT" then
    if focus==6 then return "save",param.value
    elseif focus==5 then return "cancel"
    elseif focus==4 then param.value=param.default
    elseif focus==3 then param.value=UI.clamp(param.value+5,param.min,param.max)
    elseif focus==2 then param.value=UI.clamp(param.value-5,param.min,param.max)
    else editing=not editing end
  elseif editing and (act=="R" or act=="L") then
    param.value=UI.clamp(param.value+(act=="R" and 1 or -1),param.min,param.max)
  elseif act=="UP" or act=="DN" or act=="L" or act=="R" then
    editing=false
    focus=(focus-1+((act=="UP" or act=="L") and -1 or 1))%6+1
  end
  drawParamPage()
end

function M.run(act,t,event)
  if param then return runParam(act,t,event) end
  local c=draft
  local n=#c.y
  if event and event==EVT_TOUCH_FIRST then
    origin,dragged=t,false
  elseif event and event==EVT_TOUCH_SLIDE and t then
    if not origin and t.startX and t.startY then
      origin={x=t.startX,y=t.startY}
    end
    if inGraph(origin) then
      if not dragged then setPoint(c,origin.x,origin.y) end
      setPoint(c,t.x,t.y,ptSel)
    end
    dragged=true
  elseif event and event==EVT_TOUCH_BREAK then
    origin=nil
  elseif act=="TAP" and dragged then
    -- A short swipe can also generate a tap over a button on release.
    act,dragged=nil,false
  end
  if act=="TAP" and t then
    if UI.hitTest(t,388,4,84,31) then return "save",draft
    elseif UI.hitTest(t,244,4,132,31) then return "cancel"
    elseif UI.hitTest(t,10,86,176,34) then
      if t.x<50 or t.x>=146 then
        focus,editing=1,true
        act=t.x<98 and "L" or "R"
      else
        editing,focus=focus~=1 or not editing,1
      end
    elseif UI.hitTest(t,10,126,176,34) then
      focus,editing=2,false
      c.smooth=not c.smooth
    elseif UI.hitTest(t,10,170,176,76) then
      focus,editing=ptSel+2,not (onPoint() and editing)
    elseif UI.hitTest(t,10,252,176,32) then
      focus,editing,act=n+3,false,"ENT"
    elseif inGraph(t) then
      setPoint(c,t.x,t.y)
    end
  end
  if act and not (focus==1 and editing and (act=="L" or act=="R")) then baseline=nil end
  if act=="ENT_LONG" then return "save",draft
  elseif act=="EXT" then
    if editing then editing=false else return "cancel" end
  elseif act=="ENT" then
    if focus==n+5 then return "save",draft
    elseif focus==n+4 then return "cancel"
    elseif focus==n+3 then
      for i=1,n do c.y[i]=math.floor(-100+pointX(c,i)*200+0.5) end
    else editing=not editing end
  elseif editing and (act=="R" or act=="L") then
    local d=act=="R" and 1 or -1
    if focus==1 then resizeCurvePoints(c,n+d)
    elseif focus==2 then c.smooth=not c.smooth
    elseif onPoint() then c.y[ptSel]=UI.clamp(c.y[ptSel]+5*d,-100,100) end
  elseif act=="UP" or act=="DN" or act=="L" or act=="R" then
    editing=false
    focus=(focus-1+((act=="UP" or act=="L") and -1 or 1))%(n+5)+1
    if onPoint() then ptSel=focus-2 end
  end
  drawPage()
end
return M
