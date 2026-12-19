-- SCRIPTS/DEVO/page_limits.lua
-- Devo channel settings. Pass through undisplayed native output fields.

local M = {}
local UI = nil

local chSel = 1     -- 1..16
local fieldSel = 1
local store=loadScript("/SCRIPTS/DEVO/mix_store.lua")()
local capture=loadScript("/SCRIPTS/DEVO/capture.lua")()
local positions,watch,draft=capture.positions()
local safeValue,warning=-100,nil

local FIELDS = {
  { key = "revert",     label = "Reverse",     kind = "bool" },
  { key = "offset",     label = "Subtrim (%)", kind = "tenth", min = -1000, max = 1000, step = 5   },
  { key = "min",        label = "Min Limit",  kind = "tenth", min = -1500, max = 0,    step = 10  },
  { key = "max",        label = "Max Limit",  kind = "tenth", min = 0,     max = 1500, step = 10  },
  { key = "safety", label = "Safety" },
  { key = "safeValue", label = "Safe Val" },
}

local function fmtField(out, f)
  if f.key=="safety" or f.key=="safeValue" then
    local index=store.baseCount(chSel-1)
    local line=model.getMix(chSel-1,index)
    if f.key=="safety" and draft then return capture.switchName(draft) end
    if f.key=="safety" then return line and capture.switchName(line.switch) or "None" end
    return tostring(line and line.weight or safeValue).."%"
  end
  local v = out[f.key] or 0
  if math.abs(v)>=2048 then return "Linked" end
  if f.kind == "bool" then return v == 1 and "Reversed" or "Normal" end
  return string.format("%.1f%%", v / 10.0)
end

local function adjustField(chIdx, f, delta, chosen)
  warning=nil
  if f.key=="safety" or f.key=="safeValue" then
    local index=store.baseCount(chIdx)
    local hold=model.getMix(chIdx,index)
    if f.key=="safeValue" then
      safeValue=UI.clamp((hold and hold.weight or safeValue)+delta,-125,125)
      if hold then
        local nextLine=store.copy(hold)
        nextLine.weight=safeValue
        warning=store.replace(chIdx,index,1,{nextLine})
      end
    else
      local max=getFieldInfo("max")
      if not max or #positions<2 then warning="No safety switch available" return end
      local current=hold and hold.switch or 0
      local sw=chosen
      if not sw then
        local preserved
        sw,preserved=capture.signedStep(positions,current,delta)
        if preserved then warning="Switch kept (not in list)" return end
      end
      local line=hold and store.copy(hold) or {name="Hold",source=max.id,weight=safeValue,
        offset=0,curveType=0,curveValue=0,multiplex=2}
      line.switch=sw
      warning=store.replace(chIdx,index,hold and 1 or 0,sw==0 and {} or {line})
    end
    return
  end
  local out = model.getOutput(chIdx)
  if not out or math.abs(out[f.key] or 0)>=2048 then return end
  if f.kind == "bool" then
    out[f.key] = (out[f.key] == 1) and 0 or 1
  else
    local v = (out[f.key] or 0) + (delta * f.step)
    out[f.key] = UI.clamp(v, f.min, f.max)
  end
  model.setOutput(chIdx, out)
end

local editing=false
function M.isEditing() return editing end

function M.openChannel(ch)
  safeValue,warning,editing=-100,nil,false
  chSel,fieldSel,watch,draft=ch,1,nil,nil
end

function M.init(uiRef)
  UI = uiRef
end

local function drawEdit()
  UI.clear()
  local out = model.getOutput(chSel - 1) or {}
  local title = "CH" .. chSel .. ((out.name and out.name ~= "") and (" (" .. out.name .. ")") or "")
  local val = getOutputValue and getOutputValue(chSel - 1) or getValue("ch" .. chSel)
  local live = math.floor(((val or 0) / 10.24) + 0.5)
  UI.drawHeader("Limits: " .. title, string.format("Live %+d%%", live))

  local startY, rowH, gap = 46, 36, 4
  for i = 1, #FIELDS do
    local y = startY + (i - 1) * (rowH + gap)
    local f = FIELDS[i]
    local sel = (i == fieldSel)
    UI.drawRow(y, rowH, f.label, fmtField(out, f), sel, sel and editing, true)
  end

  local hint=editing and "Wheel/UPDN: Change    ENT: Done" or "Wheel: Move    ENT: Edit    PAGE: Back"
  if watch then hint="Move switch or turn wheel    ENT: Done" end
  if draft then hint="ENT: Save    PAGE: Cancel" end
  UI.drawFooter(warning or hint)
end

local function edit(on)
  editing,watch,draft=on,nil,nil
  if on and FIELDS[fieldSel].key=="safety" then
    watch=capture.watch(positions,false)
  end
end

function M.run(act,t)
  local arrow=false
  if act=="TAP" then
    local row,action=UI.rowTap(t,46,40,36,#FIELDS)
    if not row then return drawEdit() end
    if row~=fieldSel then edit(false) end
    fieldSel,act=row,action
    arrow=act=="L" or act=="R"
  end
  if act then warning=nil end
  if act=="ENT" then
    if draft then
      adjustField(chSel-1,FIELDS[fieldSel],0,draft)
      if warning then return drawEdit() end
    end
    edit(not editing)
  elseif act=="EXT" then edit(false)
  elseif ((act=="L" or act=="R") and (editing or arrow)) or ((act=="UP" or act=="DN") and editing) then
    adjustField(chSel-1,FIELDS[fieldSel],(act=="L" or act=="UP") and -1 or 1)
    if watch then edit(true) end
  elseif act=="UP" or act=="DN" or act=="L" or act=="R" then
    edit(false)
    fieldSel=(fieldSel-1+((act=="UP" or act=="L") and -1 or 1))%#FIELDS+1
  elseif watch then
    local id=watch()
    if id then draft,warning=id,nil end
  end
  drawEdit()
end
return M
