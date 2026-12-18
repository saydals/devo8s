-- SCRIPTS/DEVO/page_layout.lua
-- Main Page Config: Configure the 6 left boxes of Devo with live highlight preview
-- Only display selections and Quick Pages are stored outside EdgeTX.

local M = {}
local UI = nil

local boxSel,bank = 1,1
local statusMsg = ""

local PRESETS = {
  { kind = "ch",    id = 1,      label = "CH1"  },
  { kind = "ch",    id = 2,      label = "CH2"  },
  { kind = "ch",    id = 3,      label = "CH3"  },
  { kind = "ch",    id = 4,      label = "CH4"  },
  { kind = "ch",    id = 5,      label = "CH5" },
  { kind = "ch",    id = 6,      label = "CH6" },
  { kind = "telem", id = "RQly", label = "LQ %"     },
  { kind = "telem", id = "1RSS", label = "RxRSSI"   },
  { kind = "telem", id = "TRSS", label = "TxRSSI"   },
  { kind = "telem", id = "RxBt", label = "RxBt V"   },
  { kind = "telem", id = "Curr", label = "Curr A"   },
  { kind = "telem", id = "Hspd", label = "Head RPM" },
  { kind = "timer", id = 1,      label = "Timer 1"  },
  { kind = "timer", id = 2,      label = "Timer 2"  },
}

local cfg = nil
local quickKeys={"UP","DN","L","R"}
local quickLabels={"MDL","RTN","Wheel L","Wheel R"}
local pages={"telemetry","model","setup","monitor","mixer","timers","inputs","trims","tx"}
local labels={"Telemetry","Model menu","Model setup","Channels","Mixer","Timers","Inputs","Trims","Tx menu"}

local config
for ch=7,16 do
  PRESETS[#PRESETS+1] = {kind="ch",id=ch,label="CH"..ch}
end
for _,id in ipairs({"Capa","TPWR","2RSS","FM","TRly","TSpd"}) do
  PRESETS[#PRESETS+1] = {kind="telem",id=id,label=id}
end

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
  local defaults={1,2,3,4,7,10}
  for i=1,6 do result.boxes[i]=PRESETS[values[i]] or PRESETS[defaults[i]] end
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
  values[15]=2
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
  cfg.boxes[idx] = { kind = p.kind, id = p.id, label = p.label }
  statusMsg = ""
end

function M.init(uiRef)
  UI = uiRef
  config = loadScript("/SCRIPTS/DEVO/telem.lua")()
  cfg = M.read(config)
  boxSel,bank,statusMsg = 1,1,""
end

local function adjust(delta)
  statusMsg = ""
  if bank == 1 then cycleBox(boxSel,delta)
  elseif bank==3 then
    local key=quickKeys[boxSel]
    for i,id in ipairs(pages) do
      if cfg.quick[key]==id then cfg.quick[key]=pages[(i-1+delta)%#pages+1] break end
    end
  else cfg.bars[boxSel] = ((cfg.bars[boxSel] or boxSel)-1+delta)%16+1 end
end

local function drawPage()
  UI.clear()
  UI.drawHeader("Main Page Config")
  for i,name in ipairs({"Boxes","Bargraphs","Quick Page"}) do
    UI.drawButton(10+(i-1)*154,46,152,32,name,i==bank)
  end
  local linked = config.getLinkStatus()
  for i=1,(bank == 1 and 6 or 4) do
    local y = 83+(i-1)*29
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
    lcd.drawText(73,y+13,value,CENTER+VCENTER+BOLD+(alert and WHITE or BLACK))
    if i == boxSel then lcd.drawRectangle(9,y-1,128,28,UI.C_YELLOW,2) end
    lcd.drawText(160,y+13,({"Box ","Bar ","Page "})[bank]..i,VCENTER+WHITE)
    UI.drawButton(267,y,34,26,"<")
    UI.drawButton(301,y,134,26,label,i == boxSel)
    UI.drawButton(435,y,34,26,">")
  end
  UI.drawButton(267,260,202,32,"Save",boxSel == 7)
  lcd.drawText(10,276,statusMsg,VCENTER+SMLSIZE+UI.C_GREEN)
  UI.drawFooter("MDL/RTN Select     Wheel Change     PAGE Back")
end

function M.run(act,t)
  local n = bank == 1 and 6 or 4
  if act == "EXT" then return "home"
  elseif act == "UP" then boxSel = boxSel == 7 and n or (boxSel == 1 and 7 or boxSel-1)
  elseif act == "DN" then boxSel = boxSel == n and 7 or (boxSel == 7 and 1 or boxSel+1)
  elseif act == "ENT" and boxSel == 7 then saveCurrentCfg()
  elseif act == "ENT_LONG" then bank,boxSel = bank%3+1,1
  elseif (act == "L" or act == "R" or act == "ENT") and boxSel ~= 7 then
    adjust(act == "L" and -1 or 1)
  elseif act == "TAP" and t then
    if UI.hitTest(t,10,46,460,32) then bank,boxSel = math.floor((t.x-10)/154)+1,1
    elseif UI.hitTest(t,267,260,202,32) then boxSel = 7 saveCurrentCfg()
    else
      local row,action = UI.rowTap(t,83,29,26,n)
      if row then
        boxSel = row
        if action ~= "ENT" then adjust(action == "L" and -1 or 1) end
      end
    end
  end
  drawPage()
end

return M
