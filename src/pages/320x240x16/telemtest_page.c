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

#include "common.h"
#include "pages.h"
#include "telemetry.h"
#include "gui/gui.h"
#if HAS_EXTENDED_TELEMETRY
extern int crsf_signal_lost(void);
#endif

#include "../common/_telemtest_page.c"

struct telempos {
    u16 x;
    u16 y;
    u8 width;
    u8 height;
};

struct telem_layout {
    struct telempos label;
    struct telempos value;
    u8 source;
};

static const int TELEM_OFFSET_X = ((LCD_WIDTH-320)/2);
static const int TELEM_OFFSET_Y = ((LCD_HEIGHT-240)/2);

const struct telem_layout devo8_layout[] = {
          {{10, 40, 45, 18}, {60, 40, 40, 18}, TELEM_DEVO_VOLT1},
          {{10, 60, 45, 18}, {60, 60, 40, 18}, TELEM_DEVO_VOLT2},
          {{10, 80, 45, 18}, {60, 80, 40, 18}, TELEM_DEVO_VOLT3},
          {{0, 0, 0, 0}, {0, 0, 0, 0}, 0},
};
const struct telem_layout frsky_layout[] = {
          {{0, 40, 40, 18}, {40, 40, 40, 18}, TELEM_FRSKY_RSSI},
          {{0, 60, 40, 18}, {40, 60, 40, 18}, TELEM_FRSKY_LRSSI},
          {{0, 80, 40, 18}, {40, 80, 40, 18}, TELEM_FRSKY_LQI},
          {{87, 40, 40, 18}, {130, 40, 40, 18}, TELEM_FRSKY_VOLT1},
          {{87, 60, 40, 18}, {130, 60, 40, 18}, TELEM_FRSKY_VOLT2},
          {{87, 80, 40, 18}, {130, 80, 40, 18}, TELEM_FRSKY_VOLT3},
          {{0, 0, 0, 0}, {0, 0, 0, 0}, 0},
};
const struct telem_layout crsf_layout[] = {
    // ── 열 A : 링크 통계(수신기 측) ─ 배열 앞 8칸 순서는 호스트 테스트가 가정하므로 유지
    {{15, 40, 40, 18}, {60, 40, 40, 18}, TELEM_CRSF_RX_RSSI1},
    {{15, 60, 40, 18}, {60, 60, 40, 18}, TELEM_CRSF_RX_RSSI2},
    {{15, 80, 40, 18}, {60, 80, 40, 18}, TELEM_CRSF_RX_QUALITY},
    {{15, 100, 40, 18}, {60, 100, 40, 18}, TELEM_CRSF_RX_SNR},
    // ── 열 B : 링크 통계(송신기 측)
    {{115, 40, 40, 18}, {160, 40, 50, 18}, TELEM_CRSF_TX_RSSI},
    {{115, 60, 40, 18}, {160, 60, 50, 18}, TELEM_CRSF_TX_POWER},
    {{115, 80, 40, 18}, {160, 80, 50, 18}, TELEM_CRSF_TX_SNR},
    {{115, 100, 40, 18}, {160, 100, 50, 18}, TELEM_CRSF_TX_QUALITY},
    // ── 열 C : 기체(FC) 값 - 배터리 → 고도 → 회전수 → 온도 순으로 인접 배치
    {{214, 40, 40, 18}, {256, 40, 58, 18}, TELEM_CRSF_BATT_VOLTAGE},
    {{214, 60, 40, 18}, {256, 60, 58, 18}, TELEM_CRSF_BATT_CURRENT},
    {{214, 80, 40, 18}, {256, 80, 58, 18}, TELEM_CRSF_ALTITUDE},
    {{214, 100, 40, 18}, {256, 100, 58, 18}, TELEM_CRSF_VERTSPD},
    {{214, 120, 40, 18}, {256, 120, 58, 18}, TELEM_CRSF_RPM_1},
    {{214, 140, 40, 18}, {256, 140, 58, 18}, TELEM_CRSF_RPM_2},      // [NEW] 테일 RPM
    {{214, 160, 40, 18}, {256, 160, 58, 18}, TELEM_CRSF_TEMP_1},
    // ── 열 A 하단 : RF 모드(링크 통계 0x14 의 6번째 값)
    {{15, 120, 40, 18}, {60, 120, 50, 18}, TELEM_CRSF_RF_MODE},       // [NEW]
    // ── 열 B 하단 : GPS (위도/경도/진행방향은 제외)
    {{115, 128, 40, 18}, {160, 128, 50, 18}, TELEM_GPS_SPEED},        // [NEW]
    {{115, 148, 40, 18}, {160, 148, 50, 18}, TELEM_GPS_SATCOUNT},     // [NEW]
    {{115, 168, 40, 18}, {160, 168, 50, 18}, TELEM_GPS_ALT},          // [NEW]
    // ── 하단 전체 폭 : 긴 문자열 항목(Flight Mode 전체)
    {{15, 200, 50, 18}, {70, 200, 240, 18}, TELEM_CRSF_FLIGHT_MODE},  // [CHG] 열 C → 하단 이동
    {{0, 0, 0, 0}, {0, 0, 0, 0}, 0},
};
const struct telem_layout dsm_layout[] = {
          {{15, 40, 40, 18}, {60, 40, 40, 18}, TELEM_DSM_FLOG_RSSI_DBM},
          {{215, 40, 40, 18}, {260, 40, 40, 18}, TELEM_DSM_FLOG_VOLT1},
          {{215, 60, 40, 18}, {260, 60, 40, 18}, TELEM_DSM_FLOG_VOLT2},
          {{0, 0, 0, 0}, {0, 0, 0, 0}, 0},
};
static const struct telem_layout *_get_layout()
{
    switch (TELEMETRY_Type()) {
    case TELEM_DEVO:  return devo8_layout;
    case TELEM_DSM:   return dsm_layout;
    case TELEM_FRSKY: return frsky_layout;
    case TELEM_CRSF:  return crsf_layout;
    }
    return NULL;
}

static void show_page()
{
    const struct telem_layout *layout = _get_layout();
    
    int i = 0;
    for(const struct telem_layout *ptr = layout; ptr->source; ptr++) {
        GUI_CreateLabelBox(&gui->label[i], ptr->label.x + TELEM_OFFSET_X, ptr->label.y + TELEM_OFFSET_Y,
                           ptr->label.width, ptr->label.height, &LABEL_FONT,
                           label_cb, NULL, (void *)(long)ptr->source);
        GUI_CreateLabelBox(&gui->value[i], ptr->value.x + TELEM_OFFSET_X, ptr->value.y + TELEM_OFFSET_Y,
                           ptr->value.width, ptr->value.height, &TELEM_ERR_FONT,
                           telem_cb, NULL, (void *)(long)ptr->source);
        i++;
    }
    tp->telem = Telemetry;
    //memset(tp->telem.time, 0, sizeof(tp->telem.time));
}

void PAGE_ShowTelemetryAlarm()
{
    if (PAGE_GetID() != PAGEID_TELEMCFG)
        PAGE_ChangeByID(PAGEID_TELEMMON, 0);
}

void PAGE_TelemtestInit(int page)
{
    (void)page;
    PAGE_SetModal(0);
    PAGE_ShowHeader(PAGE_GetName(PAGEID_TELEMMON));
    if (telem_state_check() == 0) {
        GUI_CreateLabelBox(&gui->msg, 20, 80, 280, 100, &NARROW_FONT, NULL, NULL, tempstring);
        return;
    }
    show_page();
}

void PAGE_TelemtestEvent() {
    static u32 count;
    int flicker = ((++count & 3) == 0);
    struct Telemetry cur_telem = Telemetry;
    const struct telem_layout *ptr = _get_layout();
    if (!ptr)
        return;
    int signal_lost = 0;
#if HAS_EXTENDED_TELEMETRY
    if (TELEMETRY_Type() == TELEM_CRSF)
        signal_lost = crsf_signal_lost();
#endif
    for (int i = 0; ptr->source; ptr++, i++) {
        long cur_val = _TELEMETRY_GetValue(&cur_telem, ptr->source);
        long last_val = _TELEMETRY_GetValue(&tp->telem, ptr->source);
        struct LabelDesc *font;
        font = &TELEM_FONT;
        if(signal_lost || (TELEMETRY_HasAlarm(ptr->source) && flicker) || ! TELEMETRY_IsUpdated(ptr->source)) {
            font = &TELEM_ERR_FONT;
            GUI_Redraw(&gui->value[i]);
        } else if (cur_val != last_val) {
            GUI_Redraw(&gui->value[i]);
        }
        GUI_SetLabelDesc(&gui->value[i], font);
    }
    tp->telem = cur_telem;
}
