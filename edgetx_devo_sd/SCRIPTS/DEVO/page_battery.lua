local M={}
local ui,battery,limit,offset,focus,editing,status
function M.init(shared,id,data)
  ui,battery=shared,data.battery
  limit,offset=battery.limit,battery.offset
  focus,editing=1,false
end

local function draw()
  ui.clear()
  ui.drawHeader("Battery","Devo only")
  local raw=battery.raw
  local value=raw and raw+offset
  for i=1,2 do
    local x=10+(i-1)*235
    local v=i==1 and raw or value
    lcd.drawFilledRectangle(x,50,225,76,ui.C_FOOTER)
    lcd.drawText(x+112,67,i==1 and "EdgeTX" or "Devo preview",CENTER+VCENTER+SMLSIZE+WHITE)
    local color=i==2 and v and v<=limit and ui.C_YELLOW or WHITE
    lcd.drawText(x+112,101,v and string.format("%.2fV",v/100) or "--",
                 CENTER+VCENTER+DBLSIZE+color)
  end
  ui.drawRow(137,40,"Battery alarm",string.format("%.1fV",limit/100),focus==1,focus==1 and editing,true)
  ui.drawRow(186,40,"Calibration",string.format("%+.2fV",offset/100),focus==2,focus==2 and editing,true)
  ui.drawButton(10,242,225,42,"Cancel",focus==3)
  ui.drawButton(245,242,225,42,"Save",focus==4)
  ui.drawFooter(status or (battery.native and string.format("EdgeTX alarm: %.1fV (unchanged)",battery.native)
                or "EdgeTX settings unchanged"))
end

function M.run(act,t)
  if act=="TAP" then
    local i,key=ui.rowTap(t,137,49,40,2)
    if i then
      if focus~=i then editing=false end
      focus,act=i,key
      if key~="ENT" then editing=true end
    elseif ui.hitTest(t,10,242,225,42) then return "home"
    elseif ui.hitTest(t,245,242,225,42) then focus,act=4,"ENT" end
  end
  if act=="EXT" then
    if not editing then return "home" end
    editing=false
  elseif act=="ENT" then
    if focus==4 then
      editing=false
      if battery.save(limit,offset) then return "home" end
      status="Save failed - check DEVO_CFG"
    elseif focus==3 then return "home"
    else editing=not editing end
  elseif act=="L" or act=="R" or act=="UP" or act=="DN" then
    local d=(act=="L" or act=="UP") and -1 or 1
    if editing and (act=="L" or act=="R") then
      if focus==1 then limit=ui.clamp(limit+10*d,600,760)
      else offset=ui.clamp(offset+d,-100,100) end
    else
      editing=false
      focus=(focus-1+d)%4+1
    end
  end
  draw()
end
return M
