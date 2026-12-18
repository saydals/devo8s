-- EdgeTX insertMix has no success return. Verify each write, including switch
-- conditions, and restore the previous lines if a replacement fails.
local M = {}
local function insert(ch,index,line)
  local before = model.getMixesCount(ch)
  local ok = pcall(model.insertMix,ch,index,line)
  if model.getMixesCount(ch) ~= before+1 then return false end
  local actual = model.getMix(ch,index)
  if ok and actual then
    for k,v in pairs(line) do
      if actual[k] ~= v then ok = false break end
    end
    if ok then return true end
  end
  model.deleteMix(ch,index)
  return false
end

function M.replace(ch,index,remove,lines)
  local old = {}
  for i=1,remove do
    old[i] = model.getMix(ch,index+i-1)
    if not old[i] then return "Mix changed. Reopen channel." end
  end
  for i=1,remove do model.deleteMix(ch,index) end
  for i,line in ipairs(lines) do
    if not insert(ch,index+i-1,line) then
      for j=1,i-1 do model.deleteMix(ch,index) end
      for j,prior in ipairs(old) do
        if not insert(ch,index+j-1,prior) then return "Restore failed! Check native Mixes." end
      end
      return "Not saved. Check capacity and fields."
    end
  end
end

function M.copy(line)
  local result = {}
  for k,v in pairs(line) do result[k]=v end
  return result
end
-- Keep the channel safety override after all ordinary mixes.
function M.baseCount(ch)
  local n=model.getMixesCount(ch)
  if n>0 then
    local m=model.getMix(ch,n-1)
    local max=getFieldInfo("max")
    if max and m.name=="Hold" and m.source==max.id and m.multiplex==2
        and (m.switch or 0)~=0 then return n-1 end
  end
  return n
end
return M
