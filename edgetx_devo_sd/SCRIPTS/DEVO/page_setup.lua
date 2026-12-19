-- EdgeTX retains responsibility for selecting models, RF modules and binding.
local M={}
local ui,sel,draft,key,images,chosen,status
local keys="ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 -_"
function M.init(shared)
  ui,sel,key,status=shared,1,1,nil
end
local function keyboard(act,t)
  if act=="EXT" then draft=nil return end
  if act=="L" or act=="R" then key=(key-1+(act=="L" and -1 or 1))%41+1 end
  if act=="UP" or act=="DN" then key=(key-1+(act=="UP" and -8 or 8))%41+1 end
  ui.clear()
  ui.drawHeader("Model name",draft)
  for i=1,41 do
    local x,y=6+59*((i-1)%8),48+42*math.floor((i-1)/8)
    if i>=40 then x,y=(i==40 and 419 or 6),(i==40 and 216 or 258) end
    local label=i==40 and "Del" or i==41 and "OK" or string.sub(keys,i,i)
    ui.drawButton(x,y,55,38,label,i==key)
    if (act=="TAP" and ui.hitTest(t,x,y,55,38)) or (i==key and act=="ENT") then
      key=i
      if i==41 then
        if string.find(draft,"%S") then model.setInfo({name=draft}) draft=nil end
      elseif i==40 then draft=string.sub(draft,1,-2)
      elseif #draft<12 then draft=draft..label end
      break
    end
  end
end
local function chooseIcon(act,t)
  if act=="EXT" then images=nil return end
  if act=="TAP" then
    local i=math.floor((t.y-48)/38)+1
    if t.x>=10 and t.x<470 and i>=1 and i<=6 then
      local index=math.floor((chosen-1)/6)*6+i
      if images[index] then chosen,act=index,"ENT" end
    else chosen=ui.pagerTouch(t,chosen,#images,6) or chosen end
  end
  if act=="UP" or act=="L" then chosen=(chosen-2)%#images+1
  elseif act=="DN" or act=="R" then chosen=chosen%#images+1
  elseif act=="ENT" then
    model.setInfo({bitmap=images[chosen]})
    images=nil
    return
  end
  ui.clear()
  ui.drawHeader("Model icon")
  local first=math.floor((chosen-1)/6)*6+1
  for i=first,math.min(first+5,#images) do
    ui.drawButton(10,48+(i-first)*38,460,35,i==1 and "None" or images[i],i==chosen)
  end
  ui.pager(chosen,#images)
end
local function loadIcons()
  images,chosen={""},1
  local iter=dir("/IMAGES")
  if not iter then return end
  for file in iter do
    local s=string.lower(file)
    if #file<=14 and (string.match(s,"%.png$") or string.match(s,"%.bmp$") or string.match(s,"%.jpg$")) then
      images[#images+1]=file
    end
  end
end
function M.run(act,t)
  if images then return chooseIcon(act,t) end
  if draft then return keyboard(act,t) end
  if act=="EXT" then return "home" end
  local info=model.getInfo()
  local rows={{"Model Chage","Load"},{"Model name",info.name}}
  if dir then rows[3]={"Model icon",info.bitmap~="" and info.bitmap or "None"} end
  if act=="UP" or act=="L" then sel=(sel-2)%#rows+1
  elseif act=="DN" or act=="R" then sel=sel%#rows+1 end
  ui.clear()
  ui.drawHeader("Model setup")
  for i,row in ipairs(rows) do
    local y=52+(i-1)*53
    ui.drawRow(y,42,row[1],row[2] or "",sel==i)
    if (act=="TAP" and ui.hitTest(t,10,y,460,42)) or (act=="ENT" and sel==i) then
      sel=i
      if i==1 then
        if not model.openModelSelect then
          status="Model selection requires Devo firmware"
        elseif not model.openModelSelect() then
          status="Could not open model selection"
        else
          status=nil
        end
        break
      elseif i==2 then
        draft=info.name or ""
        return keyboard()
      elseif i==3 then
        loadIcons()
        return chooseIcon()
      end
    end
  end
  lcd.drawText(16,260,info.filename or "",SMLSIZE+WHITE)
  ui.drawFooter(status or "Load opens EdgeTX model selection")
end
return M
