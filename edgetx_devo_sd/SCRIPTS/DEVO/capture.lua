-- Watch the focused field continuously. Held inputs must not overwrite
-- later changes on other controls.
local M={}
local movementThreshold=220
function M.positions(last)
  local list={{id=0,name="None"}}
  if switches then
    for id,name in switches(1,last or 36) do
      local group=math.floor((id-1)/3)+1
      local key=group<=6 and ("s"..string.char(96+group)) or ("sw"..(group-6))
      local src=id%3==1 and getSwitchInfo and getFieldInfo(key)
      local info=src and getSwitchInfo(src.id)
      -- SF is momentary on the T15 Pro when switch metadata is unavailable.
      local momentary=(info and info.type==1) or (not info and group==6)
      list[#list+1]={id=id,name=name,release=momentary and id%3==1}
    end
  end
  return list
end

function M.step(list,id,d)
  for i,v in ipairs(list) do
    if v.id==id then return list[(i-1+d)%#list+1].id end
  end
  return 0
end

-- The mixer wheel traverses each pair in order: AIL, !AIL, ELE, !ELE.
-- The physical capture list itself contains only positive IDs.
function M.signedStep(list,id,d)
  if id~=0 and ((d>0 and id>0) or (d<0 and id<0)) then return -id end
  local nextId=M.step(list,math.abs(id),d)
  return d<0 and -nextId or nextId
end

function M.switchName(id)
  if not id or id==0 then return "None" end
  local name=getSwitchName and getSwitchName(math.abs(id))
  return (id<0 and "!" or "")..(name or tostring(math.abs(id)))
end

-- Detect one gesture per excursion of a centering stick. For throttle
-- and pots a change of direction or a pause starts the next gesture.
local function watchSources(list)
  local axes={}
  for _,v in ipairs(list) do
    if v.physical then
      local base=getValue(v.id)
      if type(base)=="number" then
        local stick=v.name=="AIL" or v.name=="ELE" or v.name=="RUD"
        local axis=stick or v.name=="THR" or v.name=="S1" or v.name=="S2"
        axes[v.id]={base=base,last=base,stick=stick,axis=axis,
          spring=v.momentary,rest=base}
      end
    end
  end
  return function()
    local best,delta=nil,movementThreshold
    local now=getTime()
    for id,a in pairs(axes) do
      local value=getValue(id)
      if type(value)=="number" then
        local change=value-a.base
        local magnitude=math.abs(change)
        local fire=false
        if a.stick then
          if math.abs(value)<100 then a.base,a.direction=value,nil
          elseif magnitude>movementThreshold and math.abs(value)>movementThreshold then
            local dir=value>0 and 1 or -1
            fire=dir~=a.direction
            a.direction,a.base=dir,value
          end
        elseif a.axis then
          if math.abs(value-a.last)>12 then
            if a.time and now-a.time>=30 then a.direction=nil end
            a.last,a.time=value,now
          end
          if magnitude>movementThreshold then
            local dir=change>0 and 1 or -1
            fire=dir~=a.direction
            a.direction,a.base=dir,value
          end
        elseif magnitude>movementThreshold then
          a.base=value
          if a.spring then fire=value~=a.rest
          elseif math.abs(value)<100 then a.middle=now
          else fire,a.middle=true,nil end
        elseif a.middle and now-a.middle>=12 then
          a.middle,fire,magnitude=nil,true,1024
        end
        if fire and magnitude>delta then best,delta=id,magnitude end
      end
    end
    return best
  end
end

local function active(id)
  local v=getSwitchValue(id)
  return v==true or v==1
end

function M.watch(list,analog,selected)
  if analog then return watchSources(list) end
  local initial={}
  for _,v in ipairs(list) do
    if v.id~=0 and not v.release and getSwitchValue then initial[v.id]=active(v.id) end
  end
  local middle,since
  return function()
    local best
    for id,base in pairs(initial) do
      local on=active(id)
      initial[id]=on
      if on and not base then
        if id%3==2 then middle,since=id,getTime()
        else best=id end
      end
    end
    -- Ignore the middle contact when crossing a three-position switch.
    if middle then
      if best or not initial[middle] then middle=nil
      elseif getTime()-since>=12 then best,middle=middle,nil end
    end
    if best and selected then
      -- Returning to the assigned position toggles its condition. Moving
      -- another switch starts a fresh assignment for that switch.
      if math.abs(selected)==best then selected=-selected return selected end
      if selected==0 or math.floor((math.abs(selected)-1)/3)~=math.floor((best-1)/3) then
        selected=best
      end
    end
    return best
  end
end
return M
