-- toolName = "TNS|Devo|TNE"
-- Standalone EdgeTX application. All navigation starts at the flight screen.
local base="/SCRIPTS/DEVO/"
local ui,lcdPage,data,screen,stack,problem,identity
-- One integrated Main menu: Model menu and Transmitter menu are only the two
-- column titles on this page, not pages of their own.
local menus={
  main={"Main menu"},
}
local columns={
  {"Model menu",{"Model","setup"},{"Mixer","mixer"},{"Timers","timers"},
                 {"Trims","trims"},{"Main Page","layout"}},
  {"Transmitter menu",{"Channel monitor","monitor"},{"Telemetry monitor","telemetry"},
                 {"Input monitor","inputs"},{"Battery","battery"}},
}
local function module(name)
  local chunk,err=loadScript(base..name..".lua")
  if not chunk then error(err or name) end
  return chunk()
end
local function reload()
  screen.cfg=module("page_layout").read(data)
  identity=model.getInfo().filename
end
local function init()
  stack={{id="flight"}}
  problem=nil
  if LCD_W~=480 or LCD_H~=320 then problem="Devo requires 480 x 320" return end
  ui=module("ui")
  data=module("telem")
  data.battery=module("battery")
  ui.battery=data.battery
  lcdPage=module("layout")
  screen={zone={x=0,y=0,w=LCD_W,h=LCD_H}}
  reload()
end
local function open(id)
  local frame={id=id,sel=1}
  if not menus[id] then
    local file=({telemetry="instruments",inputs="instruments"})[id] or "page_"..id
    frame.page=module(file)
    frame.page.init(ui,id,data)
  end
  stack[#stack+1]=frame
end
local function pop()
  if #stack>1 then
    local id=stack[#stack].id
    stack[#stack]=nil
    if id=="layout" or id=="setup" then reload() end
  end
end

local function menu(frame,act,t)
  local items=menus[frame.id]
  if act=="EXT" then pop() return end
  local total=#columns[1]-1+#columns[2]-1
  -- The wheel walks through every item in order (Model column, then
  -- Transmitter column), like every other menu.
  frame.sel=((frame.sel or 1)-1)%total+1
  if act=="UP" or act=="L" then frame.sel=(frame.sel-2)%total+1
  elseif act=="DN" or act=="R" then frame.sel=frame.sel%total+1
  elseif act=="ENT" then
    local idx=frame.sel
    for _,col in ipairs(columns) do
      if idx<=#col-1 then open(col[idx+1][2]) return end
      idx=idx-(#col-1)
    end
    return
  end
  ui.clear()
  ui.drawHeader(items[1])
  lcd.drawLine(240,46,240,306,SOLID,ui.C_BORDER)
  local base=0
  for c,col in ipairs(columns) do
    local x=(c==1) and 10 or 250
    local w=220
    lcd.drawText(x+10,60,col[1],VCENTER+BOLD+WHITE)
    lcd.drawLine(x,74,x+w,74,SOLID,ui.C_BORDER)
    for i=1,#col-1 do
      local y=82+(i-1)*46
      local item=col[i+1]
      if act=="TAP" and ui.hitTest(t,x,y,w,40) then
        frame.sel=base+i
        open(item[2])
        return
      end
      if frame.sel==base+i then lcd.drawRectangle(x,y,w,40,ui.C_RED,2) end
      lcd.drawText(x+10,y+20,i..".",VCENTER+WHITE)
      lcd.drawText(x+42,y+20,item[1],VCENTER+WHITE)
    end
    base=base+#col-1
  end
end

local quick={ENT="main",ENT_LONG="main",EXT="main",SYS="main",TELE="monitor"}
local function dispatch(frame,act,t,event)
  if frame.id=="flight" then
    local target=screen.cfg.quick[act] or quick[act]
    if act=="TAP" and t then target=lcdPage.tap(screen,t) end
    if target=="flight" then
      stack={stack[1]}
      lcdPage.draw(screen,data)
    elseif target and target~="none" then open(target) else lcdPage.draw(screen,data) end
    return
  end
  local custom=frame.page and frame.page.customHeader and frame.page.customHeader()
  if not custom and act=="TAP" then act=ui.checkHeaderTouch(t) or act end
  if act=="TELE" then
    if frame.id=="monitor" then pop() else open("monitor") end
    return
  elseif act=="SYS" then
    reload()
    stack={{id="flight"}}
    return
  end
  if menus[frame.id] then return menu(frame,act,t) end
  local nextPage=frame.page.run(act,t,event)
  if nextPage=="home" then pop()
  elseif nextPage then open(nextPage) end
end

local function run(event,t)
  if problem then
    lcd.clear()
    lcd.drawText(8,20,problem,SMLSIZE+RED)
    return event==EVT_VIRTUAL_EXIT and 1 or 0
  end
  if identity and model.getInfo().filename~=identity then init() end
  local act=ui.mapEvent(event)
  if act=="ENT_LONG" and killEvents then killEvents(event) end
  -- PAGE (short or long) never exits the app; holding RTN long exits
  -- via the firmware default. Short PAGE on the flight screen opens
  -- the Main menu (see the quick table in dispatch).
  data.battery.update()
  local frame=stack[#stack]
  dispatch(frame,act,t,event)
  if frame~=stack[#stack] then dispatch(stack[#stack],nil,nil,0) end
  if #stack>1 then data.battery.banner() end
  return 0
end
return {init=init,run=run}
