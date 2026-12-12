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
struct Telemetry Telemetry;
void TELEMETRY_SetUpdated(int id) { (void)id; }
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

int main(void)
{
    test_uart();
    test_parser();
    test_retry();
    test_bounds();
    test_pool();
    puts("CRSF settings tests passed");
}
