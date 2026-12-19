local M={}
local ui,id,data,sel,panel,editing
local names={telemetry="Telemetry monitor",inputs="Input monitor"}
local inputs={"ail","ele","thr","rud","sa","sb","sc","sd","se","sf","s1","s2"}
function M.init(shared,page,telemetry)
  ui,id,data,sel,editing=shared,page,telemetry,1,false
  if id=="telemetry" then panel=loadScript("/SCRIPTS/DEVO/sensors.lua")().new(ui,data,false) end
end

function M.run(act,t)
  if act=="EXT" then return "home" end
  ui.clear()
  ui.drawHeader(names[id])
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
