local M={}
local ui,id,data,sel,panel
local names={telemetry="Telemetry monitor",inputs="Input monitor",trims="Trims"}
local inputs={"ail","ele","thr","rud","sa","sb","sc","sd","se","sf","s1","s2"}
local trims={"RUD","ELE","THR","AIL"}
function M.init(shared,page,telemetry)
  ui,id,data,sel=shared,page,telemetry,1
  if id=="telemetry" then panel=loadScript("/SCRIPTS/DEVO/sensors.lua")().new(ui,data,false) end
end

local function trimPage(act,t)
  local fm=getFlightMode()
  local mode=model.getFlightMode(fm)
  local values=mode and mode.trimsValues
  if not values then return end
  local base=values[0]~=nil and 0 or 1
  if act=="TAP" then
    local i,a=ui.rowTap(t,58,55,42,4)
    if i then sel,act=i,a end
  end
  if act=="UP" then sel=(sel-2)%4+1
  elseif act=="DN" or act=="ENT" then sel=sel%4+1 end
  for i=1,4 do
    local k=i-1+base
    local localTrim=mode.trimsModes and mode.trimsModes[k]==fm*2
    local val=values[k]
    if i==sel and localTrim and val and (act=="L" or act=="R") then
      local nextVal=val+(act=="L" and -1 or 1)
      if math.abs(nextVal)<=125 then
        model.setFlightMode(fm,{trimsValues={[k]=nextVal}})
        val=nextVal
      end
    end
    ui.drawRow(58+(i-1)*55,42,trims[i],localTrim and val or "Linked",i==sel,false,localTrim)
  end
  ui.drawFooter("Flight mode "..fm)
end

function M.run(act,t)
  if act=="EXT" then return "home" end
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
