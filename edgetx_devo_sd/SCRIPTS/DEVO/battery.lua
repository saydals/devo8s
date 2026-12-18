-- Radio-wide Devo preferences. All voltages below are integer centivolts.
local path="/DEVO_CFG/battery.cfg"
local M={offset=0}
local general=getGeneralSettings and getGeneralSettings()
M.native=general and general.battWarn
M.limit=math.max(600,math.min(760,math.floor((M.native or 6.6)*10+0.5)*10))

local function read()
  local f=io.open(path,"r")
  if not f then return end
  local raw=io.read(f,32)
  io.close(f)
  return raw
end

local a,b=string.match(read() or "","^(%d+),(%-?%d+)$")
a,b=tonumber(a),tonumber(b)
if a and a>=600 and a<=760 and a%10==0 and b and math.abs(b)<=100 then
  M.limit,M.offset=a,b
end

function M.save(limit,offset)
  local raw=string.format("%d,%d",limit,offset)
  local f=io.open(path,"w")
  if not f then return false end
  io.write(f,raw)
  io.close(f)
  if read()~=raw then return false end
  M.limit,M.offset=limit,offset
  return true
end

local last
function M.update()
  local raw=getValue("tx-voltage")
  M.raw=type(raw)=="number" and raw>0 and math.floor(raw*100+0.5) or nil
  M.value=M.raw and M.raw+M.offset or nil
  M.low=M.value and M.value<=M.limit
  if not M.low then return end
  local now=getTime()
  if not last or now<last or now-last>=1500 then
    last=now
    if playTone then playTone(1800,250,150,1) end
  end
end

function M.banner()
  if M.low and getTime()-last<250 then
    lcd.drawFilledRectangle(0,LCD_H-24,LCD_W,24,RED)
    lcd.drawText(math.floor(LCD_W/2),LCD_H-12,string.format("LOW TX BATTERY   %.2fV",M.value/100),
                 CENTER+VCENTER+BOLD+WHITE)
  end
end
return M
