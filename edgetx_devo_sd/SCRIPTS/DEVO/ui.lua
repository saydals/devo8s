-- SCRIPTS/DEVO/ui.lua
-- Shared UI helpers and Jumper T15 Pro -> Devo 8S button abstraction layer
--
-- Button Mapping (Devo 8S -> Jumper T15 Pro):
--   R / L  -> Scroll Wheel (EVT_ROT_RIGHT / EVT_ROT_LEFT)
--   ENT    -> Confirm      (EVT_ENTER_BREAK)
--   UP     -> MDL          (EVT_MODEL_BREAK / EVT_MODEL_REPT)
--   DN     -> RTN          (EVT_EXIT_BREAK)
--   EXT    -> PAGE         (EVT_PAGEDN_BREAK / EVT_PAGE_BREAK)
--   TELE   -> Channel & Telemetry Monitor quick toggle (EVT_TELEM_BREAK)
--   SYS    -> Transmitter menu / Return to flight screen   (EVT_SYS_BREAK)

local UI = {}

UI.W = LCD_W or 480
UI.H = LCD_H or 320

-- Deviation media/config.ini, with white foreground on the blue LCD.
UI.C_BG       = lcd.RGB(40,80,108)
UI.C_HEADER   = lcd.RGB(112,112,112)
UI.C_FOOTER   = lcd.RGB(30,61,82)
UI.C_PANEL    = UI.C_BG
UI.C_SEL      = lcd.RGB(50,100,132)
UI.C_EDIT     = lcd.RGB(250,252,248)
UI.C_BORDER   = lcd.RGB(148,174,187)
UI.C_ACCENT   = lcd.RGB(96,236,255)
UI.C_GREEN    = lcd.RGB(155,255,184)
UI.C_YELLOW   = lcd.RGB(255,232,120)
UI.C_RED      = lcd.RGB(255,32,24)
UI.C_TEXT     = WHITE
UI.C_MUTED    = lcd.RGB(209,231,237)
local keyFace = lcd.RGB(184,188,184)
local ink = lcd.RGB(0,0,0)
local exitIcon = Bitmap.open("/SCRIPTS/DEVO/icons/exit.png")

-- Map EdgeTX physical event to Devo logical action:
-- Returns one of: "R", "L", "ENT", "ENT_LONG", "UP", "DN", "EXT", "EXT_LONG", "TELE", "SYS", "TAP", nil
function UI.mapEvent(event)
  if not event or event == 0 then return nil end

  if event == EVT_TOUCH_TAP then
    return "TAP"
  end

  -- R / L -> Scroll Wheel
  if (EVT_ROT_RIGHT and event == EVT_ROT_RIGHT) or (EVT_VIRTUAL_INC and event == EVT_VIRTUAL_INC) then
    return "R"
  end
  if (EVT_ROT_LEFT and event == EVT_ROT_LEFT) or (EVT_VIRTUAL_DEC and event == EVT_VIRTUAL_DEC) then
    return "L"
  end

  -- ENT -> Confirm (Scroll Wheel Click)
  if (EVT_ENTER_BREAK and event == EVT_ENTER_BREAK) or (EVT_VIRTUAL_ENTER and event == EVT_VIRTUAL_ENTER) then
    return "ENT"
  end
  if (EVT_ENTER_LONG and event == EVT_ENTER_LONG) or (EVT_VIRTUAL_ENTER_LONG and event == EVT_VIRTUAL_ENTER_LONG) then
    return "ENT_LONG"
  end

  -- UP -> MDL
  if (EVT_MODEL_BREAK and event == EVT_MODEL_BREAK)
     or (EVT_MODEL_REPT and event == EVT_MODEL_REPT)
     or (EVT_VIRTUAL_MENU and event == EVT_VIRTUAL_MENU) then
    return "UP"
  end

  -- DN -> RTN (EXIT)
  if (EVT_EXIT_BREAK and event == EVT_EXIT_BREAK) or (EVT_VIRTUAL_EXIT and event == EVT_VIRTUAL_EXIT) then
    return "DN"
  end

  -- EXT -> PAGE (T15 Pro uses KEY_PAGEDN -> EVT_PAGEDN_BREAK)
  if (EVT_PAGEDN_BREAK and event == EVT_PAGEDN_BREAK)
     or (EVT_PAGE_BREAK and event == EVT_PAGE_BREAK)
     or (EVT_VIRTUAL_NEXT_PAGE and event == EVT_VIRTUAL_NEXT_PAGE) then
    return "EXT"
  end
  if (EVT_PAGEDN_LONG and event == EVT_PAGEDN_LONG)
     or (EVT_PAGE_LONG and event == EVT_PAGE_LONG)
     or (EVT_VIRTUAL_PREV_PAGE and event == EVT_VIRTUAL_PREV_PAGE) then
    return "EXT_LONG"
  end

  -- Unassigned T15 Pro buttons -> Useful Devo shortcuts
  if EVT_TELEM_BREAK and event == EVT_TELEM_BREAK then
    return "TELE"
  end
  if EVT_SYS_BREAK and event == EVT_SYS_BREAK then
    return "SYS"
  end

  return nil
end

function UI.hitTest(touchState, x, y, w, h)
  if not touchState then return false end
  return touchState.x >= x and touchState.x < (x + w)
     and touchState.y >= y and touchState.y < (y + h)
end

function UI.clear()
  lcd.drawFilledRectangle(0, 0, UI.W, UI.H, UI.C_BG)
end

function UI.drawHeader(title, subtitle)
  lcd.drawFilledRectangle(0,0,UI.W,40,UI.C_HEADER)
  if Bitmap.getSize(exitIcon) > 0 then
    lcd.drawBitmap(exitIcon,3,1,122)
  else
    lcd.drawText(4,9,"EXIT",SMLSIZE+WHITE)
  end
  lcd.drawText(54,20,title,BOLD+VCENTER+WHITE)
  if subtitle and subtitle ~= "" then
    lcd.drawText(UI.W-128,20,subtitle,RIGHT+VCENTER+SMLSIZE+WHITE)
  end
  -- Top-right: TX battery voltage at the same position and font size as
  -- the main page (right zone, plain text; red background only while
  -- low). The subtitle area shrinks by the zone width but still fits.
  -- Tapping it still toggles the channel monitor (see checkHeaderTouch).
  local batText="--"
  local b=UI.battery
  if b and b.value then batText=string.format("%.2fV",b.value/100) end
  if b and b.low then
    lcd.drawFilledRectangle(UI.W-120,0,120,40,UI.C_RED)
  end
  lcd.drawText(UI.W-60,20,batText,CENTER+VCENTER+MIDSIZE+WHITE)
end

function UI.checkHeaderTouch(t)
  if UI.hitTest(t,0,0,50,40) then return "EXT" end
  if UI.hitTest(t,UI.W-80,0,80,40) then return "TELE" end
end

function UI.drawFooter(hint)
  lcd.drawFilledRectangle(0,UI.H-24,UI.W,24,UI.C_FOOTER)
  if lcd.sizeText(hint,SMLSIZE) > UI.W-12 then
    hint = "Wheel +/-     Confirm     PAGE Back     TELE Monitor"
  end
  lcd.drawText(8,UI.H-12,hint,VCENTER+SMLSIZE+UI.C_MUTED)
end

-- The model's curve number is independent of the number of control points.
function UI.pointCount(curve)
  return #curve.y.."PT"
end

function UI.drawButton(x,y,w,h,label,selected,editing,font)
  lcd.drawFilledRectangle(x,y,w,h,editing and UI.C_EDIT or keyFace)
  lcd.drawRectangle(x,y,w,h,ink,1)
  lcd.drawLine(x+1,y+1,x+w-2,y+1,SOLID,WHITE)
  lcd.drawLine(x+1,y+1,x+1,y+h-2,SOLID,WHITE)
  if selected then lcd.drawRectangle(x,y,w,h,UI.C_RED,2) end
  font=font or 0
  if lcd.sizeText(label,font)>w-10 then font=0 end
  if lcd.sizeText(label,font)>w-10 then font=SMLSIZE end
  lcd.drawText(x+math.floor(w/2),y+math.floor(h/2),label,CENTER+VCENTER+font+ink)
end

function UI.drawRow(y,h,label,value,selected,editing,spin)
  local x = UI.W-213
  local font = lcd.sizeText(label) > x-24 and SMLSIZE or 0
  lcd.drawText(14,y+math.floor(h/2),label,VCENTER+font+WHITE)
  if spin then
    UI.drawButton(x,y,34,h,"<")
    UI.drawButton(x+34,y,134,h,tostring(value),selected,editing)
    UI.drawButton(x+168,y,34,h,">")
  else
    UI.drawButton(x,y,202,h,tostring(value),selected,editing)
  end
end

-- Return the same actions as the wheel for the two visible arrow buttons.
function UI.rowTap(t,start,step,h,n)
  if not t or t.x < 10 or t.x >= UI.W-10 then return end
  local row = math.floor((t.y-start)/step)+1
  if row < 1 or row > n or (t.y-start)%step >= h then return end
  local x = t.x-(UI.W-213)
  if x >= 0 and x < 34 then return row,"L" end
  if x >= 168 and x < 202 then return row,"R" end
  return row,"ENT"
end

-- Page keys for long lists, leaving the wheel available for single steps.
function UI.pagerTouch(t,sel,count,size)
  if not t or t.y < UI.H-28 then return end
  if t.x < 100 then return math.max(1,sel-size) end
  if t.x >= UI.W-100 then return math.min(count,sel+size) end
end

function UI.pager(sel,count)
  UI.drawButton(6,UI.H-28,94,27,"< Prev")
  UI.drawButton(UI.W-100,UI.H-28,94,27,"Next >")
  lcd.drawText(math.floor(UI.W/2),UI.H-15,sel.." / "..count,CENTER+VCENTER+WHITE)
end

function UI.clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

return UI
