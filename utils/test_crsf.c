// Host regression test. Run with utils/test_crsf.sh from any directory.
#include <assert.h>
#include "common.h"
#include "pages.h"
#include "gui/gui.h"
#include "pages/common/_crsfdevice_page.c"

struct pagemem pagemem;
struct _gui_objs gui_objs;
struct Model Model;
char tempstring[TEMPSTRINGLENGTH];
crsf_device_t crsf_devices[CRSF_MAX_DEVICES];
elrs_info_t elrs_info;
void PAGE_ShowWarning(const char *t, const char *s) { (void)t; (void)s; }
void MUSIC_Beep(char *note, u16 d, u16 i, u8 n) { (void)note; (void)d; (void)i; (void)n; }
static u32 now;
u32 CLOCK_getms(void) { return now; }
static void show_header(void) {}
static void show_page(u8 id) { current_folder = id; }
void PAGE_CRSFdialog(void *p) { (void)p; }
void PAGE_CRSFdialogClose(void) {}
struct Transmitter Transmitter;
void UART_TxCallback(usart_callback_t cb) { (void)cb; }
void UART_SetDuplex(uart_duplex d) { (void)d; }
void UART_SetDataRate(u32 bps) { (void)bps; }
void CLOCK_RunOnce(void (*cb)(void)) { (void)cb; }
#include "protocol/crsf_uart.c"

size_t strlcpy(char *dst, const char *src, size_t size)
{
    snprintf(dst, size, "%s", src);
    return strlen(src);
}
#define ENTRY TYPE_SETTINGS_ENTRY, ADDR_RADIO, ADDR_MODULE
static u8 first[] = {ENTRY, 1, 1, 0, TEXT_SELECTION, 'R', 0, 'A', ';'};
static u8 last[] = {ENTRY, 1, 0, 'B', 0, 1, 0, 1, 0};
static u8 number[] = {ENTRY, 2, 0, 0, INT8, 'N', 0, 255, 128, 127, 255};
static u8 tx[64];

static void start(u8 count)
{
    CRSF_reset_queues();
    now = 0;
    crsf_devices[0].address = ADDR_MODULE;
    crsf_devices[0].number_of_params = count;
    crsfdevice_init();
    next_param = 1;
    CRSF_read_param(0, 1, 0);
    assert(CRSF_serial_txd(tx) == 8 && tx[6] == 0);
}

static void test_retry(void)
{
    start(2);
    CRSF_serial_rcv(first, sizeof first);
    assert(!received);
    CRSF_process_pending();
    assert(received == 6 && CRSF_serial_txd(tx) == 8 && tx[6] == 1);
    add_param(first, sizeof first);
    add_param(number, sizeof number);
    last[2] = ADDR_RECEIVER;
    add_param(last, sizeof last);
    last[2] = ADDR_MODULE;
    assert(received == 6 && next_param == 1 && awaiting == WAITING);
    now += 501;
    PAGE_CRSFDeviceEvent();
    assert(!received && CRSF_serial_txd(tx) == 8 && !tx[6]);
    add_param(first, sizeof first);
    add_param(last, sizeof last);
    assert(!strcmp(current_text(crsf_params), "B") && next_param == 2);
    add_param(number, sizeof number);
    assert(!next_param && (intptr_t)crsf_params[1].value == -1);
    assert(crsf_params[1].min_value == -128);
    start(1);
    send_buf.m_put_idx = send_buf.m_get_idx + 128;
    now += 501;
    PAGE_CRSFDeviceEvent();
    assert(awaiting == RETRY_PENDING);
    CBUF_Init(send_buf);
    now += 501;
    PAGE_CRSFDeviceEvent();
    assert(awaiting == WAITING && CRSF_serial_txd(tx) == 8);
    for (int i = 0; i < MAX_RETRIES; ++i) {
        now += 501;
        PAGE_CRSFDeviceEvent();
    }
    assert(load_error && !next_param);
}

static void test_bounds(void)
{
    start(1);
    for (int n = 0; n <= 5; ++n) add_param(first, n);
    for (int i = 0; i < 256; ++i) {
        if (i == 1) continue;
        first[3] = i;
        add_param(first, sizeof first);
    }
    first[3] = 1;
    assert(!received && awaiting == WAITING);
    CRSF_serial_rcv(first, sizeof first);
    PAGE_CRSFDeviceExit();
    CRSF_process_pending();
    assert(!received && !next_param);
    u8 info[18] = {TYPE_DEVICE_INFO, ADDR_RADIO, ADDR_MODULE};
    info[16] = 101;
    add_device(info, sizeof info);
    assert(crsf_devices[0].number_of_params == 1);
    info[16] = 100;
    add_device(info, sizeof info);
    assert(crsf_devices[0].number_of_params == 100);

    start(1);
    u8 invalid[] = {ENTRY, 1, 0, 0, INFO, 'N', 0, 'X'};
    add_param(invalid, sizeof invalid);
    assert(!crsf_params->loaded && next_string == mp->strings);
    start(1);
    next_string += CRSF_MAX_STRING_BYTES - 1;
    add_param(first, sizeof first);
    add_param(last, sizeof last);
    assert(load_error && !crsf_params->loaded);

    start(1);
    char str[58];
    memset(str, 'x', sizeof str);
    str[57] = 0;
    crsf_param_t param = {.type = STRING, .value = str, .id = 1};
    CRSF_set_param(&param);
    assert(!CRSF_serial_txd(tx));
    str[56] = 0;
    CRSF_set_param(&param);
    assert(CRSF_serial_txd(tx) == 64);
    param.type = FLOAT;
    param.u.point = 3;
    param.value = (void *)(intptr_t)-2;
    assert(!strcmp(value_numsel(NULL, 0, &param), "-0.002"));
}

static void test_pool(void)
{
    start(3);
    u8 folder[] = {ENTRY, 1, 0, 0, FOLDER, 'F', 0};
    u8 child[] = {ENTRY, 2, 0, 1, INFO, 'I', 0, 'V', 0};
    u8 cmd[] = {ENTRY, 3, 0, 0, COMMAND, 'C', 0, READY, 5, 0};
    add_param(folder, sizeof folder);
    add_param(child, sizeof child);
    add_param(cmd, sizeof cmd);
    char *end = next_string;
    for (int i = 0; i < 200; ++i) {
        CBUF_Init(send_buf);
        folder_load(1);
        add_param(folder, sizeof folder);
        add_param(child, sizeof child);
        assert(!next_param && next_string == end);
        assert(!strcmp(crsf_params[2].name, "C"));
        CRSF_send_command(&crsf_params[2], START);
        add_param(cmd, sizeof cmd);
        assert(next_string == end && !command.param);
    }
}

static void wire_frame(const u8 *body, u8 n)
{
    serial_rcv(ADDR_RADIO, 0);
    serial_rcv(n + 1, 0);
    for (int i = 0; i < n; ++i) serial_rcv(body[i], 0);
    serial_rcv(crsf_crc8(body, n), 0);
}

static void test_uart(void)
{
    start(1);
    assert(sizeof packet >= TELEMETRY_RX_PACKET_SIZE);
    for (int i = 0; i < 1025; ++i) serial_rcv(i, 0);
    assert(CBUF_Len(receive_buf) == 1024);
    for (int i = 0; i < 1024; ++i) {
        u8 v = CBUF_Pop(receive_buf);
        assert(v == (u8)i);
    }
    model_id_send = 1;
    u8 vario[] = {TYPE_VARIO, 0xfe, 0};
    wire_frame(vario, sizeof vario);
    wire_frame(first, sizeof first);
    processCrossfireTelemetryData();
    assert(!telemetryRxBufferCount && !received);
    CRSF_process_pending();
    assert(received == 6 && !model_id_send);
    wire_frame(last, sizeof last);
    processCrossfireTelemetryData();
    CRSF_process_pending();
    assert(!next_param && !strcmp(current_text(crsf_params), "B"));
    for (int i = 0; i < 400; ++i) {
        CRSF_serial_rcv(last, sizeof last);
        if (!(i % 7)) CRSF_process_pending();
    }
    CRSF_process_pending();
    assert(consumed == posted && !next_param);
}

static void test_parser(void)
{
    start(1);
    // All 256 choices can be empty. The choice index must not wrap.
    memset(recv_param_buffer, 0, sizeof recv_param_buffer);
    recv_param_buffer[1] = TEXT_SELECTION;
    memset(recv_param_buffer + 3, ';', 255);
    recv_param_buffer[261] = 255;
    received = 263;
    assert(parse_entry(1, 0) == 1 && non_null_values(crsf_params) == 0);
    // Truncate each supported type at every possible byte boundary.
    for (int type = 0; type <= COMMAND; ++type) {
        for (unsigned n = 0; n <= sizeof recv_param_buffer; ++n) {
            start(1);
            memset(recv_param_buffer, 0, sizeof recv_param_buffer);
            recv_param_buffer[1] = type;
            received = n;
            int result = parse_entry(1, 0);
            if (result <= 0) assert(!crsf_params->loaded && next_string == mp->strings);
            if (type == INT16 && n == 11) {
                recv_param_buffer[3] = 0xff;
                recv_param_buffer[4] = 0xfe;
                assert(parse_entry(1, 0) == 1 && (intptr_t)crsf_params->value == -2);
            }
        }
    }
}

// Exercise the actual page callbacks and button dispatcher without a display.
struct display_settings Display;
static unsigned voltage, redraws, saves;
unsigned PWR_ReadVoltage(void) { return voltage; }
void CONFIG_SaveTxIfNeeded(void) { saves++; }
u8 PAGE_SetModal(u8 modal) { return modal; }
const char *PAGE_GetName(int id) { (void)id; return ""; }
void PAGE_ShowHeader(const char *title) { (void)title; }
void _GUI_Redraw(guiObject_t *obj) { (void)obj; redraws++; }
u8 PAGE_TelemStateCheck(char *str, int len) { (void)str; (void)len; return 1; }
static unsigned rpm_boxes, telem_box_count;
static int check_telem_boxes;
static struct { u16 x, y, w, h; } telem_boxes[64];
void GUI_SetLabelDesc(guiLabel_t *label, struct LabelDesc *desc)
{
    if (label && desc) label->desc = *desc;
}
guiObject_t *GUI_CreateLabelBox(guiLabel_t *label, u16 x, u16 y, u16 w, u16 h,
    const struct LabelDesc *desc, const char *(*text)(guiObject_t *, const void *),
    void (*press)(guiObject_t *, s8, const void *), const void *data)
{
    (void)press;
    if (label && desc) label->desc = *desc;
    assert(x + w <= LCD_WIDTH && y + h <= LCD_HEIGHT);
    if (check_telem_boxes) {
        assert(telem_box_count < sizeof telem_boxes / sizeof telem_boxes[0]);
        for (unsigned i = 0; i < telem_box_count; ++i) {
            int sep = (x + w <= telem_boxes[i].x) || (telem_boxes[i].x + telem_boxes[i].w <= x)
                   || (y + h <= telem_boxes[i].y) || (telem_boxes[i].y + telem_boxes[i].h <= y);
            assert(sep);
        }
        telem_boxes[telem_box_count++] = (typeof(telem_boxes[0])){x, y, w, h};
    }
    if (check_telem_boxes && text && (uintptr_t)data == TELEM_CRSF_RPM_1) {
        assert(!strcmp(text((guiObject_t *)label, data), rpm_boxes ? "1800" : "Main:"));
        rpm_boxes++;
    }
    return (guiObject_t *)label;
}
void exec_callbacks(u32 buttons, enum ButtonFlags flags);

static void test_calibration(void)
{
    assert(valid_batt_calib(799) == 1000 && valid_batt_calib(1201) == 1000);
    assert(valid_batt_calib(800) == 800 && valid_batt_calib(1200) == 1200);
    voltage = 5000;
    PAGE_BatCalibInit(0);
    voltage += 9;
    PAGE_BatCalibEvent();
    assert(!redraws);
    voltage++;
    PAGE_BatCalibEvent();
    assert(redraws == 1);
    exec_callbacks(CHAN_ButtonMask(BUT_UP), BUTTON_PRESS);
    assert(Transmitter.batt_calib == 1001 && saves == 1);
    PAGE_BatCalibExit();
    exec_callbacks(CHAN_ButtonMask(BUT_DOWN), BUTTON_PRESS);
    assert(Transmitter.batt_calib == 1001 && saves == 1);
}

static void test_sensor_units(void)
{
    // Rotorflight standard RPM frame: main 1800, tail 9000.
    const u8 rpm[] = {ADDR_RADIO, 9, TYPE_RPM, 0, 0,7,8, 0,0x23,0x28};
    TELEMETRY_SetType(TELEM_CRSF);
    memcpy(telemetryRxBuffer, rpm, sizeof rpm);
    processCrossfireTelemetryFrame();
    assert(TELEMETRY_IsUpdated(TELEM_CRSF_RPM_1));
    assert(TELEMETRY_GetNumTelemSrc() >= TELEM_CRSF_RPM_1);
    assert(!strcmp(TELEMETRY_Name(tempstring, TELEM_CRSF_RPM_1), "Main RPM"));
    assert(!strcmp(TELEMETRY_GetValueStr(tempstring, TELEM_CRSF_RPM_1), "1800"));

    rpm_boxes = 0;
    telem_box_count = 0;
    check_telem_boxes = 1;
    PAGE_TelemtestInit(0);
    check_telem_boxes = 0;
    assert(rpm_boxes == 2);

    // 36 km/h, 350 degrees, 100 m, 9 satellites.
    const u8 gps[] = {ADDR_RADIO, 17, TYPE_GPS, 0,0,0,0, 0,0,0,0,
                      0x01,0x68, 0x88,0xb8, 0x04,0x4c, 9};
    memcpy(telemetryRxBuffer, gps, sizeof gps);
    processCrossfireTelemetryFrame();
    assert(Telemetry.gps.velocity == 10000);
    assert(Telemetry.gps.heading == 3500);
    assert(Telemetry.gps.altitude == 100000);
    telemetryRxBuffer[15] = 3;
    telemetryRxBuffer[16] = 0x84;
    processCrossfireTelemetryFrame();
    assert(Telemetry.gps.altitude == -100000);

    const u8 baro[] = {ADDR_RADIO, 4, TYPE_BARO_ALT, 0x8b, 0xb8};
    memcpy(telemetryRxBuffer, baro, sizeof baro);
    processCrossfireTelemetryFrame();
    assert(Telemetry.value[TELEM_CRSF_ALTITUDE] == 300000);
    telemetryRxBuffer[3] = 0x27;
    telemetryRxBuffer[4] = 0x0f;
    processCrossfireTelemetryFrame();
    assert(Telemetry.value[TELEM_CRSF_ALTITUDE] == -10);
}

static void test_freshness(void)
{
    memset(&Telemetry, 0, sizeof Telemetry);
    assert(!TELEMETRY_IsUpdated(0xff));
    now = UINT32_MAX - 1000;
    TELEMETRY_SetUpdated(TELEM_CRSF_BATT_VOLTAGE);
    now += TELEM_ERROR_TIME - 1;
    assert(TELEMETRY_IsUpdated(TELEM_CRSF_BATT_VOLTAGE));
    TELEMETRY_SetUpdated(TELEM_CRSF_TX_RSSI);
    now++;
    assert(!TELEMETRY_IsUpdated(TELEM_CRSF_BATT_VOLTAGE));
    assert(TELEMETRY_IsUpdated(TELEM_CRSF_TX_RSSI));
    assert(TELEMETRY_IsUpdated(0xff));
    TELEMETRY_SetUpdated(TELEM_CRSF_BATT_VOLTAGE);
    assert(TELEMETRY_IsUpdated(TELEM_CRSF_BATT_VOLTAGE));
    now += TELEM_ERROR_TIME;
    assert(!TELEMETRY_IsUpdated(0xff));
}

static void test_write_backpressure(void)
{
    start(1);
    crsf_param_t p = {.type = INT8, .id = 1, .step = 1, .max_value = 10};
    send_buf.m_put_idx = send_buf.m_get_idx + sizeof send_buf.m_entry;
    value_numsel(NULL, 1, &p);
    assert(write_error && !p.changed && !p.value);
    PAGE_CRSFDeviceEvent();
    assert(!write_error);
    CBUF_Init(send_buf);
    value_numsel(NULL, 1, &p);
    assert(p.changed && (intptr_t)p.value == 1);
    assert(CRSF_serial_txd(tx) == 8 && tx[6] == 1);
}

static void test_link_loss(void)
{
    memset(&Telemetry, 0, sizeof Telemetry);
    crsf_link_seen = 0;
    crsf_last_valid_frame_ms = 0;
    now = 1000;
    NORMALBOX_FONT.font = 1;
    NORMALBOXNEG_FONT.font = 2;

    TELEMETRY_SetType(TELEM_CRSF);
    assert(crsf_signal_lost());

    // Active link stats: rxRSSI1=55, rxRSSI2=60, rxQual=100, rxSNR=8, ant=0, rfMode=2,
    // txPower=2(25MW), txRSSI=62, txQual=98, txSNR=7.
    const u8 link_ok[] = {ADDR_RADIO, 12, TYPE_LINK, 55, 60, 100, 8, 0, 2, 2, 62, 98, 7};
    memcpy(telemetryRxBuffer, link_ok, sizeof link_ok);
    processCrossfireTelemetryFrame();
    const u8 batt[] = {ADDR_RADIO, 10, TYPE_BATTERY, 0, 224, 0, 15, 0, 0, 50, 80};
    memcpy(telemetryRxBuffer, batt, sizeof batt);
    processCrossfireTelemetryFrame();
    assert(!crsf_signal_lost());
    assert(Telemetry.value[TELEM_CRSF_RX_RSSI1] == 55);
    assert(Telemetry.value[TELEM_CRSF_RX_QUALITY] == 100);
    assert(Telemetry.value[TELEM_CRSF_TX_POWER] == 25);
    assert(Telemetry.value[TELEM_CRSF_TX_QUALITY] == 98);

    PAGE_TelemtestInit(0);
    PAGE_TelemtestEvent();
    // Indices 0..7 are RX/TX link stats, index 8 is Batt Voltage -> all normal font.
    for (int i = 0; i <= 8; ++i)
        assert(gui_objs.u.telemtest1.value[i].desc.font == NORMALBOX_FONT.font);

    // Receiver off: ELRS TX keeps sending zero-LQ TYPE_LINK frames and TYPE_RADIO_ID frames.
    const u8 link_lost[] = {ADDR_RADIO, 12, TYPE_LINK, 0, 0, 0, 0, 0, 2, 2, 0, 0, 0};
    u8 radio_id[] = {ADDR_RADIO, 12, TYPE_RADIO_ID, ADDR_RADIO, 0x10, 0,0,0,0, 0,0,0,0, 0};
    radio_id[13] = crsf_crc8(&radio_id[2], 11);
    for (int step = 0; step < 5; ++step) {
        now += 500;
        memcpy(telemetryRxBuffer, link_lost, sizeof link_lost);
        processCrossfireTelemetryFrame();
        // Also feed a valid-CRC TYPE_RADIO_ID through the UART parser.
        CBUF_Init(receive_buf);
        telemetryRxBufferCount = 0;
        for (unsigned j = 0; j < sizeof radio_id; ++j) CBUF_Push(receive_buf, radio_id[j]);
        processCrossfireTelemetryData();
    }

    // Previous RX/TX values must be preserved, link must be marked lost, and all boxes red.
    assert(Telemetry.value[TELEM_CRSF_RX_RSSI1] == 55);
    assert(Telemetry.value[TELEM_CRSF_RX_QUALITY] == 100);
    assert(Telemetry.value[TELEM_CRSF_TX_POWER] == 25);
    assert(Telemetry.value[TELEM_CRSF_TX_QUALITY] == 98);
    assert(crsf_signal_lost());
    assert(!TELEMETRY_IsUpdated(TELEM_CRSF_RX_RSSI1));
    assert(!TELEMETRY_IsUpdated(TELEM_CRSF_TX_POWER));
    PAGE_TelemtestEvent();
    for (int i = 0; i < 15; ++i)
        assert(gui_objs.u.telemtest1.value[i].desc.font == NORMALBOXNEG_FONT.font);

    // Reconnect: RX/TX boxes return to normal while un-updated FC boxes remain red.
    now += 100;
    const u8 link_reconn[] = {ADDR_RADIO, 12, TYPE_LINK, 65, 70, 90, 6, 0, 2, 3, 68, 85, 5};
    memcpy(telemetryRxBuffer, link_reconn, sizeof link_reconn);
    processCrossfireTelemetryFrame();
    assert(!crsf_signal_lost());
    assert(Telemetry.value[TELEM_CRSF_RX_RSSI1] == 65);
    PAGE_TelemtestEvent();
    for (int i = 0; i < 8; ++i)
        assert(gui_objs.u.telemtest1.value[i].desc.font == NORMALBOX_FONT.font);
    assert(gui_objs.u.telemtest1.value[8].desc.font == NORMALBOXNEG_FONT.font);

    // Non-CRSF telemetry must not be marked stale by crsf_signal_lost().
    crsf_link_seen = 0;
    TELEMETRY_SetType(TELEM_DEVO);
    Telemetry.value[TELEM_DEVO_VOLT1] = 120;
    TELEMETRY_SetUpdated(TELEM_DEVO_VOLT1);
    PAGE_TelemtestInit(0);
    PAGE_TelemtestEvent();
    assert(gui_objs.u.telemtest1.value[0].desc.font == NORMALBOX_FONT.font);
}

int main(void)
{
    test_calibration();
    test_sensor_units();
    test_link_loss();
    test_freshness();
    test_write_backpressure();
    test_uart();
    test_parser();
    test_retry();
    test_bounds();
    test_pool();
    puts("CRSF, telemetry and battery tests passed");
}
