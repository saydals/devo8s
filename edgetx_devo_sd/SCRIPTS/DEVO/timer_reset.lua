-- EdgeTX CFN_PARAM is all.val (Lua "value"). Timer targets are zero-based.
local M={}
local function empty(f)
  for _,v in pairs(f) do
    if v~=0 and v~="" and v~=false then return false end
  end
  return true
end

function M.find(timer,reserved)
  if not (FUNC_RESET and model.getCustomFunction and model.setCustomFunction) then
    return nil,nil,"Reset unavailable"
  end
  local found,free
  local i=0
  while i<64 do
    local f=model.getCustomFunction(i)
    if not f then break end
    if f.func==FUNC_RESET and f.value==timer and f.switch~=0 then
      if found or f.active~=1 then return nil,nil,"Check resets in EdgeTX" end
      found=i
    elseif not free and not (reserved and reserved[i]) and empty(f) then free=i end
    i=i+1
  end
  if found then return model.getCustomFunction(found).switch,found end
  if not free then return 0,nil,"No free reset slot" end
  return 0,free
end

function M.write(timer,sw,remember)
  local current,slot,err=M.find(timer)
  if current==sw then return end
  if err then return err end
  local old=model.getCustomFunction(slot)
  local function undo()
    model.setCustomFunction(slot,old)
    local check=model.getCustomFunction(slot)
    for k,v in pairs(old) do if check[k]~=v then return false end end
    return true
  end
  if remember then remember(undo) end
  local ok=pcall(model.setCustomFunction,slot,sw==0 and {} or
    {switch=sw,func=FUNC_RESET,value=timer,active=1})
  local f=model.getCustomFunction(slot)
  if ok and f and ((sw==0 and empty(f)) or
      (f.switch==sw and f.func==FUNC_RESET and f.value==timer and f.active==1)) then return end
  if not remember and not undo() then return "Check reset in EdgeTX" end
  return "Reset write failed"
end
return M
