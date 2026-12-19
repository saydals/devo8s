-- Devo mixer: channel button opens limits, template button opens the editor.
local M = {}
local base = "/SCRIPTS/DEVO/"
local store = loadScript(base.."mix_store.lua")()
local ui,limits,editor
local channel,top,side = 1,1,1
local capture=loadScript("/SCRIPTS/DEVO/capture.lua")()
local sources,positions = {},capture.positions()
local function addSource(id,name)
  sources[#sources+1]={id=id,name=name}
end

function M.init(shared)
  ui=shared
  for _,name in ipairs({"ail","ele","thr","rud","sa","sb","sc","sd","se","sf","s1","s2","sw1","sw2","sw3","sw4","sw5","sw6","max"}) do
    local info=getFieldInfo(name)
    if not info and (name=="s1" or name=="s2") then info=getFieldInfo("p"..string.sub(name,2)) end
    if info then
      addSource(info.id,string.upper(name))
      sources[#sources].physical=name~="max"
      if string.match(name,"^s[a-f]$") or string.match(name,"^sw%d$") then
        local sw=getSwitchInfo and getSwitchInfo(info.id)
        sources[#sources].momentary=(sw and sw.type==1) or (not sw and name=="sf")
      end
    end
  end
  -- Include configured native inputs without exposing the EdgeTX inputs editor.
  for i=1,32 do
    local info=getFieldInfo("input"..i)
    if info and model.getInputsCount(i-1)>0 then
      local input=model.getInput(i-1,0)
      local name=input and input.inputName
      addSource(info.id,"I"..i..(name and " "..name or ""))
      sources[#sources].inputName=name
    end
  end

end

local function sourceLabel(id,short)
  local prefix=id<0 and "!" or ""
  id=math.abs(id)
  for _,src in ipairs(sources) do
    if src.id==id then
      if short and src.inputName and src.inputName~="" then return prefix..src.inputName end
      return prefix..src.name
    end
  end
  return prefix..((getSourceName and getSourceName(id)) or "Source")
end

local function template(ch,n)
  if n==0 then return "None" end
  local m=model.getMix(ch,0)
  if n==1 and (m.switch or 0)==0 and (m.multiplex or 0)~=1 then return "Simple" end
  if n>=2 and n<=3 and (m.switch or 0)==0 and (m.multiplex or 0)~=1 then
    local maxInfo=getFieldInfo("max")
    local maxId=maxInfo and maxInfo.id
    for i=2,n do
      local r=model.getMix(ch,i-1)
      -- A fixed DR line stores MAX as its source; it still belongs to Expo&DR.
      local sameSource=r and (r.source==m.source or (maxId and math.abs(r.source or 0)==maxId))
      if not sameSource or (r.switch or 0)==0 or r.multiplex~=2 then
        return "Complex"
      end
    end
    return "Expo&DR"
  end
  return "Complex"
end

local function drawList()
  ui.clear()
  ui.drawHeader("Mixer")
  if channel<top then top=channel end
  if channel>=top+7 then top=channel-6 end
  for i=0,6 do
    local ch=top+i
    local y=46+i*35
    local out=model.getOutput(ch-1)
    local n=store.baseCount(ch-1)
    local mix=n>0 and model.getMix(ch-1,0)
    local name=out and out.name or ""
    if mix then name=sourceLabel(mix.source,true) end
    ui.drawButton(10,y,78,32,ch.."CH",channel==ch and side==1)
    if out and out.revert==1 then name=name=="" and "REV" or name.." REV" end
    if name~="" then
      local font=lcd.sizeText(name,0)>130 and SMLSIZE or 0
      lcd.drawText(159,y+16,name,CENTER+VCENTER+font+WHITE)
    end
    ui.drawButton(230,y,138,32,template(ch-1,n),channel==ch and side==2)
    if mix then
      local val=getOutputValue and getOutputValue(ch-1) or getValue("ch"..ch)
      local live=math.floor((val or 0)/10.24+0.5)
      lcd.drawText(420,y+16,live.."%",CENTER+VCENTER+WHITE)
    end
  end
  ui.pager(channel,16)
end

local function open()
  if side==1 then
    limits=loadScript(base.."page_limits.lua")()
    limits.init(ui)
    limits.openChannel(channel)
    return limits.run()
  end
  editor=loadScript(base.."mix_editor.lua")()
  local count=store.baseCount(channel-1)
  editor.init(ui,store,channel-1,count,template(channel-1,count),sources,positions,sourceLabel)
  editor.run()
end

function M.customHeader() return editor~=nil end

function M.run(act,t,event)
  if editor then
    if editor.run(act,t,event) then editor=nil drawList() end
    return
  end
  if limits then
    if act=="EXT" and not limits.isEditing() then limits=nil drawList()
    else limits.run(act,t) end
    return
  end
  if act=="EXT" then return "home"
  elseif act=="L" or act=="R" then
    -- Row-major focus: channel, template, next channel, next template.
    local pos=((channel-1)*2+side-1+(act=="R" and 1 or -1))%32
    channel,side=math.floor(pos/2)+1,pos%2+1
  elseif act=="UP" then channel=(channel-2)%16+1
  elseif act=="DN" then channel=channel%16+1
  elseif act=="ENT_LONG" then side=3-side
  elseif act=="ENT" then return open()
  elseif act=="TAP" and t then
    channel=ui.pagerTouch(t,channel,16,7) or channel
    for i=0,6 do
      if ui.hitTest(t,10,46+i*35,460,32) then
        channel,side=top+i,t.x<222 and 1 or 2
        return open()
      end
    end
  end
  drawList()
end
return M
