local M={}
local ui,id,data,sel,panel,editing
local names={telemetry="Telemetry monitor",inputs="Input monitor",trims="Trims"}
local inputs={"ail","ele","thr","rud","sa","sb","sc","sd","se","sf","s1","s2"}
local trims={"RUD","ELE","THR","AIL"}
function M.init(shared,page,telemetry)
  ui,id,data,sel,editing=shared,page,telemetry,1,false
  if id=="telemetry" then panel=loadScript("/SCRIPTS/DEVO/sensors.lua")().new(ui,data,false) end
end

local function trimPage(act,t)
  local fm=getFlightMode()
  local mode=model.getFlightMode(fm)
  local values=mode and mode.trimsValues
  if not values then
    if act=="EXT" then return "home" end
    return
  end
  local base=values[0]~=nil and 0 or 1
  local function isLocal(i)
    return mode.trimsModes and mode.trimsModes[i-1+base]==fm*2
  end
  local arrow=false
  if act=="TAP" then
    local i,a=ui.rowTap(t,58,55,42,4)
    if i then
      if i~=sel then editing=false end
      sel,act=i,a
      arrow=act=="L" or act=="R"
    end
  end
  if act=="EXT" then
    if editing then editing=false else return "home" end
  elseif act=="ENT" then
    if isLocal(sel) then editing=not editing else editing=false end
  elseif (act=="L" or act=="R") and (editing or arrow) then
    local k=sel-1+base
    local val=values[k]
    if isLocal(sel) and val then
      local nextVal=val+(act=="L" and -1 or 1)
      if math.abs(nextVal)<=125 then
        model.setFlightMode(fm,{trimsValues={[k]=nextVal}})
        values[k]=nextVal
      end
    end
  elseif act=="UP" or act=="DN" or act=="L" or act=="R" then
    editing=false
    sel=(sel-1+((act=="UP" or act=="L") and -1 or 1))%4+1
  end
  for i=1,4 do
    local k=i-1+base
    local localTrim=isLocal(i)
    local val=values[k]
    ui.drawRow(58+(i-1)*55,42,trims[i],localTrim and val or "Linked",i==sel,i==sel and editing,localTrim)
  end
  ui.drawFooter(editing and "Wheel: Change    ENT: Done" or ("Flight mode "..fm.."    Wheel: Move    ENT: Edit"))
end

function M.run(act,t)
  if id~="trims" and act=="EXT" then return "home" end
  ui.clear()
  ui.drawHeader(names[id])
  if id=="trims" then return trimPage(act,t) end
  if panel then return panel(act,t) end
  for i,item in ipairs(inputs) do
    local x,y=9+236*((i-1)%2),48+41*math.floor((i-1)/2)
    local text=math.floor((getValue(item) or 0)/10.24+0.5).."%"
    lcd.drawText(x,y+17,string.upper(item),VCENTER+WHITE)
    lcd.drawFilledRectangle(x+85,y,135,34,ui.C_EDIT)
    lcd.drawText(x+152,y+17,text,CENTER+VCENTER+BOLD+BLACK)
  end
end
return M
