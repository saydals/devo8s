-- SCRIPTS/DEVO/page_layout.lua
-- Main Page Config: Configure the 6 left boxes of Devo with live highlight preview
-- Only display selections and Quick Pages are stored outside EdgeTX.

local M = {}
local UI = nil

local focus,bank,editing = 4,1,false
local statusMsg = ""

-- Box sources match the Devo emulator firmware picker for CRSF
-- (src/pages/common/_main_config.c, src/telemetry/telem_crsf.c):
-- None, Timer 1-2, the visible CRSF telemetry sources (hidden ones such
-- as RSSI2, battery current/capacity and the VTX fields are skipped),
-- then CH1-16. Labels are the emulator picker names; ids are EdgeTX ids.
-- Gsta (GPS satellites) is added on top of the picker list.
local PRESETS = {
  { kind = "none",  id = 0,       label = "None"        },
  { kind = "timer", id = 1,       label = "Timer 1"     },
  { kind = "timer", id = 2,       label = "Timer 2"     },
  { kind = "telem", id = "1RSS",  label = "rxRSSI1"     },
  { kind = "telem", id = "RQly",  label = "rx Quality"  },
  { kind = "telem", id = "RSNR",  label = "rx SNR"      },
  { kind = "telem", id = "ANT",   label = "Antenna"     },
  { kind = "telem", id = "TPWR",  label = "Power"       },
  { kind = "telem", id = "TRSS",  label = "txRSSI"      },
  { kind = "telem", id = "TQly",  label = "tx Quality"  },
  { kind = "telem", id = "TSNR",  label = "tx SNR"      },
  { kind = "telem", id = "RxBt",  label = "Volt"        },
  { kind = "telem", id = "FM",    label = "Flight Mode" },
  { kind = "telem", id = "VSpd",  label = "Vario"       },
  { kind = "telem", id = "Alt",   label = "Altitude"    },
  { kind = "telem", id = "Sats",  label = "Gsta"        },
  { kind = "telem", id = "GSpd",  label = "Gspd"        },
  { kind = "telem", id = "ASpd",  label = "Air Speed"   },
  { kind = "telem", id = "Hspd",  label = "Main RPM"    },
  { kind = "telem", id = "Tmp1",  label = "TEMP1"       },
  { kind = "telem", id = "TSpd",  label = "Tail RPM"    },
}
for ch=1,16 do
  PRESETS[#PRESETS+1] = {kind="ch",id=ch,label="CH"..ch}
end

-- v4 saves stored indices into the previous list without Gsta.
local V4_PRESETS = {
  {kind="none",id=0},{kind="timer",id=1},{kind="timer",id=2},
  {kind="telem",id="1RSS"},{kind="telem",id="RQly"},{kind="telem",id="RSNR"},
  {kind="telem",id="ANT"},{kind="telem",id="TPWR"},{kind="telem",id="TRSS"},
  {kind="telem",id="TQly"},{kind="telem",id="TSNR"},{kind="telem",id="RxBt"},
  {kind="telem",id="FM"},{kind="telem",id="VSpd"},{kind="telem",id="Alt"},
  {kind="telem",id="ASpd"},{kind="telem",id="Hspd"},{kind="telem",id="Tmp1"},
  {kind="telem",id="TSpd"},
}
for ch=1,16 do V4_PRESETS[#V4_PRESETS+1]={kind="ch",id=ch} end

-- v5 saves stored indices before Gspd was added.
local V5_PRESETS = {
  {kind="none",id=0},{kind="timer",id=1},{kind="timer",id=2},
  {kind="telem",id="1RSS"},{kind="telem",id="RQly"},{kind="telem",id="RSNR"},
  {kind="telem",id="ANT"},{kind="telem",id="TPWR"},{kind="telem",id="TRSS"},
  {kind="telem",id="TQly"},{kind="telem",id="TSNR"},{kind="telem",id="RxBt"},
  {kind="telem",id="FM"},{kind="telem",id="VSpd"},{kind="telem",id="Alt"},
  {kind="telem",id="Sats"},{kind="telem",id="ASpd"},{kind="telem",id="Hspd"},
  {kind="telem",id="Tmp1"},{kind="telem",id="TSpd"},
}
for ch=1,16 do V5_PRESETS[#V5_PRESETS+1]={kind="ch",id=ch} end

-- v3 saves stored indices into the previous list below. Decode by
-- (kind,id) like the v2 list; dropped items fall back to the defaults.
local V3_PRESETS = {
  {kind="none",id=0},{kind="timer",id=1},{kind="timer",id=2},
  {kind="telem",id="RxBt"},{kind="telem",id="Tmp1"},{kind="telem",id="Tmp2"},
  {kind="telem",id="Tmp3"},{kind="telem",id="Tmp4"},
  {kind="telem",id="Hspd"},{kind="telem",id="TSpd"},
}
for ch=1,16 do V3_PRESETS[#V3_PRESETS+1]={kind="ch",id=ch} end

-- v2 saves stored preset indices into this older, wider list. Decode them by
-- (kind,id) so saved boxes keep their meaning; dropped items fall back to
-- the per-box default below.
local OLD_PRESETS = {}
for ch=1,6 do OLD_PRESETS[#OLD_PRESETS+1]={kind="ch",id=ch} end
for _,id in ipairs({"RQly","1RSS","TRSS","RxBt","Curr","Hspd"}) do
  OLD_PRESETS[#OLD_PRESETS+1]={kind="telem",id=id}
end
OLD_PRESETS[#OLD_PRESETS+1]={kind="timer",id=1}
OLD_PRESETS[#OLD_PRESETS+1]={kind="timer",id=2}
for ch=7,16 do OLD_PRESETS[#OLD_PRESETS+1]={kind="ch",id=ch} end
for _,id in ipairs({"Capa","TPWR","2RSS","FM","TRly","TSpd"}) do
  OLD_PRESETS[#OLD_PRESETS+1]={kind="telem",id=id}
end

local cfg = nil
local quickKeys={"UP","DN","L","R"}
local quickLabels={"MDL","RTN","Wheel L","Wheel R"}
local pages={"telemetry","main","setup","monitor","mixer","timers","inputs","trims","flight","layout","none"}
local labels={"Telemetry","Main menu","Model","Channels","Mixer","Timers","Inputs","Trims","Main Page","Main Page config","None"}

local config

local function findPresetIdx(box)
  if not box then return 1 end
  for i = 1, #PRESETS do
    if PRESETS[i].kind == box.kind and PRESETS[i].id == box.id then
      return i
    end
  end
  return 1
end

function M.read(telemetry)
  local path=telemetry.getModelCfgPath()
  local f=path and io.open(path,"r")
  local raw=""
  if f then raw=io.read(f,128) or "" io.close(f) end
  local values={}
  for v in string.gmatch(raw,"%d+") do values[#values+1]=tonumber(v) end
  local result={boxes={},bars={1,2,3,4}}
  -- Old saves also stored the old default. A version marker lets a user
  -- deliberately select 2,1,3,4 again without it being migrated twice.
  if not values[15] and values[7]==2 and values[8]==1 and values[9]==3 and values[10]==4 then
    values[7],values[8]=1,2
  end
  local defaults={22,23,24,25,2,12} -- CH1, CH2, CH3, CH4, Timer 1, Volt
  for i=1,6 do
    local box
    if values[15]==6 then
      box=PRESETS[values[i]]
    else
      local oldList=values[15]==5 and V5_PRESETS
        or (values[15]==4 and V4_PRESETS
        or (values[15]==3 and V3_PRESETS or OLD_PRESETS))
      local old=values[i] and oldList[values[i]]
      if old then
        for _,p in ipairs(PRESETS) do
          if p.kind==old.kind and p.id==old.id then box=p break end
        end
      end
    end
    local b=box or PRESETS[defaults[i]]
    local ci=values[15+i]
    local maxc=telemetry.colors and #telemetry.colors or 1
    result.boxes[i]={kind=b.kind,id=b.id,label=b.label,
      color=(ci and ci>=1 and ci<=maxc) and ci or 1}
  end
  for i=1,4 do
    local n=values[i+6]
    if n and n>=1 and n<=16 then result.bars[i]=n end
  end
  result.quick={}
  for i,key in ipairs(quickKeys) do result.quick[key]=pages[values[10+i]] or pages[i] end
  return result
end

local function saveCurrentCfg()
  local path=config.getModelCfgPath()
  local f=path and io.open(path,"w")
  if not f then statusMsg="Cannot save layout" return end
  local values={}
  for i=1,6 do values[i]=findPresetIdx(cfg.boxes[i]) end
  for i=1,4 do values[i+6]=cfg.bars[i] end
  for i,key in ipairs(quickKeys) do
    for j,id in ipairs(pages) do if id==cfg.quick[key] then values[i+10]=j end end
  end
  for i=1,6 do values[15+i]=cfg.boxes[i].color or 1 end
  values[15]=6
  io.write(f,table.concat(values,","))
  io.close(f)
  statusMsg="Saved"
end

local function cycleBox(idx, delta)
  local cur = findPresetIdx(cfg.boxes[idx])
  local nxt = cur + delta
  if nxt < 1 then nxt = #PRESETS end
  if nxt > #PRESETS then nxt = 1 end
  local p = PRESETS[nxt]
  cfg.boxes[idx] = { kind = p.kind, id = p.id, label = p.label, color = cfg.boxes[idx].color }
  statusMsg = ""
end

local function cycleColor(idx, delta)
  local maxc = config and config.colors and #config.colors or 1
  local cur = cfg.boxes[idx].color or 1
  cfg.boxes[idx].color = (cur - 1 + delta) % maxc + 1
  statusMsg = ""
end

function M.init(uiRef)
  UI = uiRef
  config = loadScript("/SCRIPTS/DEVO/telem.lua")()
  cfg = M.read(config)
  focus,bank,editing,statusMsg = 4,1,false,""
end

local function adjust(idx, delta)
  statusMsg = ""
  if bank == 1 then
    if focus % 2 == 1 then cycleColor(idx,delta) else cycleBox(idx,delta) end
  elseif bank==3 then
    local key=quickKeys[idx]
    for i,id in ipairs(pages) do
      if cfg.quick[key]==id then cfg.quick[key]=pages[(i-1+delta)%#pages+1] break end
    end
  else cfg.bars[idx] = ((cfg.bars[idx] or idx)-1+delta)%16+1 end
end

local function drawPage()
  local n = bank == 1 and 6 or 4
  local total = bank == 1 and 16 or 4 + n
  UI.clear()
  UI.drawHeader("Main Page")
  for i,name in ipairs({"Boxes","Bargraphs","Quick Page"}) do
    local x = 10+(i-1)*154
    UI.drawButton(x,46,152,32,name,focus==i,false)
    if i==bank then lcd.drawFilledRectangle(x+4,73,144,3,UI.C_ACCENT) end
  end
  local linked = config.getLinkStatus()
  for i=1,n do
    local y = 83+(i-1)*29
    local sel
    if bank == 1 then sel = (focus == 4+(i-1)*2) else sel = (focus == i + 3) end
    local colSel = bank == 1 and (focus == 5+(i-1)*2)
    local label,value,alert
    if bank == 1 then label,value,alert = config.readBox(cfg.boxes[i],linked)
    elseif bank==3 then
      value=quickLabels[i]
      for j,id in ipairs(pages) do if id==cfg.quick[quickKeys[i]] then label=labels[j] end end
    else
      label = "CH"..cfg.bars[i]
      value = config.readChannelPct(cfg.bars[i]).."%"
    end
    lcd.drawFilledRectangle(10,y,126,26,alert and UI.C_RED or UI.C_EDIT)
    lcd.drawText(73,y+13,value,CENTER+VCENTER+BOLD+(alert and WHITE or config.colorOf(bank == 1 and cfg.boxes[i].color or 1)))
    if bank == 1 then
      local active = colSel and editing
      lcd.drawFilledRectangle(160,y,100,26,active and WHITE or UI.C_PANEL)
      lcd.drawRectangle(160,y,100,26,colSel and UI.C_RED or UI.C_BORDER,colSel and 2 or 1)
      lcd.drawText(210,y+13,"Box"..i,CENTER+VCENTER+BOLD+config.colorOf(cfg.boxes[i].color))
    else
      lcd.drawText(160,y+13,({"Box ","Bar ","Page "})[bank]..i,VCENTER+WHITE)
    end
    UI.drawButton(267,y,34,26,"<")
    UI.drawButton(301,y,134,26,label,sel,sel and editing)
    UI.drawButton(435,y,34,26,">")
  end
  UI.drawButton(267,260,202,32,"Save",focus == total)
  lcd.drawText(10,276,statusMsg,VCENTER+SMLSIZE+UI.C_GREEN)
  UI.drawFooter(editing and "Wheel/UPDN: Change    ENT: Done" or "Wheel: Move    ENT: Edit / Select    PAGE: Back")
end

function M.run(act,t)
  local n = bank == 1 and 6 or 4
  local total = bank == 1 and 16 or 4 + n
  local arrow = false
  if act == "TAP" and t then
    if UI.hitTest(t,10,46,460,32) then
      bank = math.floor((t.x-10)/154)+1
      focus,editing = bank,false
      return drawPage()
    elseif UI.hitTest(t,267,260,202,32) then
      focus,editing = total,false
      saveCurrentCfg()
      return drawPage()
    else
      local handled=false
      if bank == 1 then
        for i=1,6 do
          if UI.hitTest(t,160,83+(i-1)*29,100,26) then
            local target=5+(i-1)*2
            if focus~=target then editing=false end
            focus,act,handled=target,"ENT",true
            break
          end
        end
      end
      if not handled then
        local row,action = UI.rowTap(t,83,29,26,n)
        if not row then return drawPage() end
        if focus ~= (bank == 1 and (4+(row-1)*2) or (row + 3)) then editing = false end
        focus,act = (bank == 1 and (4+(row-1)*2) or (row + 3)), action
        arrow = act == "L" or act == "R"
      end
    end
  end
  if act == "EXT" then
    if editing then editing = false else return "home" end
  elseif act == "ENT_LONG" then
    bank,focus,editing = bank%3+1,4,false
  elseif act == "ENT" then
    if focus <= 3 then
      bank,editing = focus,false
    elseif focus == total then
      editing = false
      saveCurrentCfg()
    else
      editing = not editing
    end
  elseif ((act == "L" or act == "R") and (editing or arrow))
      or ((act == "UP" or act == "DN") and editing) then
    local delta = (act == "L" or act == "UP") and -1 or 1
    if bank == 1 then
      local row = math.floor((focus-4)/2)+1
      if row >= 1 and row <= 6 then adjust(row,delta) end
    elseif focus >= 4 and focus <= 3 + n then
      adjust(focus - 3, delta)
    end
  elseif act == "UP" or act == "DN" or act == "L" or act == "R" then
    editing = false
    focus = (focus - 1 + ((act == "UP" or act == "L") and -1 or 1)) % total + 1
  end
  drawPage()
end

return M
