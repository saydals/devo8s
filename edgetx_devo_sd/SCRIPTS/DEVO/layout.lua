-- The Devo LCD is 320x240. Map edges separately and keep bitmap aspect ratios.
local M = {}
local bg, header = lcd.RGB(40,80,108), lcd.RGB(112,112,112)
local paper, ink = lcd.RGB(248,252,248), lcd.RGB(0,0,0)
local alarm = lcd.RGB(240,0,0)
-- Channel gauge fill/label colors, left to right: orange, blue, red, yellow.
local gaugeColors = { lcd.RGB(255,128,0), lcd.RGB(0,64,255), lcd.RGB(255,0,0), lcd.RGB(255,255,0) }
local floor = math.floor
local icons = {}
local barColors = {}
for i=1,5 do
  barColors[i]=lcd.RGB(255,floor((i-1)*255/4+0.5),0)
end

local function bitmap(name)
  if icons[name] == nil then
    icons[name] = Bitmap.open("/SCRIPTS/DEVO/icons/" .. name .. ".png")
  end
  return icons[name]
end

local function modelIcon(state, name)
  if not name or name == "" then return bitmap("noicon") end
  if state.imageName ~= name then
    state.imageName = name
    state.image = Bitmap.open("/IMAGES/" .. name)
  end
  if state.image then
    local w,h=Bitmap.getSize(state.image)
    if w>0 and h>0 then return state.image end
  end
  return bitmap("noicon")
end

local function canvas(zone)
  local function X(x) return zone.x + floor(x * zone.w / 320 + 0.5) end
  local function Y(y) return zone.y + floor(y * zone.h / 240 + 0.5) end
  local function rect(x,y,w,h,color,outline)
    local l,t = X(x),Y(y)
    local width,height = math.max(1,X(x+w)-l),math.max(1,Y(y+h)-t)
    if outline then lcd.drawRectangle(l,t,width,height,color,1)
    else lcd.drawFilledRectangle(l,t,width,height,color) end
  end
  local function label(x,y,w,h,s,font,color)
    local width,height = X(x+w)-X(x),Y(y+h)-Y(y)
    local tw,th = lcd.sizeText(s,font)
    if tw > width or th > height then
      font = SMLSIZE
      if y==0 then
        tw,th = lcd.sizeText(s,BOLD)
        if tw<=width and th<=height then font=BOLD end
      end
      if lcd.sizeText(s,font) > width then
        s = "--" -- Never clip a numeric field into a different reading.
      end
    end
    lcd.drawText(X(x+w/2),Y(y+h/2),s,CENTER+VCENTER+font+color)
  end
  local function icon(x,y,w,h,b,padding)
    local bw,bh = Bitmap.getSize(b)
    if bw<=0 or bh<=0 then return end
    local pad=padding or 0
    local left,top=X(x)+pad,Y(y)+pad
    local width,height=X(x+w)-pad-left,Y(y+h)-pad-top
    -- EdgeTX accepts integer percent only. Fit both dimensions, including
    -- when the source is smaller than the available display area.
    local scale=math.min(floor(width*100/bw),floor(height*100/bh))
    if scale>0 then
      local dx=floor((width-floor(bw*scale/100))/2)
      local dy=floor((height-floor(bh*scale/100))/2)
      local x,y=left+dx,top+dy
      lcd.drawBitmap(b,x,y,scale)
      return x,y,floor(bw*scale/100)
    end
  end
  return rect,label,icon
end

local function trim(rect,x,y,length,vertical,source)
  local function mark(pos,size,inset,color,outline)
    if vertical then rect(x+inset,y+pos,10-2*inset,size,color,outline)
    else rect(x+pos,y+inset,size,10-2*inset,color,outline) end
  end
  mark(0,length,0,WHITE,true)
  for i=1,7 do mark(floor(i*length/8),1,3,WHITE) end
  local value = getValue(source) or 0
  local ratio = math.max(-1,math.min(1,value/1024))
  local mid = (length-6)/2
  mark(mid + (vertical and -1 or 1)*ratio*(mid-1),6,2,
       value == 0 and ink or alarm)
end

local switchNames={"sa","sb","sc","sd"}
local controlSources={}
local knobCenter=lcd.RGB(106,244,176)
local knobAccent=lcd.RGB(101,222,246)

local function readControl(name)
  local id=controlSources[name]
  if id==nil then
    local source=getFieldInfo(name)
    if not source and (name=="s1" or name=="s2") then
      source=getFieldInfo("p"..string.sub(name,2))
    end
    id=source and source.id or false
    controlSources[name]=id
  end
  if id then
    local value=getValue(id)
    if type(value)=="number" then return math.max(-1024,math.min(1024,value)) end
  end
end

local function drawKnob(icon,label,x,name)
  local value=readControl(name)
  local centered=value and math.abs(value)<=20
  local imageName,display="knob-gauge-off","--"
  if value then
    display=tostring(floor(value*100/1024+0.5))
    if centered then
      imageName="knob-gauge-center"
    else
      local direction=value<0 and "negative" or "positive"
      local level=math.ceil(math.abs(value)*6/1024)
      imageName="knob-gauge-"..direction.."-"..level
    end
  end
  local left,top,size=icon(x,36,32,36,bitmap(imageName))
  local color=centered and knobCenter or knobAccent
  if not left then
    label(x,36,32,36,display,SMLSIZE,color)
    return
  end
  local width=lcd.sizeText(display,SMLSIZE)
  local font=width<=size-6 and SMLSIZE or (TINSIZE or SMLSIZE)
  lcd.drawText(left+floor(size/2),top+floor(size*0.56+0.5),display,CENTER+VCENTER+font+color)
end

-- Shared edges in the original Devo coordinate system.
local headerBottom,modeRight,channelTop=32,200,135
function M.tap(state,touch)
  local x,y=touch.x*320/state.zone.w,touch.y*240/state.zone.h
  if y<headerBottom and x<48 then return "main" end
  if y<headerBottom and x>=95 and x<226 then return "main" end
  if x>=modeRight and y>=headerBottom and y<channelTop then return "setup" end
  if x>=modeRight and y>=channelTop and y<218 then return "monitor" end
  if x>=9 and x<122 and y>=41 and y<217 then
    local i=y>=193 and 6 or math.min(5,1+math.floor((y-41)/27))
    local box=state.cfg.boxes[i]
    if box.kind=="timer" then return "timers" end
    if box.kind=="ch" then return "monitor" end
    return "telemetry"
  end
end

-- Short box title for the value display: both RPM items show as "RPM",
-- channels keep just "CHn", everything else is cut to 4 characters.
local function shortLabel(s)
  if not s or s == "" then return "" end
  if s == "Main RPM" then return "RPM" end
  if s == "Tail RPM" then return "RPM" end
  local tn = string.match(s, "^Timer (%d+)")
  if tn then return "Tmr" .. tn end
  local ch = string.match(s, "^CH%d+")
  if ch then return ch end
  local w = string.gsub(s, "%s", "")
  if #w > 4 then w = string.sub(w, 1, 4) end
  return w
end

function M.draw(state,t)
  local z,cfg = state.zone,state.cfg
  local info = model.getInfo() or {}
  local name = info.name ~= "" and info.name or "Model"
  lcd.drawFilledRectangle(z.x,z.y,z.w,z.h,bg)
  local rect,label,icon = canvas(z)
  local linked,lq = t.getLinkStatus()
  rect(0,0,320,headerBottom,header)
  icon(0,0,32,31,bitmap("options"))
  local quality=linked and math.max(0,math.min(100,lq)) or 0
  local bars=floor(quality/20)
  for i=1,5 do
    local h=2+4*i
    rect(45+(i-1)*8,27-h,6,h,i>bars and WHITE or barColors[i],i>bars)
  end
  label(96,0,128,32,name,MIDSIZE,WHITE)
  local battery=t.battery
  if battery.low then rect(240,0,80,32,alarm) end
  label(240,0,79,32,battery.value and string.format("%.2fV",battery.value/100) or "--",MIDSIZE,WHITE)

  for i=1,6 do
    local y = i == 6 and 193 or 41+(i-1)*27
    local h = i == 5 and 39 or 24
    local boxName,value,alert = t.readBox(cfg.boxes[i],linked)
    rect(9,y,113,h,alert and alarm or paper)
    rect(9,y,113,h,ink,true)
    -- A "None" box is left empty, as in the firmware (element skipped).
    if cfg.boxes[i].kind ~= "none" then
      local fg = alert and WHITE or (t.colorOf and t.colorOf(cfg.boxes[i].color) or ink)
      label(10,y,42,h,shortLabel(boxName),SMLSIZE,fg)
      label(54,y,67,h,value,i == 5 and DBLSIZE or MIDSIZE,fg)
    end
  end

  drawKnob(icon,label,127,"s1")
  drawKnob(icon,label,168,"s2")
  for i,name in ipairs(switchNames) do
    local value = readControl(name)
    local position = value and (value < -512 and "up" or value > 512 and "down" or "mid")
    local y=77+(i-1)*35
    if position then
      icon(149,y,28,32,bitmap("switch-"..string.sub(name,2).."-"..position))
    else
      label(149,y,28,32,string.upper(string.sub(name,2)).." ?",SMLSIZE,WHITE)
    end
  end
  trim(rect,133,75,140,true,"trim-thr")
  trim(rect,183,75,140,true,"trim-ele")
  trim(rect,6,220,125,false,"trim-rud")
  trim(rect,191,220,125,false,"trim-ail")
  -- Model image sits right of S2 and above the channel labels.
  icon(modeRight,headerBottom,320-modeRight,channelTop-headerBottom,
       modelIcon(state,info.bitmap),6)
  for i=1,4 do
    local ch = cfg.bars and cfg.bars[i] or i
    local x = 205+30*(i-1)
    local value = math.max(-100,math.min(100,t.readChannelPct(ch)))
    local fill = floor((value+100)*57/200+0.5)
    rect(x,150,10,59,WHITE,true)
    if fill > 0 then rect(x+1,208-fill,8,fill,gaugeColors[i]) end
    label(x-9,channelTop,28,15,tostring(ch),SMLSIZE,gaugeColors[i])
  end
end
return M
