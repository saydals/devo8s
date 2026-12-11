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
static guiTextSelect_t batcalib_pct_ts;

static const char *batcalib_volt_cb(guiObject_t *obj, const void *data)
{
    (void)obj;
    (void)data;
    unsigned v = PWR_ReadVoltage();
    sprintf(tempstring, "%2d.%02dV", v / 1000, (v % 1000) / 10);
    return tempstring;
}

static const char *batcalib_pct_cb(guiObject_t *obj, int dir, void *data)
{
    (void)obj;
    (void)data;
    u8 changed = 0;
    int val = GUI_TextSelectHelper(Transmitter.batt_calib ? Transmitter.batt_calib : 1000, 800, 1200, dir, 1, 10, &changed);
    Transmitter.batt_calib = val;
    if (changed) {
        CONFIG_SaveTxIfNeeded();
        GUI_Redraw((guiObject_t *)&batcalib_volt_lbl);
    }
    sprintf(tempstring, "%d.%d%%", val / 10, val % 10);
    return tempstring;
}

void PAGE_BatCalibInit(int page)
{
    (void)page;
    PAGE_SetModal(0);
    PAGE_ShowHeader(PAGE_GetName(PAGEID_BATCALIB));

    if (Transmitter.batt_calib < 800 || Transmitter.batt_calib > 1200)
        Transmitter.batt_calib = 1000;

    GUI_CreateLabelBox(&batcalib_volt_lbl, (LCD_WIDTH-160)/2, 40, 160, 40, &BIGBOX_FONT, batcalib_volt_cb, NULL, NULL);
    GUI_CreateTextSelectPlate(&batcalib_pct_ts, (LCD_WIDTH-160)/2, 100, 160, 40, &BIGBOX_FONT, NULL, batcalib_pct_cb, NULL);
}
