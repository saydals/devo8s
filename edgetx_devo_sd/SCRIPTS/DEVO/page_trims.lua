-- SCRIPTS/DEVO/page_trims.lua
-- Per-channel trim assignment. Use/kind are written to the channel Input
-- line trimSource (-1 off, 1..4 specific trim slot); reverse direction is
-- Devo-side state kept in DEVO_CFG because EdgeTX has no trim-reverse field.

local M = {}
local ui
local capture = loadScript("/SCRIPTS/DEVO/capture.lua")()
local SLOT_NAMES = {"RUD", "ELE", "THR", "AIL"}
local STICK_FIELDS = {"rud", "ele", "thr", "ail"}
local selCh, col, editing, draftKind, warning, top, watch
local reverseFlags, lastKinds = {}, {}
local watchList, slotBySwitch = {}, {}

local function defaultSlot(ch) -- 1..16 -> 1..4
  return (ch - 1) % 4 + 1
end

local function cfgPath()
  local info = model.getInfo()
  local key = info.filename
  if not key or key == "" then key = info.name end
  if not key or key == "" then return nil end
  return "/DEVO_CFG/trims_" .. string.gsub(key, "[^%w_%-]", "_") .. ".txt"
end

local function loadCfg()
  reverseFlags, lastKinds = {}, {}
  for ch = 1, 16 do
    reverseFlags[ch] = false
    lastKinds[ch] = defaultSlot(ch)
  end
  local path = cfgPath()
  local f = path and io.open(path, "r")
  if not f then return end
  local raw = io.read(f, 256) or ""
  io.close(f)
  local values = {}
  for v in string.gmatch(raw, "%d+") do values[#values + 1] = tonumber(v) end
  for ch = 1, 16 do
    reverseFlags[ch] = values[ch] == 1
    local k = values[16 + ch]
    if k and k >= 1 and k <= 4 then lastKinds[ch] = k end
  end
end

local function saveCfg()
  local path = cfgPath()
  local f = path and io.open(path, "w")
  if not f then return false end
  local values = {}
  for ch = 1, 16 do values[#values + 1] = reverseFlags[ch] and 1 or 0 end
  for ch = 1, 16 do values[#values + 1] = lastKinds[ch] end
  io.write(f, table.concat(values, ","))
  io.close(f)
  return true
end

local function slotOfName(name)
  local lower = string.lower(name or "")
  if string.find(lower, "rud", 1, true) then return 1 end
  if string.find(lower, "ele", 1, true) then return 2 end
  if string.find(lower, "thr", 1, true) then return 3 end
  if string.find(lower, "ail", 1, true) then return 4 end
end

local function buildTrimWatch()
  watchList, slotBySwitch = {}, {}
  local function add(id, slot)
    if id and slot and not slotBySwitch[id] then
      slotBySwitch[id] = slot
      watchList[#watchList + 1] = { id = id }
    end
  end
  for _, p in ipairs(capture.positions()) do
    add(p.id, slotOfName(p.name))
  end
  if getSwitchIndex then
    local candidates = {
      {1, "TrimRudLeft"}, {1, "TrimRudRight"},
      {2, "TrimEleUp"}, {2, "TrimEleDown"},
      {3, "TrimThrUp"}, {3, "TrimThrDown"},
      {4, "TrimAilLeft"}, {4, "TrimAilRight"},
    }
    for _, c in ipairs(candidates) do add(getSwitchIndex(c[2]), c[1]) end
  end
end

local function copyLine(line)
  local o = {}
  for k, v in pairs(line) do o[k] = v end
  return o
end

local function inputLine(chIdx)
  if (model.getInputsCount(chIdx) or 0) < 1 then return nil end
  return model.getInput(chIdx, 0)
end

local function autoSlot(source, chIdx)
  if source then
    for i, name in ipairs(STICK_FIELDS) do
      local info = getFieldInfo(name)
      if info and math.abs(source) == info.id then return i end
    end
  end
  return defaultSlot(chIdx + 1)
end

local function channelState(chIdx)
  local ch = chIdx + 1
  local line = inputLine(chIdx)
  if not line then
    return { use = false, kind = lastKinds[ch], hasInput = false }
  end
  local ts = line.trimSource
  if ts == nil then ts = 0 end
  if ts == -1 then
    return { use = false, kind = lastKinds[ch], hasInput = true }
  elseif ts == 0 then
    return { use = true, kind = autoSlot(line.source, chIdx), hasInput = true, auto = true }
  end
  return { use = true, kind = ts, hasInput = true }
end

local function templateLine()
  for chIdx = 0, 15 do
    local line = inputLine(chIdx)
    if line then return copyLine(line) end
  end
  return { weight = 100, offset = 0, switch = 0, curveType = 0, curveValue = 0, side = 0, flightModes = 0 }
end

local function createSource(chIdx)
  if model.getMixesCount(chIdx) > 0 then
    local src = model.getMix(chIdx, 0).source
    local own = getFieldInfo("ch" .. (chIdx + 1))
    if src and not (own and math.abs(src) == own.id) then return src end
  end
  local info = getFieldInfo(STICK_FIELDS[(chIdx % 4) + 1])
  return info and info.id
end

-- luaVal: EdgeTX Input trimSource (-1 off, 1..4 specific slot). Returns true on verified write.
local function applyTrimSource(chIdx, luaVal)
  local old = inputLine(chIdx)
  if old then
    local line = copyLine(old)
    line.trimSource = luaVal
    model.deleteInput(chIdx, 0)
    model.insertInput(chIdx, 0, line)
    local check = inputLine(chIdx)
    if check and check.trimSource == luaVal then return true end
    model.deleteInput(chIdx, 0)
    model.insertInput(chIdx, 0, old)
    warning = "Trim save failed"
    return false
  end
  local src = createSource(chIdx)
  if not src then warning = "No input source" return false end
  local line = templateLine()
  line.source, line.trimSource, line.name = src, luaVal, ""
  model.insertInput(chIdx, 0, line)
  local check = inputLine(chIdx)
  if check and check.trimSource == luaVal and check.source == src then return true end
  model.deleteInput(chIdx, 0)
  warning = "Trim save failed"
  return false
end

local function setKind(slot)
  local chIdx = selCh - 1
  lastKinds[selCh] = slot
  if not saveCfg() then warning = "Cannot save trim cfg" end
  applyTrimSource(chIdx, slot)
end

local function toggleUse()
  local chIdx = selCh - 1
  local st = channelState(chIdx)
  if st.use then
    if st.kind >= 1 and st.kind <= 4 then
      lastKinds[selCh] = st.kind
      if not saveCfg() then warning = "Cannot save trim cfg" return end
    end
    applyTrimSource(chIdx, -1)
  else
    applyTrimSource(chIdx, lastKinds[selCh])
  end
end

local function stepKind(d)
  local st = channelState(selCh - 1)
  if not st.use then
    setKind(((lastKinds[selCh] - 1 + d) % 4) + 1)
    return
  end
  if st.kind < 1 or st.kind > 4 then
    warning = "Kind kept (not in list)"
    return
  end
  setKind(((st.kind - 1 + d) % 4) + 1)
end

local function toggleReverse()
  reverseFlags[selCh] = not reverseFlags[selCh]
  if not saveCfg() then
    reverseFlags[selCh] = not reverseFlags[selCh]
    warning = "Cannot save trim cfg"
  end
end

local function startKindEdit()
  local st = channelState(selCh - 1)
  if not st.use then toggleUse() end
  editing, draftKind = true, nil
  watch = #watchList > 0 and capture.watch(watchList, false) or nil
end

local function kindLabel(kind)
  if kind >= 1 and kind <= 4 then return SLOT_NAMES[kind] end
  return "T" .. kind
end

local ROW_X = { use = 70, kind = 154, rev = 314 }
local ROW_W = { use = 74, kind = 150, rev = 100 }

local function drawPage()
  ui.clear()
  ui.drawHeader("Trims")
  if selCh < top then top = selCh end
  if selCh >= top + 6 then top = selCh - 5 end
  for i = 0, 5 do
    local ch = top + i
    local chIdx = ch - 1
    local y = 46 + i * 40
    local st = channelState(chIdx)
    local sel = ch == selCh
    lcd.drawText(10, y + 18, ch .. "CH", VCENTER + (sel and BOLD or 0) + WHITE)
    ui.drawButton(ROW_X.use, y, ROW_W.use, 36, st.use and "USE" or "NONE", sel and col == 1)
    if st.use then
      local shown = (sel and col == 2 and editing and draftKind) or st.kind
      ui.drawButton(ROW_X.kind, y, 34, 36, "<")
      ui.drawButton(ROW_X.kind + 34, y, ROW_W.kind - 68, 36, kindLabel(shown), sel and col == 2, sel and col == 2 and editing)
      ui.drawButton(ROW_X.kind + ROW_W.kind - 34, y, 34, 36, ">")
      if st.kind >= 1 and st.kind <= 4 then
        local v = getValue("trim-" .. string.lower(SLOT_NAMES[st.kind])) or 0
        lcd.drawText(414, y + 18, string.format("%+d%%", math.floor(v / 10.24 + 0.5)), VCENTER + SMLSIZE + ui.C_MUTED)
      end
    else
      ui.drawButton(ROW_X.kind, y, ROW_W.kind, 36, "-", sel and col == 2)
    end
    ui.drawButton(ROW_X.rev, y, ROW_W.rev, 36, reverseFlags[ch] and "Reverse" or "Normal", sel and col == 3)
  end
  local hint = editing and (watch and "Trim key or wheel/UPDN    ENT: Done" or "Wheel/UPDN: Change    ENT: Done")
    or "Wheel: Move    ENT: Select    PAGE: Back"
  ui.drawFooter(warning or hint)
end

function M.init(shared)
  ui = shared
  selCh, col, editing, draftKind, warning, top, watch = 1, 1, false, nil, nil, 1, nil
  buildTrimWatch()
  loadCfg()
end

function M.run(act, t)
  if act == "TAP" and t then
    local handled = false
    for i = 0, 5 do
      local ch = top + i
      local y = 46 + i * 40
      if ui.hitTest(t, ROW_X.use, y, ROW_W.use, 36) then
        selCh, col, editing, draftKind, watch = ch, 1, false, nil, nil
        toggleUse()
        handled = true
      elseif ui.hitTest(t, ROW_X.rev, y, ROW_W.rev, 36) then
        selCh, col, editing, draftKind, watch = ch, 3, false, nil, nil
        toggleReverse()
        handled = true
      elseif ui.hitTest(t, ROW_X.kind, y, ROW_W.kind, 36) then
        local wasSel = selCh == ch
        selCh, col = ch, 2
        if t.x < ROW_X.kind + 34 then
          stepKind(-1)
        elseif t.x >= ROW_X.kind + ROW_W.kind - 34 then
          stepKind(1)
        elseif editing and wasSel then
          if draftKind then setKind(draftKind) end
          editing, draftKind, watch = false, nil, nil
        else
          editing, draftKind = false, nil
          startKindEdit()
        end
        handled = true
      elseif ui.hitTest(t, 10, y, ROW_W.rev + ROW_W.kind + ROW_W.use + 90, 36) then
        selCh, editing, draftKind, watch = ch, false, nil, nil
        handled = true
      end
      if handled then break end
    end
  elseif act then
    warning = nil
  end
  if not (act == "TAP") then
    if act == "EXT" then
      if editing then editing, draftKind, watch = false, nil, nil else return "home" end
    elseif act == "ENT" then
      if col == 1 then
        toggleUse()
      elseif col == 2 then
        if editing then
          if draftKind then setKind(draftKind) end
          editing, draftKind, watch = false, nil, nil
        else
          startKindEdit()
        end
      else
        toggleReverse()
      end
    elseif act == "L" or act == "R" then
      local d = act == "R" and 1 or -1
      if editing and col == 2 then
        stepKind(d)
      else
        col = (col - 1 + d) % 3 + 1
      end
    elseif act == "UP" or act == "DN" then
      if editing and col == 2 then
        stepKind(act == "DN" and 1 or -1)
      else
        editing, draftKind, watch = false, nil, nil
        selCh = (selCh - 1 + (act == "DN" and 1 or -1)) % 16 + 1
      end
    elseif watch then
      local id = watch()
      local slot = id and slotBySwitch[id]
      if slot then draftKind = slot end
    end
  end
  drawPage()
end

return M
