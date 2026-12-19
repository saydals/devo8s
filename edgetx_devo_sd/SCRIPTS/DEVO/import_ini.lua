-- No model is changed during file selection, mapping, or preview.
local capture=loadScript("/SCRIPTS/DEVO/capture.lua")()
local watch
local M={}
local convert=loadScript("/SCRIPTS/DEVO/convert.lua")()
local ui,files,ini,map,plan,notice
local stage,sel,page,editing,confirmSel="files",1,1,false,1
local folder="/DEVO_IMPORT/"
local function scan()
  files={}
  for i=0,31 do
    local name=i==0 and "default.ini" or i==31 and "dsmx.ini" or "model"..i..".ini"
    local f=io.open(folder..name,"r")
    if f then files[#files+1]=name io.close(f) end
  end
  sel=1
end
function M.init(shared)
  ui,stage,sel,page,editing,watch,confirmSel=shared,"files",1,1,false,nil,1
  scan()
end
local function readFile()
  local f=io.open(folder..files[sel],"r")
  if not f then notice="Cannot open file" return end
  local blocks,n={},0
  repeat
    local block=io.read(f,1024) or ""
    if #block==0 then break end
    blocks[#blocks+1]=block
    n=n+#block
    if string.find(block,"%z") then break end
  until n>32768
  io.close(f)
  local ok,result=pcall(convert.parse,table.concat(blocks))
  if not ok then notice="Invalid INI / check file" return end
  ini,map,stage,sel,editing,watch,notice=result,convert.mapping(),"mapping",1,false,nil,nil
end

local function pick(act,t)
  local n=#files
  if act=="EXT" then return "home" end
  if n==0 then
    ui.drawButton(40,128,400,46,"No INI in /DEVO_IMPORT/ - Rescan")
    if act=="ENT" or act=="TAP" then scan() end
    return
  end
  if act=="UP" or act=="L" then sel=(sel-2)%n+1
  elseif act=="DN" or act=="R" then sel=sel%n+1
  elseif act=="ENT" then readFile() return
  elseif act=="TAP" then sel=ui.pagerTouch(t,sel,n,6) or sel end
  local first=math.floor((sel-1)/6)*6+1
  for i=first,math.min(n,first+5) do
    local y=45+36*(i-first)
    ui.drawRow(y,33,files[i],"Review",sel==i)
    if act=="TAP" and ui.hitTest(t,10,y,460,33) then sel=i return readFile() end
  end
  lcd.drawText(12,264,notice or "Select a model file",SMLSIZE+WHITE)
  ui.pager(sel,n)
end

local function mapping(act,t)
  local arrow=false
  if act=="TAP" then
    local row,a=ui.rowTap(t,44,34,31,6)
    if row then
      if row~=sel then editing,watch=false,nil end
      sel,act=row,a
      arrow=act=="L" or act=="R"
    elseif ui.hitTest(t,260,257,210,35) then
      editing,watch=false,nil
      sel,act=7,"ENT"
    end
  end
  if act=="EXT" then
    if editing then editing,watch=false,nil
    else stage,sel,editing,watch="files",1,false,nil return end
  elseif act=="ENT" then
    if sel==7 then
      editing,watch=false,nil
      local ok,value=pcall(convert.plan,ini,map)
      if not ok then notice="Cannot convert file" stage,sel="files",1 return end
      stage,plan,page="review",value,1
      return
    else
      editing=not editing
      watch=editing and capture.watch(capture.positions(18)) or nil
    end
  elseif ((act=="L" or act=="R") and (editing or arrow)) or ((act=="UP" or act=="DN") and editing) then
    if sel<=6 then
      local name=convert.names[sel]
      map.choice[name]=(map.choice[name]-1+((act=="L" or act=="UP") and -1 or 1))%6+1
      if editing then watch=capture.watch(capture.positions(18)) end
    end
  elseif act=="UP" or act=="DN" or act=="L" or act=="R" then
    editing,watch=false,nil
    sel=(sel-1+((act=="UP" or act=="L") and -1 or 1))%7+1
  elseif watch then
    local id=watch()
    if id then map.choice[convert.names[sel]]=math.floor((id-1)/3)+1 end
  end
  for i,name in ipairs(convert.names) do
    local g=map.groups[map.choice[name]]
    local label=g and (g[1].label.." / "..g[#g].label) or "Unavailable"
    ui.drawRow(44+34*(i-1),31,name,label,i==sel,i==sel and editing,true)
  end
  lcd.drawText(12,266,string.sub(ini.name or "Model",1,20),WHITE)
  ui.drawButton(260,257,210,35,"Review",sel==7)
  ui.drawFooter(editing and "Move switch / wheel / UPDN    ENT: Done" or "Wheel: Move    ENT: Edit / Review    PAGE: Back")
end

local function review(act,t)
  local pages=math.max(1,math.ceil(#plan.notes/4))
  if act=="EXT" then stage,editing,watch="mapping",false,nil return end
  if act=="TAP" then
    if ui.hitTest(t,10,256,100,36) then act="L"
    elseif ui.hitTest(t,115,256,100,36) then act="R"
    elseif ui.hitTest(t,256,256,214,36) then act="ENT" end
  end
  if act=="L" or act=="UP" then page=math.max(1,page-1)
  elseif act=="R" or act=="DN" then page=math.min(pages,page+1)
  elseif act=="ENT" then
    if page<pages then page=page+1
    elseif #plan.channels+#plan.timers>0 then stage,confirmSel="confirm",1 end
  end
  lcd.drawText(12,46,"To "..(model.getInfo().name or "").." / "..plan.identity,BOLD+WHITE)
  lcd.drawText(12,76,string.format("%d channels   %d mixes   %d curves   %d timers",
    #plan.channels,plan.mixes,#plan.curves,#plan.timers),SMLSIZE+WHITE)
  lcd.drawText(12,103,"Review exclusions and travel before use",ui.C_YELLOW)
  for i=1,4 do
    local note=plan.notes[4*(page-1)+i]
    if note then lcd.drawText(16,125+i*23,string.sub(note,1,52),SMLSIZE+WHITE) end
  end
  ui.drawButton(10,256,100,36,"< Prev")
  ui.drawButton(115,256,100,36,"Next >")
  ui.drawButton(256,256,214,36,page<pages and "More" or "Continue")
  ui.drawFooter("Travel is approximate. Review "..page.." / "..pages)
end

function M.run(act,t)
  local prev=stage
  ui.clear()
  ui.drawHeader("Import INI",stage=="mapping" and "Switches" or "")
  if stage=="files" then
    local res=pick(act,t)
    if res then return res end
  elseif stage=="mapping" then mapping(act,t)
  elseif stage=="review" then review(act,t)
  elseif stage=="confirm" then
    if act=="L" or act=="R" or act=="UP" or act=="DN" then confirmSel=3-confirmSel end
    lcd.drawText(240,74,"Replace settings in "..(model.getInfo().name or "").."?",CENTER+BOLD+WHITE)
    lcd.drawText(240,116,"Use a backup model with drive power disconnected.",CENTER+SMLSIZE+ui.C_YELLOW)
    lcd.drawText(240,150,"RF, binding and failsafe are not imported.",CENTER+SMLSIZE+WHITE)
    ui.drawButton(24,206,200,48,"Cancel",confirmSel==1)
    ui.drawButton(256,206,200,48,"Save to model",confirmSel==2)
    if act=="EXT" or (act=="ENT" and confirmSel==1) or (act=="TAP" and ui.hitTest(t,24,206,200,48)) then stage="review"
    elseif act=="ENT_LONG" or (act=="ENT" and confirmSel==2) or (act=="TAP" and ui.hitTest(t,256,206,200,48)) then
      local ok
      ok,notice=convert.apply(plan)
      stage=ok and "done" or "failed"
      ini,plan,map=nil,nil,nil
    end
    ui.drawFooter("Wheel: Select    ENT: Confirm    PAGE: Back")
  else
    lcd.drawText(240,112,notice,CENTER+BOLD+(stage=="done" and ui.C_GREEN or ui.C_RED))
    lcd.drawText(240,155,"Check all channels and switches before use.",CENTER+WHITE)
    ui.drawButton(140,216,200,40,"Back")
    if act=="EXT" or act=="TAP" or act=="ENT" then return "home" end
  end
  if stage~=prev then return M.run(nil,nil) end
end
return M
