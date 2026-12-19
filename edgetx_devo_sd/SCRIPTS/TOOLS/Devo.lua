-- toolName = "TNS|Devo|TNE"
-- Standalone EdgeTX application. All navigation starts at the flight screen.
local base="/SCRIPTS/DEVO/"
local ui,lcdPage,data,screen,stack,problem,identity
local menus={
  main={"Main menu",{"Model menu","model"},{"Transmitter menu","tx"}},
  model={"Model menu",{"Model","setup"},{"Mixer","mixer"},{"Timers","timers"},
         {"Trims","trims"},{"Main Page","layout"}},
  tx={"Transmitter menu",{"Channel monitor","monitor"},{"Telemetry monitor","telemetry"},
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
  local n=#items-1
  if act=="EXT" then pop() return end
  if frame.id=="main" then
    local cols={menus.model,menus.tx}
    local rows={#cols[1]-1,#cols[2]-1}
    frame.col=frame.col or 1
    frame.row=frame.row or 1
    if act=="UP" or act=="L" then
      if act=="UP" then frame.row=(frame.row-2)%rows[frame.col]+1
      else frame.col=frame.col%2+1 frame.row=math.min(frame.row,rows[frame.col]) end
    elseif act=="DN" or act=="R" then
      if act=="DN" then frame.row=frame.row%rows[frame.col]+1
      else frame.col=(frame.col-1)%2+1 frame.row=math.min(frame.row,rows[frame.col]) end
    elseif act=="ENT" then
      open(cols[frame.col][frame.row+1][2]) return
    end
    ui.clear()
    ui.drawHeader(items[1])
    for c=1,2 do
      local x=(c==1) and 6 or 246
      local w=(c==1) and 234 or 228
      lcd.drawText(x+8,44,(c==1) and "Model menu" or "Transmitter menu",SMLSIZE+ui.C_MUTED)
      for i=1,rows[c] do
        local y=48+(i-1)*42
        local label=cols[c][i+1][1]
        if act=="TAP" and ui.hitTest(t,x,y,w,38) then
          frame.col,frame.row=c,i
          open(cols[c][i+1][2])
          return
        end
        if frame.col==c and frame.row==i then lcd.drawRectangle(x,y,w,38,ui.C_RED,2) end
        lcd.drawText(x+8,y+19,i..".",VCENTER+WHITE)
        lcd.drawText(x+40,y+19,label,VCENTER+SMLSIZE+WHITE)
      end
    end
    return
  end
  if act=="UP" or act=="L" then frame.sel=(frame.sel-2)%n+1
  elseif act=="DN" or act=="R" then frame.sel=frame.sel%n+1
  elseif act=="ENT" then open(items[frame.sel+1][2]) return end
  ui.clear()
  ui.drawHeader(items[1])
  for i=1,n do
    local y=48+(i-1)*47
    if act=="TAP" and ui.hitTest(t,6,y,468,44) then
      frame.sel=i
      open(items[i+1][2])
      return
    end
    if frame.sel==i then lcd.drawRectangle(6,y,468,44,ui.C_RED,2) end
    lcd.drawText(14,y+22,i..".",VCENTER+WHITE)
    lcd.drawText(54,y+22,items[i+1][1],VCENTER+WHITE)
  end
end

local quick={ENT="main",ENT_LONG="main",SYS="tx",TELE="monitor"}
local function dispatch(frame,act,t,event)
  if frame.id=="flight" then
    local target=screen.cfg.quick[act] or quick[act]
    if act=="TAP" and t then target=lcdPage.tap(screen,t) end
    if target then open(target) else lcdPage.draw(screen,data) end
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
  if #stack==1 and (act=="EXT" or act=="EXT_LONG") then return 1 end
  data.battery.update()
  local frame=stack[#stack]
  dispatch(frame,act,t,event)
  if frame~=stack[#stack] then dispatch(stack[#stack],nil,nil,0) end
  if #stack>1 then data.battery.banner() end
  return 0
end
return {init=init,run=run}
