-- The editor works on local copies until OK. All native fields not shown by
-- Devo stay on the original line when its template is unchanged.
local capture=loadScript("/SCRIPTS/DEVO/capture.lua")()
local watch,editing=nil,false
local curveMath=loadScript("/SCRIPTS/DEVO/curve_math.lua")()
local M={}
local ui,store,ch,count,original,sources,positions,sourceLabel
local modes={"None","Simple","Expo&DR","Complex"}
local mux={[0]="add","multiply","replace"}
local mode,lines,dr,complex,first,focus,page,fields,warning
local dirty,confirm=false,false
local curvePage,curveIndex,curveLine,curveKind
local pending={}
-- A point count belongs to a shared slot. Browsing slots must not queue
-- writes to the slots we pass through. Keep graph edits separate from previews.
local previews,lastSlot,lastExpo,lastSource={},{},{},{}
local function baseCurve(index)
  return pending[index] or model.getCurve(index)
end
local function getCurve(index)
  local preview=previews[index]
  if preview then
    for i,line in ipairs(lines) do
      if line==preview.owner and (mode~="Expo&DR" or i==1 or (line.switch or 0)~=0) then
        return preview.curve
      end
    end
  end
  return baseCurve(index)
end
local function slot(m)
  if m.curveType==3 and (m.curveValue or 0)~=0 then return math.abs(m.curveValue) end
end
local function release(m)
  local id=slot(m)
  if id then
    lastSlot[m]=m.curveValue
    local preview=previews[id-1]
    if preview and preview.owner==m then previews[id-1]=nil end
  elseif m.curveType==1 then lastExpo[m]=m.curveValue end
end
local function selectPoints(m,id,n)
  local idx=math.abs(id)-1
  local c=baseCurve(idx)
  if not c then warning="Curve slot unavailable" return end
  release(m)
  m.curveType,m.curveValue=3,id
  previews[idx]=n~=#c.y and {owner=m,curve=curveMath.resize(c,n)} or nil
end
local function maxSource()
  local info=getFieldInfo("max")
  return info and info.id or nil
end
local function isFixed(m)
  local maxId=maxSource()
  return maxId and math.abs(m.source or 0)==maxId and (m.curveType or 0)==0 and (m.curveValue or 0)==0
end
local function isLinear(m)
  return (m.curveType or 0)==0 and (m.curveValue or 0)==0 and not isFixed(m)
end
local function switchActive(id)
  if not id or id==0 then return false end
  local on=capture.active and capture.active(math.abs(id)) or false
  if id<0 then return not on end
  return on
end
local function signedStep(list,id,d,unsignedId)
  return capture.signedStep(list,id,d,unsignedId)
end
local function defaultSource()
  local def=(ch<=3 and sources[ch+1]) or sources[1]
  return def and def.id or nil
end
local function changeCurve(m,d)
  local id=slot(m)
  local current=id and getCurve(id-1)
  local choice=current and (#current.y+1) or (m.curveType==1 and 2 or (isFixed(m) and 1 or 0))
  -- 0 = 1-to-1, 1 = Fixed, 2 = Expo, 3..18 = 2PT..17PT.
  choice=(choice+d)%(curveMath.maxPoints+2)
  if choice==1 then
    local maxId=maxSource()
    if not maxId then warning="MAX source unavailable" return end
    release(m)
    if m.source and m.source~=maxId then lastSource[m]=m.source end
    m.source,m.offset,m.curveType,m.curveValue=maxId,0,0,0
  else
    if isFixed(m) then m.source=lastSource[m] or defaultSource() end
    if choice==0 then
      release(m)
      m.curveType,m.curveValue=0,0
    elseif choice==2 then
      release(m)
      m.curveType,m.curveValue=1,lastExpo[m] or 0
    else
      selectPoints(m,id and m.curveValue or lastSlot[m] or 1,choice-1)
    end
  end
end
local function changeSlot(m,d)
  local id=slot(m)
  if not id then return end
  local current=getCurve(id-1)
  local n=current and #current.y or 5
  local target=(id-1+d)%32+1
  selectPoints(m,m.curveValue<0 and -target or target,n)
end
local function editCurve(m)
  if slot(m) then
    curveIndex,curveLine,curveKind=math.abs(m.curveValue)-1,nil,nil
    local c=getCurve(curveIndex)
    if not c then return end
    local draft=store.copy(c)
    draft.y=store.copy(c.y)
    curvePage=loadScript("/SCRIPTS/DEVO/page_curves.lua")()
    curvePage.init(ui,curveIndex,draft,curveMath)
    curvePage.run()
    return
  end
  local p
  if isFixed(m) then
    p={kind="fixed",title="Fixed",label="Fixed",value=m.weight or 0,min=-125,max=125,default=0,offset=0}
  elseif isLinear(m) then
    p={kind="linear",title="1-to-1",label="Scale",value=m.weight or 100,min=-125,max=125,default=100,offset=m.offset or 0}
  elseif m.curveType==1 then
    p={kind="expo",title="Expo",label="Expo",value=m.curveValue or 0,min=-100,max=100,default=0,weight=m.weight or 100,offset=m.offset or 0}
  else
    return
  end
  curveIndex,curveLine,curveKind=nil,m,p.kind
  curvePage=loadScript("/SCRIPTS/DEVO/page_curves.lua")()
  curvePage.init(ui,p,nil,curveMath)
  curvePage.run()
end

local function changeMode(nextMode)
  mode,page,focus=nextMode,1,1
  if mode=="Simple" then lines={first}
  elseif mode=="Expo&DR" then lines=dr
  elseif mode=="Complex" then lines=complex
  else lines={} end
end

function M.init(shared,backend,index,n,kind,src,sw,label)
  ui,store,ch,count,original,sources,positions,sourceLabel=shared,backend,index,n,kind,src,sw,label
  previews,lastSlot,lastExpo,lastSource={},{},{},{}
  complex={}
  for i=1,n do complex[i]=store.copy(model.getMix(ch,i-1)) end
  local default=sources[ch+1] or sources[1]
  if ch>3 then default=sources[1] end
  if n==0 then
    complex[1]={source=default and default.id,weight=100,offset=0,switch=0,
                multiplex=2,curveType=0,curveValue=0}
  end
  first=store.copy(complex[1])
  if kind~="Simple" then first.switch,first.multiplex=0,2 end
  dr={}
  for i=1,3 do
    dr[i]=store.copy(kind=="Expo&DR" and complex[i] or first)
    if i>n or kind~="Expo&DR" then dr[i].switch=0 end
  end
  changeMode(kind=="None" and "Simple" or kind)
end

local function curveName(m)
  local v=m.curveValue or 0
  if m.curveType==3 and v~=0 then
    local c=getCurve(math.abs(v)-1)
    return c and ui.pointCount(c) or "Curve"
  end
  if m.curveType==1 then return "Expo" end
  if isFixed(m) then return "Fixed" end
  if v==0 then return "1-to-1" end
  return m.curveType==0 and "Diff" or "Function"
end

local function adjust(field,d,id)
  local k,m=field.key,field.line
  warning,confirm=nil,false
  if k=="mode" then
    for i,v in ipairs(modes) do
      if v==mode then changeMode(modes[(i-1+d)%#modes+1]) return end
    end
  elseif k=="page" then page=(page-1+d)%#lines+1 return
  elseif k=="count" then
    if d>0 and #lines<64 then
      local extra=store.copy(lines[page])
      extra.name,extra.weight,extra.multiplex="",0,0
      lines[#lines+1]=extra
      page=#lines
    elseif d<0 and #lines>1 then
      lines[#lines]=nil
      page=math.min(page,#lines)
    end
  elseif k=="source" then
    if id then
      -- Re-moving the same input toggles its sign; a different input is positive.
      if id~=maxSource() and math.abs(m.source or 0)==id then m.source=-m.source else m.source=id end
    else
      local preserved
      m.source,preserved=signedStep(sources,m.source or 0,d,maxSource())
      if preserved then warning="Source kept (not in list)" return end
    end
    if mode=="Expo&DR" then
      for i=2,3 do if not isFixed(dr[i]) then dr[i].source=m.source end end
    end
  elseif k=="switch" then
    if #positions<2 then warning="No switch available" return end
    local other
    if mode=="Expo&DR" then
      if m==dr[2] then other=dr[3] elseif m==dr[3] then other=dr[2] end
    end
    local newId
    if id then
      if id~=0 and math.abs(m.switch or 0)==id then newId=-m.switch else newId=id end
    else
      local preserved
      newId,preserved=signedStep(positions,m.switch or 0,d)
      if preserved then warning="Switch kept (not in list)" return end
      -- The wheel skips the other column's condition instead of landing on it.
      if other then
        local guard=0
        while newId~=0 and newId==(other.switch or 0) and guard<128 do
          newId=signedStep(positions,newId,d)
          guard=guard+1
        end
      end
    end
    if other and newId~=0 and (other.switch or 0)==newId then warning="Switch 1/2 must differ" return end
    m.switch=newId
  elseif k=="multiplex" then m.multiplex=((m.multiplex or 0)+d)%3
  elseif k=="curve" then
    -- Function/Diff native curves are shown but not replaced by the wheel.
    if (m.curveType or 0)==2 or ((m.curveType or 0)==0 and (m.curveValue or 0)~=0) then
      warning="Curve kept (native type)" return
    end
    changeCurve(m,d)
  elseif k=="slot" then changeSlot(m,d)
  else
    if math.abs(m[k] or 0)>= 1024 then warning="Linked value" return end
    local limit=k=="curveValue" and 100 or 125
    m[k]=ui.clamp((m[k] or 0)+d,-limit,limit)
  end
  dirty=true
end

local function save()
  if not dirty and original==mode then return true end
  local result={}
  for i,m in ipairs(lines) do
    if not m.source then warning="Select a source" return end
    if mode~="Expo&DR" or i==1 or (m.switch or 0)~=0 then
      local line=store.copy(m)
      if mode=="Expo&DR" then
        if original~="Expo&DR" or i>count then
          line.name,line.multiplex="DR"..(#result+1),2
        end
      end
      result[#result+1]=line
    end
  end
  if mode=="Expo&DR" then
    local seenSwitch={}
    for _,line in ipairs(result) do
      local sw=line.switch or 0
      if sw~=0 then
        if seenSwitch[sw] then warning="Switch 1/2 must differ" return end
        seenSwitch[sw]=true
      end
    end
  end
  if mode=="Expo&DR" and #result<2 then warning="Select Switch 1 or Switch 2" return end
  local changes,seen={},{}
  local resize
  for _,line in ipairs(result) do
    local id=slot(line)
    if id and not seen[id] then
      seen[id]=true
      local idx=id-1
      if pending[idx] or previews[idx] then
        local before,after=model.getCurve(idx),getCurve(idx)
        if not before or not after then warning="Curve slot unavailable" return end
        if pending[idx] or #before.y~=#after.y then
          local delta=#after.y-#before.y
          if delta~=0 then resize=resize or id end
          changes[#changes+1]={idx=idx,old=before,new=after,delta=delta*(after.x and 2 or 1)}
        end
      end
    end
  end
  if not confirm and resize then
    local msg=#changes==1 and ("Shared slot "..resize..": "..#changes[1].old.y.."->"..#changes[1].new.y.."PT") or "Resize shared curves"
    if #result<count or (mode~=original and count>0) then msg=msg.." + replace mix" end
    warning,confirm=msg.."? OK again",true
    return
  end
  if not confirm and (#result<count or (mode~=original and count>0)) then
    warning,confirm="Replace current mix? Press OK again.",true
    return
  end
  warning=nil
  -- Release point storage before growing another curve. Undo in reverse.
  table.sort(changes,function(a,b) return a.delta<b.delta end)
  local written=0
  for i,item in ipairs(changes) do
    local code=model.setCurve(item.idx,item.new)
    if code~=0 then
      warning=code==3 and "Not enough curve memory" or "Cannot save curve"
      break
    end
    written=i
    local check=model.getCurve(item.idx)
    if not check or #check.y~=#item.new.y then warning="Curve size not saved" break end
  end
  if not warning then warning=store.replace(ch,0,count,result) end
  if warning then
    for i=written,1,-1 do
      local item=changes[i]
      if model.setCurve(item.idx,item.old)~=0 then warning="Restore failed! Check EdgeTX curves" end
    end
  end
  return not warning
end

local function graph(x,y,w,h,m)
  local cv=m.curveValue or 0
  local c=m.curveType==3 and cv~=0 and getCurve(math.abs(cv)-1)
  local prepared=c and curveMath.prepare(c)
  local function scaled(v)
    return ui.clamp((v*m.weight+(m.offset or 0))/100,-1,1)
  end
  local fixedCurve=isFixed(m)
  local reverse=(m.source or 0)<0
  local function value(u)
    if fixedCurve then return scaled(1) end
    if reverse then u=-u end
    local v=u
    if prepared then
      v=curveMath.value(prepared,cv<0 and -100*u or 100*u)/100
    elseif m.curveType==1 then
      local a=math.abs(cv)/100
      local t=cv<0 and 1-math.abs(u) or math.abs(u)
      v=t*(1-a)+t*t*t*a
      if cv<0 then v=1-v end
      if u<0 then v=-v end
    elseif m.curveType==0 and cv*u<0 then v=u*(1-math.abs(cv)/100)
    elseif m.curveType==2 then
      v=({math.max(0,u),math.min(0,u),math.abs(u),u>0 and 1 or 0,u<0 and -1 or 0,u>=0 and 1 or -1})[cv] or u
    end
    return scaled(v)
  end
  lcd.drawFilledRectangle(x,y,w+1,h+1,BLACK)
  for i=1,7 do
    local color=i==4 and WHITE or lcd.RGB(48,48,48)
    local gx,gy=x+math.floor(w*i/8),y+math.floor(h*i/8)
    lcd.drawLine(gx,y,gx,y+h,SOLID,color)
    lcd.drawLine(x,gy,x+w,gy,SOLID,color)
  end
  local function py(v) return y+math.floor((1-v)*h/2) end
  local px,prev
  local function plot(u,v)
    local nx,ny=x+math.floor((u+1)*w/2),py(v)
    if px then lcd.drawLine(px,prev,nx,ny,SOLID,WHITE) end
    px,prev=nx,ny
  end
  if prepared then
    curveMath.trace(prepared,w,function(u,v)
      plot(((cv<0)~=reverse and -u or u)/100,scaled(v/100))
    end,math.abs(m.weight)+math.abs(m.offset or 0)>100)
  else
    for i=0,24 do
      local u=i/12-1
      plot(u,value(u))
    end
  end
  local raw=fixedCurve and 0 or getValue(math.abs(m.source))
  local input=ui.clamp((type(raw)=="number" and raw or 0)/1024,-1,1)
  lcd.drawFilledCircle(x+math.floor((input+1)*w/2),py(value(input)),3,ui.C_ACCENT)
  if c or isFixed(m) or isLinear(m) or m.curveType==1 then
    fields[#fields+1]={x=x,y=y,w=w+1,h=h+1,key="graph",line=m}
    if focus==#fields then lcd.drawRectangle(x,y,w+1,h+1,ui.C_RED,2) end
  end
end

local function spin(x,y,w,key,text,line)
  local h=mode=="Expo&DR" and key~="mode" and 24 or 31
  fields[#fields+1]={x=x,y=y,w=w,h=h,key=key,line=line}
  ui.drawButton(x,y,32,h,"<")
  ui.drawButton(x+32,y,w-64,h,tostring(text),focus==#fields,editing and focus==#fields)
  ui.drawButton(x+w-32,y,32,h,">")
end

local function row(y,text,key,val,m)
  lcd.drawText(6,y+15,text,VCENTER+WHITE)
  spin(85,y,158,key,val,m)
end

local function curve(y,m)
  row(y,"Curve","curve",curveName(m),m)
  if isFixed(m) then row(y+36,"Fixed","weight",(m.weight or 0).."%",m)
  elseif isLinear(m) then row(y+36,"1-to-1","weight",(m.weight or 0).."%",m)
  elseif m.curveType==1 then row(y+36,"Expo","curveValue",m.curveValue.."%",m)
  elseif slot(m) then row(y+36,"Slot","slot",slot(m),m) end
end

local function draw()
  fields={}
  ui.clear()
  lcd.drawFilledRectangle(0,0,480,40,ui.C_HEADER)
  lcd.drawText(7,20,"Ch"..(ch+1),VCENTER+WHITE)
  spin(70,4,164,"mode",mode)
  local m=lines[page]
  if mode=="Simple" then
    row(64,"Src","source",sourceLabel(m.source),m)
    curve(112,m)
    if not isFixed(m) then
      if not isLinear(m) then row(193,"Scale","weight",m.weight,m) end
      row(241,"Offset","offset",m.offset or 0,m)
    end
    if m.source then graph(268,70,192,200,m) end
  elseif mode=="Complex" then
    row(48,"Mixers","count",#lines)
    lcd.drawText(254,63,"Page",VCENTER+WHITE)
    spin(315,48,158,"page",page)
    row(84,"Switch","switch",capture.switchName(m.switch),m)
    lcd.drawText(254,99,"Mux",VCENTER+WHITE)
    spin(315,84,158,"multiplex",mux[m.multiplex or 0],m)
    row(120,"Src","source",sourceLabel(m.source),m)
    curve(156,m)
    if not isFixed(m) then
      if not isLinear(m) then row(228,"Scale","weight",m.weight,m) end
      row(264,"Offset","offset",m.offset or 0,m)
    end
    if m.source then graph(278,123,182,166,m) end
  elseif mode=="Expo&DR" then
    local activeCol=1
    if (dr[3].switch or 0)~=0 and switchActive(dr[3].switch) then activeCol=3
    elseif (dr[2].switch or 0)~=0 and switchActive(dr[2].switch) then activeCol=2 end
    for i,line in ipairs(dr) do
      local x=4+(i-1)*159
      lcd.drawText(x+76,50,i==1 and "Src" or "Switch "..(i-1),CENTER+VCENTER+SMLSIZE+(i==activeCol and ui.C_RED or WHITE))
      if i==1 then spin(x,60,152,"source",sourceLabel(line.source),line)
      else spin(x,60,152,"switch",capture.switchName(line.switch),line) end
      if i==1 or (line.switch or 0)~=0 then
        spin(x,87,152,"weight","Scale "..line.weight,line)
        spin(x,114,152,"curve",curveName(line),line)
        if isFixed(line) or isLinear(line) then spin(x,141,152,"weight",(line.weight or 0).."%",line)
        elseif line.curveType==1 then spin(x,141,152,"curveValue",line.curveValue.."%",line)
        elseif slot(line) then spin(x,141,152,"slot","Slot "..slot(line),line) end
        if line.source then graph(x,167,151,151,line) end
      end
    end
  end
  fields[#fields+1]={x=244,y=4,w=132,h=31,key="cancel"}
  ui.drawButton(244,4,132,31,"Cancel",focus==#fields)
  fields[#fields+1]={x=388,y=4,w=84,h=31,key="ok"}
  ui.drawButton(388,4,84,31,"OK",focus==#fields)
  if warning then ui.drawFooter(warning) end
end

local function edit(on)
  editing,watch=on,nil
  if not on then return end
  local f=fields[focus]
  if f.key=="source" then watch=capture.watch(sources,true)
  elseif f.key=="switch" then watch=capture.watch(positions,false) end
end

function M.run(act,t,event)
  if curvePage then
    local result,c=curvePage.run(act,t,event)
    if result then
      if result=="save" then
        if curveLine then
          if curveKind=="expo" then curveLine.curveValue=c else curveLine.weight=c end
          dirty=true
        else
          pending[curveIndex],previews[curveIndex],dirty=c,nil,true
        end
        warning,confirm=nil,false
      end
      curvePage,curveLine,curveKind=nil,nil,nil
      draw()
    end
    return
  end
  if act=="TAP" then
    for i,f in ipairs(fields) do
      if ui.hitTest(t,f.x,f.y,f.w,f.h) then
        if i~=focus then edit(false) end
        focus=i
        if f.key=="graph" or f.key=="cancel" or f.key=="ok" then act="ENT"
        elseif t.x<f.x+32 or t.x>=f.x+f.w-32 then
          act=t.x<f.x+32 and "L" or "R"
          edit(true)
        else act="ENT" end
        break
      end
    end
  end
  if act=="EXT" then
    if editing then edit(false) else return true end
  elseif act=="ENT_LONG" then
    edit(false)
    if save() then return true end
  elseif act=="ENT" then
    local f=fields[focus]
    if f.key=="cancel" then return true
    elseif f.key=="ok" then
      if save() then return true end
    elseif f.key=="graph" then return editCurve(f.line)
    else edit(not editing) end
  elseif editing and (act=="L" or act=="R") then
    adjust(fields[focus],act=="L" and -1 or 1)
    if watch then edit(true) end
  elseif act=="UP" or act=="DN" or act=="L" or act=="R" then
    edit(false)
    focus=(focus-1+((act=="UP" or act=="L") and -1 or 1))%#fields+1
  elseif watch then
    local id=watch()
    if id then adjust(fields[focus],0,id) end
  end
  draw()
end
return M
