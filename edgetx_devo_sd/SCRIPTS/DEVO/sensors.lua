-- Shared, scrollable Devo telemetry list. Slot sources keep duplicate names
-- independent, including CRSF RPM instances and the two TPWR units.
local M={}
local units={[0]="","V","A","mA","kt","m/s","ft/s","km/h","mph","m","ft","C","F",
  "%","mAh","W","mW","dB","rpm","g","deg","rad","ml","oz","ml/m","Hz","ms","us",
  "km","dBm",[35]="h",[36]="min",[37]="s"}
-- Devo CRSF and GPS fields, in monitor order. Additional model sensors
-- (including DSM, FrSky and calculated values) are never filtered out.
local catalog={
  {"RX quality","RQly"},{"RX RSSI 1","1RSS"},{"RX RSSI 2","2RSS"},{"RX SNR","RSNR"},
  {"TX RSSI","TRSS"},{"TX quality","TQly","TRly"},{"TX SNR","TSNR"},{"TX power","TPWR"},
  {"Antenna","ANT"},{"RF mode","RFMD"},{"Battery","RxBt","VBat"},{"Current","Curr"},
  {"Capacity","Capa"},{"Remaining","Bat%"},{"Main RPM","Hspd","RPM1","RPM"},
  {"Tail RPM","TSpd","RPM2"},{"Temperature","Temp","Tmp1"},{"Flight mode","FM"},
  {"Altitude","Alt"},{"Vertical spd","VSpd"},{"Airspeed","ASpd"},{"Pitch","Ptch"},
  {"Roll","Roll"},{"Yaw","Yaw"},{"RX signal","RRSP"},{"RX power","RPWR"},
  {"TX signal","TRSP"},{"TX RF power","TPWR2"},{"TX rate","TFPS"},
  {"Ground speed","GSpd"},{"Satellites","Sats"},{"GPS altitude","GAlt"},
  {"Heading","Hdg"},{"GPS time","Date"},{"GPS","GPS"},
  {"RPM source","RPMsrc","RSrc"},{"Temp source","TmpSrc","TSrc"},{"VTX freq","VtxFreq","Freq"},
  {"VTX power","VtxPwr","VPwr"},{"VTX pit mode","VtxMode","PitM"},
  {"VTX source","VtxSrc","VSrc"},{"Pit control","PitCtl","PCtl"},{"Pit switch","PitSw","PSw"}
}
local function read(s)
  if not s.src then return nil end
  if getSourceValue then
    local v,current=getSourceValue(s.src)
    if current~=false then return v end
  else return getValue(s.src) end
end

local layoutMod
local function build(cellCounts,data)
  local byName,all,rows,missing={},{},{},{}
  local function add(s)
    local key=string.upper(s.name)
    if key=="TPWR" and s.unit==29 then key="TPWR2" end
    if key=="RPM" and s.instance==1 and s.id and s.id%256==12 then key="RPM2" end
    byName[key]=byName[key] or s
    all[#all+1]=s
  end
  if model.getSensor then
    for i=0,98 do
      local s=model.getSensor(i)
      if not s then break end
      if s.name and s.name~="" then
        local f=getFieldInfo("telem"..(i+1))
        s.src=f and f.id or s.name
        s.slot=i+1
        add(s)
      end
    end
  else
    for _,spec in ipairs(catalog) do
      for i=2,#spec do
        local f=getFieldInfo(spec[i])
        if f then add({name=spec[i],src=f.id,unit=f.unit,prec=f.prec}) end
      end
    end
  end
  local function append(list,label,s,part)
    list[#list+1]={label=label,s=s,part=part}
  end
  local function expand(label,s)
    local list=s and rows or missing
    if s then s.used=true end
    if label=="GPS" or (s and s.unit==(UNIT_GPS or 40)) then
      append(list,label.." lat",s,"lat")
      append(list,label.." lon",s,"lon")
    elseif s and s.unit==(UNIT_CELLS or 38) then
      local cells=read(s)
      local n=type(cells)=="table" and #cells or 0
      if s.slot then
        if n>0 then cellCounts[s.slot]=n else n=cellCounts[s.slot] or 0 end
      end
      append(list,label.." sum",s,"sum")
      append(list,label.." min",s,"min")
      for i=1,n do append(list,label.." "..i,s,i) end
    else
      append(list,label,s)
      if s and s.unit==(UNIT_DATETIME or 39) then append(list,label=="GPS time" and "GPS date" or label.." date",s,"date") end
    end
  end
  -- Sensors shown on the Devo main screen come first: layout-configured
  -- boxes in configured order, then the always-shown link fields.
  local usedOrder={}
  local function markUsed(id)
    if not id then return end
    local k=string.upper(id)
    for _,u in ipairs(usedOrder) do if u==k then return end end
    usedOrder[#usedOrder+1]=k
  end
  if data and data.getModelCfgPath then
    local ok,cfg=pcall(function()
      layoutMod=layoutMod or loadScript("/SCRIPTS/DEVO/page_layout.lua")()
      return layoutMod.read(data)
    end)
    if ok and cfg then
      for _,box in ipairs(cfg.boxes or {}) do
        if box.kind=="telem" then markUsed(box.id) end
      end
    end
  end
  markUsed("RQly")
  markUsed("1RSS")
  local function usedIndex(spec,sensor)
    for i,u in ipairs(usedOrder) do
      if sensor and string.upper(sensor.name or "")==u then return i end
      for j=2,#spec do if string.upper(spec[j])==u then return i end end
    end
  end
  local found,missingSpecs={},{}
  for order,spec in ipairs(catalog) do
    local sensor
    for i=2,#spec do
      sensor=byName[string.upper(spec[i])]
      if sensor then break end
    end
    local used=usedIndex(spec,sensor)
    -- CRSF embeds the source byte in the sensor ID for RPM and temperature.
    if not sensor and (spec[2]=="RPMsrc" or spec[2]=="TmpSrc") then
      local rpm=spec[2]=="RPMsrc"
      local parent=rpm and (byName.RPM or byName.RPM1 or byName.HSPD) or byName.TEMP
      if parent and parent.id and parent.id%256==(rpm and 12 or 13) then
        found[#found+1]={spec=spec,parent=parent,used=used,order=order}
      else missingSpecs[#missingSpecs+1]=spec end
    elseif sensor then
      found[#found+1]={spec=spec,sensor=sensor,used=used,order=order}
    else
      missingSpecs[#missingSpecs+1]=spec
    end
  end
  table.sort(found,function(a,b)
    local ua,ub=a.used or 999,b.used or 999
    if ua~=ub then return ua<ub end
    return a.order<b.order
  end)
  for _,e in ipairs(found) do
    if e.parent then append(rows,e.spec[1],e.parent,"source") else expand(e.spec[1],e.sensor) end
  end
  for _,s in ipairs(all) do
    if not s.used then expand(s.name..(s.slot and " #"..s.slot or ""),s) end
  end
  for _,spec in ipairs(missingSpecs) do expand(spec[1],nil) end
  -- Keep unregistered fields at the end, separate from real zero readings.
  for _,r in ipairs(missing) do rows[#rows+1]=r end
  return rows,byName.RQLY~=nil or byName["1RSS"]~=nil
end

-- VTX telemetry (0x10) is forwarded to Lua by EdgeTX. Only poll in the
-- monitor, with a fixed budget per frame. Never send configuration frames.
local function pollVtx(last)
  if not crossfireTelemetryPop then return end
  for i=1,4 do
    local cmd,b=crossfireTelemetryPop()
    if not cmd then break end
    if cmd==16 and type(b)=="table" and #b>=5 then
      local flags=b[5]
      local freq=b[3]*256+b[4]
      last={time=getTime(),["VTX source"]=b[1]~=255 and tostring(b[1]) or nil,
        ["VTX power"]=b[2]~=255 and (b[2].." dBm") or nil,
        ["VTX freq"]=freq~=65535 and (freq.." MHz") or nil}
      if flags~=255 then
        last["VTX pit mode"]=flags%2==1 and "On" or "Off"
        last["Pit control"]=({"Off","On","SW","FS"})[1+math.floor(flags/2)%4]
        last["Pit switch"]=tostring(math.floor(flags/8)%16)
      end
    end
  end
  if last and getTime()-last.time<300 then return last end
end

local function format(r,linked,vtx)
  if not linked then return "--" end
  if not r.s then return vtx and vtx[r.label] or "--" end
  local v=read(r.s)
  if type(v)=="table" then
    if r.part=="lat" or r.part=="lon" then
      return v[r.part] and string.format("%.6f",v[r.part]) or "--"
    elseif r.part=="date" and v.year then
      return string.format("%04d-%02d-%02d",v.year,v.mon,v.day)
    elseif v.hour then return string.format("%02d:%02d:%02d",v.hour,v.min,v.sec)
    elseif #v>0 then
      local value=v[r.part]
      if r.part=="sum" or r.part=="min" then
        value=r.part=="sum" and 0 or v[1]
        for _,cell in ipairs(v) do value=r.part=="sum" and value+cell or math.min(value,cell) end
      end
      if value then return string.format("%.2f V",value) end
    end
    return "--"
  end
  if r.part=="source" and type(v)=="number" then return tostring(math.floor(r.s.id/256)) end
  if r.part then return "--" end
  if type(v)=="string" and v~="" then return v end
  if type(v)~="number" then return "--" end
  local unit=units[r.s.unit] or ""
  local prec=math.min(3,math.max(0,r.s.prec or 1))
  return string.format("%."..prec.."f",v)..(unit~="" and " "..unit or "")
end

function M.new(ui,data,combined)
  local cellCounts,vtx={}
  local rows,crsf=build(cellCounts,data)
  local columns=combined and 1 or 2
  local left=combined and 240 or 6
  local width=math.floor((462-left)/columns)
  local top,count=0,8
  local nextScan=getTime()+200
  return function(act,t)
    if getTime()>=nextScan then
      rows,crsf=build(cellCounts,data)
      nextScan=getTime()+200
    end
    local total=math.ceil(#rows/columns)
    local limit=math.max(0,total-count)
    if act=="R" then top=top+3
    elseif act=="L" then top=top-3
    elseif act=="DN" then top=top+1
    elseif act=="UP" then top=top-1
    elseif act=="TAP" and t and t.x>=left and t.y>=44 and t.y<292 then
      top=top+(t.y<168 and -count or count)
    end
    top=ui.clamp(top,0,limit)
    local linked=data.getLinkStatus()
    if crsf then vtx=pollVtx(vtx) end
    if not linked then vtx=nil end
    for i=0,count*columns-1 do
      local r=rows[top*columns+i+1]
      if not r then break end
      local x=left+i%columns*width
      local y=44+math.floor(i/columns)*31
      local value=format(r,linked,vtx)
      local font=lcd.sizeText(value,BOLD)>width-109 and SMLSIZE or BOLD
      while #value>0 and lcd.sizeText(value,font)>width-72 do value=string.sub(value,1,-2) end
      local avail=width-16-lcd.sizeText(value,font)
      local label=r.label
      while #label>0 and lcd.sizeText(label,SMLSIZE)>avail do label=string.sub(label,1,-2) end
      lcd.drawFilledRectangle(x,y,width-3,29,ui.C_FOOTER)
      lcd.drawText(x+4,y+14,label,VCENTER+SMLSIZE+ui.C_MUTED)
      lcd.drawText(x+width-8,y+14,value,RIGHT+VCENTER+font+(value=="--" and ui.C_MUTED or ui.C_TEXT))
    end
    local h=math.max(12,math.floor(246*count/total))
    lcd.drawFilledRectangle(465,44,9,246,ui.C_FOOTER)
    lcd.drawFilledRectangle(465,44+math.floor((246-h)*top/math.max(1,limit)),9,h,ui.C_ACCENT)
    local range=(top*columns+1).."-"..math.min(#rows,(top+count)*columns).."/"..#rows
    ui.drawFooter((linked and "" or "NO LINK   ").."Wheel: Scroll   "..(combined and "Confirm: CH   " or "")..range)
  end
end
return M
