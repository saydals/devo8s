-- One-shot migration only. This module is loaded solely by Model setup > Import.
local M={}
local reset=loadScript("/SCRIPTS/DEVO/timer_reset.lua")()
local store=loadScript("/SCRIPTS/DEVO/mix_store.lua")()
local function integer(v,default,lo,hi)
  if v==nil then return default end
  local n=tonumber(v)
  assert(n and n==math.floor(n) and n>=lo and n<=hi,"Invalid number")
  return n
end
local function flag(v)
  if v==nil or v=="false" or v=="0" then return false end
  assert(v=="true" or v=="1","Invalid flag")
  return true
end
local function trim(s) return string.match(s,"^%s*(.-)%s*$") end

-- Preserve the order of repeated [mixer] sections. Devo files may be padded.
function M.parse(raw)
  assert(raw and #raw>0 and #raw<=32768,"Empty or oversized INI")
  local ini={channels={},timers={},mixers={},ignored={}}
  local current=ini
  raw=string.match(raw,"^[^%z]*")
  for line in string.gmatch(raw,"[^\r\n]+") do
    local s=trim(line)
    if s~="" and not string.find(s,"^[;#]") then
      local section=string.match(s,"^%[([^%]]+)%]$")
      if section then
        section=string.lower(section)
        current={}
        local ch=tonumber(string.match(section,"^channel(%d+)$"))
        local timer=tonumber(string.match(section,"^timer(%d+)$"))
        if ch and ch>=1 and ch<=16 then
          assert(not ini.channels[ch],"Duplicate channel")
          ini.channels[ch]=current
        elseif timer and timer>=1 and timer<=3 then
          ini.timers[timer]=current
        elseif section=="mixer" then
          assert(#ini.mixers<64,"Too many mixes")
          ini.mixers[#ini.mixers+1]=current
        else
          local key=string.match(section,"^%a+") or section
          ini.ignored[key]=true
        end
      else
        local k,v=string.match(s,"^([^=]+)=(.*)$")
        assert(k,"Invalid INI line")
        k=string.lower(trim(k))
        if current~=ini or k=="name" then current[k]=trim(v) end
      end
    end
  end
  for _,m in ipairs(ini.mixers) do
    local ch=tonumber(string.match(string.lower(m.dest or ""),"^ch(%d+)$"))
    if ch and ch>=1 and ch<=16 then
      local c=ini.channels[ch] or {}
      ini.channels[ch]=c
      c.lines=c.lines or {}
      c.lines[#c.lines+1]=m
    else
      assert(string.match(string.lower(m.dest or ""),"^virt%d+$"),"Invalid mix destination")
      ini.ignored.virtual=true
    end
  end
  return ini
end

-- Use actual available positions, not ordinal indices from a different radio.
M.names={"FMODE","MIX","AIL DR","ELE DR","RUD DR","GEAR"}
function M.mapping()
  local map={groups={},choice={}}
  if switches then
    for id,label in switches(1,18) do
      local n=math.floor((id-1)/3)+1
      local group=map.groups[n] or {}
      map.groups[n]=group
      group[#group+1]={id=id,label=label}
    end
  end
  for i,name in ipairs(M.names) do map.choice[name]=i end
  return map
end
local function position(map,name)
  if not name or name=="None" or name=="0" then return 0 end
  local key,num=string.match(string.upper(name),"^!?([A-Z ]+)(%d)$")
  local group=map.groups[map.choice[key]]
  assert(group and #group>=2,"Switch "..name)
  if key=="FMODE" or key=="MIX" then assert(#group==3,"Need 3 positions "..name) end
  local n=tonumber(num)+1
  if key~="FMODE" and key~="MIX" and n==2 then n=#group end
  assert(group[n],"Switch "..name)
  return (string.sub(name,1,1)=="!" and -1 or 1)*group[n].id
end
local function source(name)
  local info=getFieldInfo(string.lower(name))
  assert(info and info.id and info.id>0,"Source "..name)
  return info.id
end
local function points(s)
  local p={}
  for v in string.gmatch((s or "")..",","([^,]*),") do
    p[#p+1]=integer(trim(v),nil,-100,100)
  end
  return p
end

-- Avoid overwriting curves referenced by native mixes, inputs or outputs.
local function slots()
  local used,free={},{}
  local function mark(m)
    if m and m.curveType==3 then used[math.abs(m.curveValue)]=true end
  end
  for i=0,31 do
    for j=0,model.getMixesCount(i)-1 do mark(model.getMix(i,j)) end
    for j=0,model.getInputsCount(i)-1 do mark(model.getInput(i,j)) end
    local o=model.getOutput(i)
    if o and o.curve then used[math.abs(o.curve+1)]=true end
  end
  for i=1,32 do
    local c=model.getCurve(i-1)
    if c and not used[i] and (c.name or "")=="" and not c.x and not c.smooth then
      local blank=true
      for _,y in ipairs(c.y) do if y~=0 then blank=false end end
      if blank then free[#free+1]=i end
    end
  end
  return free
end

local functions={["greater-than-0"]=1,["less-than-0"]=2,absval=3,["zero/max"]=4,["min/max"]=6}
local function convertMix(m,lines,map,plan)
  local kind=string.lower(m.curvetype or "none")
  local src=string.upper(m.src or "")
  local sw=position(map,m.switch)
  local mux=({replace=2,add=0,multiply=1})[m.muxtype or "replace"]
  assert(mux,"Unsupported mux")
  local line={weight=integer(m.scalar,100,-125,125),offset=integer(m.offset,0,-125,125),
      switch=sw,multiplex=mux,curveType=0,curveValue=0,carryTrim=m.usetrim=="0"}
  if kind=="fixed" then line.source=source("max")
  elseif string.match(src,"^!?[A-Z ]+%d$") and not string.match(src,"^!?CH%d$") then
    -- A Devo switch used as a source yields -100/+100, not a three-level axis.
    local id=position(map,src)
    local low,high=-100,100
    if string.match(kind,"^%d+point$") then
      local p=points(m.points)
      assert(#p==tonumber(string.match(kind,"%d+")) and #p>=3,"Switch curve")
      low,high=p[1],p[#p]
    else
      assert(kind=="none" or kind=="expo" or kind=="deadband","Switch curve")
    end
    local function scalar(v)
      local x=v*line.weight/100
      return x<0 and math.ceil(x) or math.floor(x)
    end
    line.source=source("max")
    if sw==0 then
      assert(mux==2,"Switch mux")
      local off=store.copy(line)
      off.weight=scalar(low)
      lines[#lines+1]=off
      line.switch,line.weight=id,scalar(high)
    else
      -- A positive condition on the same physical switch fixes its source.
      assert(sw>0 and math.floor((sw-1)/3)==math.floor((math.abs(id)-1)/3),"Switch combination")
      local active=(math.abs(id)==sw)==(id>0)
      line.weight=scalar(active and high or low)
    end
  else
    local inverted=string.sub(src,1,1)=="!"
    if inverted then src=string.sub(src,2) end
    assert(src=="AIL" or src=="ELE" or src=="THR" or src=="RUD","Source "..src)
    line.source=(inverted and -1 or 1)*source(src)
    if kind=="expo" then
      local p=points(m.points or "0,0")
      assert(#p==2 and p[1]==p[2],"Asymmetric expo")
      line.curveType,line.curveValue=1,p[1]
    elseif functions[kind] then
      assert(not m.points or tonumber(m.points)==0,"Curve threshold")
      line.curveType,line.curveValue=2,functions[kind]
    elseif string.match(kind,"^%d+point$") then
      local p=points(m.points)
      assert(#p==tonumber(string.match(kind,"%d+")) and #p>=3 and #p<=13,"Invalid points")
      if not plan.free then plan.free=slots() end
      local id=plan.free[#plan.curves+1]
      assert(id,"No free curve")
      plan.curves[#plan.curves+1]={id=id-1,value={type=0,smooth=flag(m.smooth),y=p}}
      line.curveType,line.curveValue=3,id
    else assert(kind=="none" or (kind=="deadband" and m.points=="0,0"),"Curve "..kind) end
  end
  lines[#lines+1]=line
end

local function channel(n,c,map,plan)
  local out=store.copy(assert(model.getOutput(n-1),"No channel"))
  local lines={}
  if c.lines then
    for _,m in ipairs(c.lines) do convertMix(m,lines,map,plan) end
    if c.template=="expo_dr" and #lines<=3 then
      for i,m in ipairs(lines) do m.name="DR"..i end
    end
  end
  if c.safetysw then
    local sw=position(map,c.safetysw)
    assert(sw~=0,"Missing Safety")
    lines[#lines+1]={name="Hold",source=source("max"),switch=sw,multiplex=2,
      weight=integer(c.safetyval,0,-125,125),offset=0,curveType=0,curveValue=0}
  end
  if not c.lines and not c.safetysw then lines=nil end
  if c.reverse or c.lines then out.revert=flag(c.reverse) and 1 or 0 end
  if c.subtrim or c.lines then
    -- EdgeTX reverses after the trim; Devo reverses before it.
    out.offset=integer(c.subtrim,0,-1000,1000)*(out.revert==1 and -1 or 1)
  end
  local plus=integer(c.scalar or c["scale+"],100,0,250)
  local minus=integer(c["scalar-"] or c["scale-"],0,0,250)
  if minus==0 then minus=plus end
  local lo=integer(c.min,-150,-250,0)
  local hi=integer(c.max,150,0,250)
  if out.revert==1 then lo,hi=-hi,-lo end
  if c.lines or c.min or c.max or c.scalar or c["scalar-"] or c["scale-"] or c["scale+"] then
    -- Match the two endpoints. EdgeTX interpolates between them differently.
    out.min=math.max(lo*10,(out.offset or 0)-minus*10)
    out.max=math.min(hi*10,(out.offset or 0)+plus*10)
    if not c.lines and not c.scalar and not c["scalar-"] and not c["scale-"] and not c["scale+"] then
      if c.min then out.min=lo*10 end
      if c.max then out.max=hi*10 end
    end
    if out.min< -1500 or out.max>1500 then
      plan.notes[#plan.notes+1]="Ch"..n.." travel limited to 150%"
      out.min,out.max=math.max(-1500,out.min),math.min(1500,out.max)
    end
    assert(out.min<=0 and out.max>=0 and math.abs(out.offset or 0)<=1000,"Output range")
    if out.min< -1000 or out.max>1000 then plan.extended=true end
  end
  if c.failsafe then plan.ignored.failsafe=true end
  if c.speed then plan.ignored.speed=true end
  if c.lines and (out.curve or (out.symetrical or 0)~=0 or (out.ppmCenter or 0)~=0) then
    plan.notes[#plan.notes+1]="Ch"..n.." keeps existing output options"
  end
  if c.safetysw and not c.lines then
    local existing={}
    for i=0,store.baseCount(n-1)-1 do existing[#existing+1]=model.getMix(n-1,i) end
    existing[#existing+1]=lines[1]
    lines=existing
  end
  return {id=n-1,out=out,lines=lines}
end

local function timer(i,t,map)
  local kind=t.type or "stopwatch"
  local down=kind=="countdown" or kind=="cntdn-prop"
  local prop=kind=="stop-prop" or kind=="cntdn-prop"
  assert(down or kind=="stopwatch" or prop,"Timer type")
  local start=down and integer(t.time,0,1,35999) or 0
  assert(not down or start>0,"Timer time")
  local sw,mode=0,0
  if t.src=="THR" then mode=prop and 4 or 3
  elseif t.src then sw=position(map,t.src) mode=1 end
  assert(model.getTimer(i-1),"Timer unavailable")
  return {id=i-1,value={start=start,value=start,mode=mode,switch=sw}}
end
local function reason(err)
  return string.match(tostring(err),":%d+: (.*)") or tostring(err)
end

function M.plan(ini,map)
  local info=model.getInfo()
  local plan={identity=info.filename or info.name,channels={},timers={},curves={},mixes=0,
    notes={},ignored=store.copy(ini.ignored)}
  for i=1,16 do
    local c=ini.channels[i]
    if c then
      local before=#plan.curves
      local ok,item=pcall(channel,i,c,map,plan)
      if ok then
        plan.channels[#plan.channels+1]=item
        plan.mixes=plan.mixes+(item.lines and #item.lines or 0)
      else
        while #plan.curves>before do plan.curves[#plan.curves]=nil end
        plan.notes[#plan.notes+1]="Skip Ch"..i.." / "..reason(item)
      end
    end
  end
  local reserved={}
  for i=1,3 do
    local t=ini.timers[i]
    if t then
      local ok,item=pcall(timer,i,t,map)
      if ok then plan.timers[#plan.timers+1]=item
      else plan.notes[#plan.notes+1]="Skip Timer "..i.." / "..reason(item) end
      if ok and t.resetsrc then
        local valid,sw=pcall(position,map,t.resetsrc)
        local current,slot,err=reset.find(item.id,reserved)
        if not valid or err or sw==item.value.switch or (current~=0 and current~=sw) then
          plan.notes[#plan.notes+1]="Skip Timer "..i.." reset / "..(err or "check switches")
        elseif sw~=0 then
          reserved[slot]=true
          item.reset=sw
          plan.notes[#plan.notes+1]="Timer "..i.." reset / "..(getSwitchName(sw) or sw)
        end
      end
    end
  end
  for key in pairs(plan.ignored) do plan.notes[#plan.notes+1]="Excluded / "..key end
  local list={}
  for _,item in ipairs(plan.channels) do list[#list+1]=item.id+1 end
  if #list>0 then table.insert(plan.notes,1,"Apply Ch "..table.concat(list,",")) end
  if plan.extended and not info.extendedLimits then
    plan.notes[#plan.notes+1]="Enable extended limits (>100%)"
  end
  return plan
end

local function verify(actual,wanted)
  if not actual then return false end
  for k,v in pairs(wanted) do
    if type(v)=="table" then
      if not verify(actual[k],v) then return false end
    elseif actual[k]~=v then return false end
  end
  return true
end

-- Native model writes are synchronous, but do not all return success codes.
-- Record the old tables first and undo in reverse order on a failed readback.
function M.apply(plan)
  local info=model.getInfo()
  if (info.filename or info.name)~=plan.identity then return false,"Model changed" end
  if #plan.channels+#plan.timers==0 then return false,"Nothing to import" end
  local undo={}
  local function remember(fn) undo[#undo+1]=fn end
  local function commit()
    if plan.extended and not info.extendedLimits then
      remember(function() model.setInfo({extendedLimits=false}) return not model.getInfo().extendedLimits end)
      model.setInfo({extendedLimits=true})
      assert(model.getInfo().extendedLimits,"Extended limits unavailable")
    end
    for _,item in ipairs(plan.curves) do
      local idx,c=item.id,item.value
      local old=model.getCurve(idx)
      remember(function() return model.setCurve(idx,old)==0 end)
      assert(model.setCurve(idx,c)==0 and verify(model.getCurve(idx),c),"Curve write failed")
    end
    for _,item in ipairs(plan.channels) do
      local idx=item.id
      if item.lines then
        local old={}
        for i=1,model.getMixesCount(idx) do old[i]=model.getMix(idx,i-1) end
        remember(function() return not store.replace(idx,0,model.getMixesCount(idx),old) end)
        local err=store.replace(idx,0,#old,item.lines)
        assert(not err,"Mix write failed Ch"..(idx+1))
      end
      local out=model.getOutput(idx)
      remember(function() model.setOutput(idx,out) return verify(model.getOutput(idx),out) end)
      model.setOutput(idx,item.out)
      assert(verify(model.getOutput(idx),item.out),"Output write failed Ch"..(idx+1))
    end
    for _,item in ipairs(plan.timers) do
      local idx=item.id
      local old=model.getTimer(idx)
      remember(function() model.setTimer(idx,old) return verify(model.getTimer(idx),old) end)
      model.setTimer(idx,item.value)
      assert(verify(model.getTimer(idx),item.value),"Timer write failed")
      if item.reset then
        local current=reset.find(idx)
        assert(current==0 or current==item.reset,"Reset changed")
        local err=reset.write(idx,item.reset,remember)
        assert(not err,err)
      end
    end
  end
  local ok,err=pcall(commit)
  if ok then return true,"Saved to "..(info.name or "model") end
  local restored=true
  for i=#undo,1,-1 do
    local success,verified=pcall(undo[i])
    if not success or not verified then restored=false end
  end
  return false,restored and ("Reverted / "..reason(err)) or "Restore failed! Check model."
end
return M
