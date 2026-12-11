/*
 This project is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Deviation is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Deviation.  If not, see <http://www.gnu.org/licenses/>.
 */

static guiLabel_t batcalib_volt_lbl;
static guiLabel_t batcalib_pct_lbl;
static struct buttonAction batcalib_action;

static const char *batcalib_volt_cb(guiObject_t *obj, const void *data)
{
    (void)obj;
    (void)data;
    unsigned v = PWR_ReadVoltage();
    sprintf(tempstring, "%2d.%02dV", v / 1000, (v % 1000) / 10);
    return tempstring;
}

static const char *batcalib_pct_cb(guiObject_t *obj, const void *data)
{
    (void)obj;
    (void)data;
    sprintf(tempstring, "%d.%d%%", (Transmitter.batt_calib ? Transmitter.batt_calib : 1000) / 10,
            (Transmitter.batt_calib ? Transmitter.batt_calib : 1000) % 10);
    return tempstring;
}

static unsigned _batcalib_action_cb(u32 button, unsigned flags, void *data)
{
    (void)data;
    if (flags & BUTTON_PRESS) {
        int val = Transmitter.batt_calib ? Transmitter.batt_calib : 1000;
        if (CHAN_ButtonIsPressed(button, BUT_UP) || CHAN_ButtonIsPressed(button, BUT_RIGHT)) {
            if (val < 1200) val++;
        } else if (CHAN_ButtonIsPressed(button, BUT_DOWN) || CHAN_ButtonIsPressed(button, BUT_LEFT)) {
            if (val > 800) val--;
        }
        if (val != (Transmitter.batt_calib ? Transmitter.batt_calib : 1000)) {
            Transmitter.batt_calib = val;
            CONFIG_SaveTxIfNeeded();
            GUI_Redraw((guiObject_t *)&batcalib_volt_lbl);
            GUI_Redraw((guiObject_t *)&batcalib_pct_lbl);
        }
    }
    return 0;
}

void PAGE_BatCalibInit(int page)
{
    (void)page;
    PAGE_SetModal(0);
    PAGE_ShowHeader(PAGE_GetName(PAGEID_BATCALIB));

    if (Transmitter.batt_calib < 800 || Transmitter.batt_calib > 1200)
        Transmitter.batt_calib = 1000;

    BUTTON_RegisterCallback(&batcalib_action,
          CHAN_ButtonMask(BUT_UP) | CHAN_ButtonMask(BUT_DOWN) | CHAN_ButtonMask(BUT_LEFT) | CHAN_ButtonMask(BUT_RIGHT),
          BUTTON_PRESS | BUTTON_LONGPRESS | BUTTON_PRIORITY, _batcalib_action_cb, NULL);
    GUI_CreateLabelBox(&batcalib_volt_lbl, (LCD_WIDTH-160)/2, 40, 160, 40, &BIGBOX_FONT, batcalib_volt_cb, NULL, NULL);
    GUI_CreateLabelBox(&batcalib_pct_lbl, (LCD_WIDTH-160)/2, 100, 160, 40, &BIGBOX_FONT, batcalib_pct_cb, NULL, NULL);
}
