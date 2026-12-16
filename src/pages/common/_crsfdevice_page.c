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

#if SUPPORT_CRSF_CONFIG

#include "target/drivers/serial/usb_cdc/CBUF.h"
#include "crsf.h"

crsf_param_t crsf_params[CRSF_MAX_PARAMS];

static struct crsfdevice_page * const mp = &pagemem.u.crsfdevice_page;
static struct crsfdevice_obj * const gui = &gui_objs.u.crsfdevice;

static u32 read_timeout;
static u8 current_folder, need_show_folder = 255;
static u8 device_idx, device_active, next_param, next_chunk, remaining;
enum request_state { IDLE, RETRY_PENDING, WAITING };
static enum request_state awaiting;
static u8 retries, load_error, write_error;
#define READ_TIMEOUT_MS 500
#define MAX_RETRIES 4
#define MAX_WRITE_STRING (TELEMETRY_RX_PACKET_SIZE - 8)

static struct {
    crsf_param_t *param;
    u32 time;
    u8  dialog;
} command;

static struct {
    volatile uint8_t    m_get_idx;
    volatile uint8_t    m_put_idx;
    uint8_t             m_entry[128];  // must be power of 2
} send_buf;

#define CRSF_MAX_CHUNK_SIZE   58   // 64 - header - type - destination - origin
#define CRSF_MAX_CHUNKS        8   // not in specification. Max observed is 5 for ELRS 2.3 (HappyModel ES2400TX)
static u8 recv_param_buffer[CRSF_MAX_CHUNKS * CRSF_MAX_CHUNK_SIZE];
static size_t received;
static char *next_string;

// Single producer (telemetry interrupt), single consumer (main loop).
struct pending_frame {
    u8 len;
    u8 data[TELEMETRY_RX_PACKET_SIZE];
};
static struct pending_frame pending[8];
static u8 posted, consumed;

static void discard_pending(void)
{
    __atomic_store_n(&consumed, __atomic_load_n(&posted, __ATOMIC_ACQUIRE), __ATOMIC_RELEASE);
}

static void reset_read(void)
{
    next_param = next_chunk = remaining = retries = 0;
    awaiting = IDLE;
    received = 0;
    memset(&command, 0, sizeof command);
}

void PAGE_CRSFDeviceExit(void)
{
    device_active = 0;
    reset_read();
}

void CRSF_reset_queues(void)
{
    PAGE_CRSFDeviceExit();
    discard_pending();
    CBUF_Init(send_buf);
}

static void crsfdevice_init(void)
{
    discard_pending();
    reset_read();
    device_active = 1;
    load_error = write_error = 0;
    next_string = mp->strings;
    memset(crsf_params, 0, sizeof crsf_params);
    need_show_folder = 255;
}

crsf_param_t *current_param(int absrow) {
    int idx = 0;

    for (int i=0; i < crsf_devices[device_idx].number_of_params; i++) {
        if (!crsf_params[i].loaded) continue;
        if (crsf_params[i].parent != current_folder || (!Model.proto_opts[PROTO_OPTS_HIDDEN] && crsf_params[i].hidden)) continue;
        if (idx++ == absrow) return &crsf_params[i];
    }
    return NULL;
}

static const char *current_text(crsf_param_t *param) {
    const char *p = (const char *)param->value;
    if (!p || param->u.text_sel > param->max_value) return "--";
    int i = param->u.text_sel;
    while (i--) while (*p++) {}
    return p;
}

static u8 non_null_values(crsf_param_t *param) {
    const char *p = (const char *)param->value;
    u8 count = 0;
    int idx = 0;
    if (!p) return 0;

    while (idx <= param->max_value) {
        if (*p && ++count == 2) break;
        while (*p++);
        idx += 1;
    }
    return count;
}

static const char *crsf_value_cb(guiObject_t *obj, const void *data)
{
    (void)obj;

    crsf_param_t *param = (crsf_param_t *)data;

    switch (param->type) {
    case UINT8:
    case UINT16:
    case FLOAT:
        snprintf(tempstring, sizeof tempstring, "%d", (uintptr_t)param->value);
        break;
    case INT8:
    case INT16:
        snprintf(tempstring, sizeof tempstring, "%d", (intptr_t)param->value);
        break;
    case TEXT_SELECTION:
        return current_text(param);
        break;
    case STRING:
        if (param->value && *(char *)param->value)
            return (const char *)param->value;
        else
            return (const char *)param->default_value;
        break;
    case INFO:
        snprintf(tempstring, sizeof tempstring, "%s   %s", param->name, param->value);
        break;
    case COMMAND:
        return (const char *)param->s.info;
        break;
    case OUT_OF_RANGE:
    default:
        break;
    }
    return (const char *)tempstring;
}

static const char *crsf_name_cb(guiObject_t *obj, const void *data)
{
    (void)obj;

    crsf_param_t *param = (crsf_param_t *)data;

    if (param->id == 0) return "--";
    if (param->type == INFO)
        return crsf_value_cb(obj, data);

    return (const char *)param->name;
}

static u8 params_needed() {
    u8 count = crsf_params[0].loaded;
    for (int i=1; i < crsf_devices[device_idx].number_of_params; i++)
        count += crsf_params[i].loaded;
    return crsf_devices[device_idx].number_of_params - count;
}

static int folder_rows(int folder) {
    int count = 0;

    for (int i=0; i < crsf_devices[device_idx].number_of_params; i++)
        if (crsf_params[i].loaded
         && crsf_params[i].parent == folder
         && (Model.proto_opts[PROTO_OPTS_HIDDEN] || !crsf_params[i].hidden))
            count += 1;

    return count;
}

// Publish the edit only after it has been accepted by the local radio or TX queue.
static int apply_edit(crsf_param_t *param, crsf_param_t *edit)
{
    if (!CRSF_set_param(edit)) {
        write_error = 1;
        return 0;
    }
    if (edit->type == STRING)
        strlcpy(param->value, edit->value, param->u.string_max_len + 1);
    else {
        param->u = edit->u;
        param->value = edit->value;
        param->changed = 1;
    }
    return 1;
}

void button_press(guiObject_t *obj, const void *data)
{
    (void)obj;
    crsf_param_t *param = (crsf_param_t *)data;

    if (non_null_values(param) <= 1) return;

    crsf_param_t edit = *param;
    edit.u.text_sel = param->u.text_sel == param->min_value ? param->max_value : param->min_value;
    apply_edit(param, &edit);
}

static void command_press(guiObject_t *obj, s8 press_type, const void *data)
{
    (void)obj;

    if (press_type != -1) {
        return;
    }

    crsf_param_t *param = (crsf_param_t *)data;

    if (param->u.status == READY) {
        CRSF_send_command(param, START);
    }
}

static const char *value_textsel(guiObject_t *obj, int dir, void *data)
{
    (void)obj;
    crsf_param_t *param = (crsf_param_t *)data;
    u8 changed = 0;

    crsf_param_t edit = *param;
    edit.u.text_sel = GUI_TextSelectHelper(param->u.text_sel,
                            param->min_value, param->max_value,
                            dir, 1, 1, &changed);

    if (changed)
        apply_edit(param, &edit);
    return current_text(param);
}

static const char *value_numsel(guiObject_t *obj, int dir, void *data)
{
    (void)obj;
    crsf_param_t *param = (crsf_param_t *)data;
    u8 changed = 0;

    s32 value = (intptr_t)param->value;
    if (dir) {
        int64_t step = param->step;
        if (dir > 1 || dir < -1) step *= 10;
        int64_t v = value + (dir > 0 ? step : -step);
        value = v < param->min_value ? param->min_value : v > param->max_value ? param->max_value : v;
        changed = value != (intptr_t)param->value;
    }
    if (changed) {
        crsf_param_t edit = *param;
        edit.value = (void *)(intptr_t)value;
        if (!apply_edit(param, &edit))
            value = (intptr_t)param->value;
    }
    if (param->type == FLOAT && param->u.point > 0 && param->u.point <= 9) {
        unsigned digits = param->u.point;
        unsigned magnitude = value < 0 ? 0u - (unsigned)value : (unsigned)value;
        char *p = tempstring;
        if (value < 0) *p++ = '-';
        unsigned divisor = 1;
        for (unsigned i = 0; i < digits; ++i) divisor *= 10;
        snprintf(p, sizeof tempstring - (p - tempstring), "%u", magnitude / divisor);
        p += strlen(p);
        *p++ = '.';
        while (divisor > 1) {
            divisor /= 10;
            *p++ = '0' + magnitude / divisor % 10;
        }
        *p = 0;
    } else {
        snprintf(tempstring, sizeof tempstring, "%d", (int)value);
    }
    return tempstring;
}

static void show_page(u8 folder);
static void show_header();

static u8 param_next(u8 id)
{
    int count = crsf_devices[device_idx].number_of_params;
    if (!id || id > count) id = 1;
    for (int i = 0; i < count; ++i) {
        if (!crsf_params[id-1].loaded) return id;
        id = id == count ? 1 : id + 1;
    }
    return 0;
}

// Each remote entry owns one contiguous block starting with its name.
// Compact retained blocks in address order, including strings with embedded NULs.
static void compact_strings(void)
{
    char *scan = mp->strings;
    char *dest = scan;
    for (;;) {
        crsf_param_t *p = NULL;
        for (int i = 0; i < crsf_devices[device_idx].number_of_params; ++i) {
            crsf_param_t *q = &crsf_params[i];
            if (q->loaded && q->storage_size && q->name >= scan && (!p || q->name < p->name))
                p = q;
        }
        if (!p) break;
        scan = p->name + p->storage_size;
        size_t shift = p->name - dest;
        memmove(dest, p->name, p->storage_size);
        p->name = dest;
        if (p->type == STRING || p->type == INFO || p->type == TEXT_SELECTION)
            p->value = (char *)p->value - shift;
        if (p->s.info) p->s.info -= shift;
        if (p->max_str) p->max_str -= shift;
        dest += p->storage_size;
    }
    next_string = dest;
}

static void folder_load(u8 id)
{
    if (next_param || id > crsf_devices[device_idx].number_of_params) return;
    reset_read();
    for (int i = 0; i < crsf_devices[device_idx].number_of_params; ++i) {
        crsf_param_t *p = &crsf_params[i];
        if (p->id == id || p->parent == id)
            p->loaded = 0;
    }
    compact_strings();
    next_param = param_next(id);
    need_show_folder = id;
    show_page(id);
    if (next_param) CRSF_read_param(device_idx, next_param, 0);
}

static void folder_cb(struct guiObject *obj, s8 press_type, const void *data)
{
    (void)obj;
    if (press_type != -1) {
        return;
    }

    crsf_param_t *param = (crsf_param_t *)data;

    folder_load(param->id);
}

static void noop_press(struct guiObject *obj, s8 press_type, const void *data)
{
    (void)obj;
    (void)press_type;
    (void)data;
    return;
}

// The keyboard writes its accept/cancel result into an int. Never let it
// overwrite the first bytes of the parameter descriptor.
static int edit_accepted;
static crsf_param_t *editing;

static void stredit_done_cb(guiObject_t *obj, void *data)
{
    (void)data;
    GUI_RemoveObj(obj);
    PAGE_SetModal(0);
    if (edit_accepted) {
        crsf_param_t edit = *editing;
        edit.value = tempstring;
        if (!apply_edit(editing, &edit)) {
            show_page(current_folder);
            return;
        }
    }
    folder_load(current_folder);
}

static void stredit_cb(struct guiObject *obj, s8 press_type, const void *data)
{
    (void)obj;
    if (press_type != -1) {
        return;
    }

    crsf_param_t *param = (crsf_param_t *)data;

    if (strlen(param->value) > MAX_WRITE_STRING) return;
    editing = param;
    edit_accepted = 1;
    PAGE_SetModal(1);
    PAGE_RemoveAllObjects();
    tempstring_cpy((const char *)param->value);
    u8 limit = param->u.string_max_len;
    GUI_CreateKeyboard(&gui->keyboard, KEYBOARD_ALPHA, tempstring,
            limit > MAX_WRITE_STRING ? MAX_WRITE_STRING : limit,
            stredit_done_cb, &edit_accepted);
}

static crsf_param_t *param_by_id(int id) {
    if (id < 1 || id > crsf_devices[device_idx].number_of_params) return NULL;
    return &crsf_params[id-1];
}

static void crsf_exit_touch_cb(guiObject_t *obj, const void *data)
{
    (void)obj;
    (void)data;
    if (!next_param && !load_error && current_folder != 0) {
        crsf_param_t *p = param_by_id(current_folder);
        folder_load(p ? p->parent : 0);
    } else {
        PAGE_Pop();
    }
}

// Handle buttons
static unsigned action_cb(u32 button, unsigned flags, void *data)
{
    if (!load_error && !next_param && ((flags & BUTTON_PRESS) && !(flags & BUTTON_LONGPRESS))
     && (CHAN_ButtonIsPressed(button, BUT_EXIT)
        || CHAN_ButtonIsPressed(button, BUT_DOWN)
        || CHAN_ButtonIsPressed(button, BUT_UP)))
    {
        int idx = GUI_ScrollableGetObjRowOffset(&gui->scrollable, GUI_GetSelected());
        int absrow = (idx >> 8) + (idx & 0xff);
        crsf_param_t *param = current_param(absrow);

        if (param && param->type <= STRING && param->changed) {
            param->changed = 0;

            // ELRS does not echo parameters that are changed, or other parameters
            // that change as a consequence of a different parameter being changed.
            // As a workaround, reload folder on every update.
            folder_load(param->parent);
        }
    }

    if (!next_param && !load_error && current_folder != 0 && CHAN_ButtonIsPressed(button, BUT_EXIT)) {
        if (flags & BUTTON_RELEASE) {
            crsf_param_t *p = param_by_id(current_folder);
            folder_load(p ? p->parent : 0);
        }
        return 1;
    }
    return default_button_action_cb(button, flags, data);
}

void PAGE_CRSFDeviceEvent() {
    // update page as parameter info is received
    // until all parameters loaded
    static u8 armed_state;

    if (!device_active || load_error) return;
    if (write_error) {
        write_error = 0;
        PAGE_ShowWarning(NULL, _tr("Setting not sent. Try again."));
        return;
    }
    if (params_needed()) {
        if (need_show_folder == 255) need_show_folder = current_folder;
        show_header();
    } else {
        if (need_show_folder < 255) {
            show_page(need_show_folder);
            need_show_folder = 255;
        }
        if (elrs_info.update > 0 || armed_state != protocol_elrs_is_armed()) {
            elrs_info.update = 0;
            armed_state = protocol_elrs_is_armed();
            show_header();
        }
    }

    // commands may require interaction through dialog
    if (!next_param && command.dialog == 1) {
        command.dialog = 0;
        PAGE_CRSFdialog((void *)command.param);
    } else if (command.dialog == 2) {
        command.dialog = 0;
        PAGE_CRSFdialogClose();
    }
    if (!next_param && command.param && command.time && (CLOCK_getms() - command.time > command.param->timeout * 100)) {
        if (command.param->u.status != READY) {
            CRSF_send_command(command.param, POLL);
            command.time = CLOCK_getms();
            return;
        } else {
            PAGE_CRSFdialogClose();
            command.time = 0;
        }
    }

    if (next_param && (awaiting == IDLE || CLOCK_getms() - read_timeout >= READ_TIMEOUT_MS)) {
        if (awaiting != IDLE && ++retries > MAX_RETRIES) {
            reset_read();
            load_error = 1;
            show_page(0);
            return;
        }
        awaiting = IDLE;
        CRSF_read_param(device_idx, next_param, 0);
    }
}

// Following functions queue a CRSF message for sending

// start with crc=0
static void buf_push_crc(u8 *crc, u8 val) {
    CBUF_Push(send_buf, val);
    crsf_crc8_acc(crc, val);
}
static void buf_push_crc2(u8 *crc, u8 *crc_BA, u8 val) {
    CBUF_Push(send_buf, val);
    crsf_crc8_acc(crc, val);
    crsf_crc8_BA_acc(crc_BA, val);
}

void CRSF_ping_devices(u8 address) {
    if (CBUF_Space(send_buf) < 6) return;
    u8 crc = 0;
    CBUF_Push(send_buf, ADDR_MODULE);
    CBUF_Push(send_buf, 4);
    buf_push_crc(&crc, TYPE_PING_DEVICES);
    buf_push_crc(&crc, address);
    buf_push_crc(&crc, ADDR_RADIO);
    CBUF_Push(send_buf, crc);
}

u8 CRSF_send_model_id(u8 model_id) {
    if (CBUF_Space(send_buf) < 10) return 0;
    u8 crc = 0;
    u8 crc_BA = 0;
    CBUF_Push(send_buf, ADDR_MODULE);
    CBUF_Push(send_buf, 8);
    buf_push_crc2(&crc, &crc_BA, TYPE_COMMAND_ID);
    buf_push_crc2(&crc, &crc_BA, ADDR_MODULE);
    buf_push_crc2(&crc, &crc_BA, ADDR_RADIO);
    buf_push_crc2(&crc, &crc_BA, CRSF_SUBCOMMAND);
    buf_push_crc2(&crc, &crc_BA, COMMAND_MODEL_SELECT_ID);
    buf_push_crc2(&crc, &crc_BA, model_id);
    buf_push_crc(&crc, crc_BA);
    CBUF_Push(send_buf, crc);
    return 1;
}

u8 CRSF_speed_proposal(u32 bitrate) {
    if (CBUF_Space(send_buf) < 14) return 0;
    u8 crc = 0;
    u8 crc_BA = 0;
    CBUF_Push(send_buf, ADDR_MODULE);
    CBUF_Push(send_buf, 12);
    buf_push_crc2(&crc, &crc_BA, TYPE_COMMAND_ID);
    buf_push_crc2(&crc, &crc_BA, ADDR_MODULE);
    buf_push_crc2(&crc, &crc_BA, ADDR_RADIO);
    buf_push_crc2(&crc, &crc_BA, GENERAL_SUBCMD);
    buf_push_crc2(&crc, &crc_BA, SUBCMD_SPD_PROPOSAL);
    buf_push_crc2(&crc, &crc_BA, 0);
    buf_push_crc2(&crc, &crc_BA, bitrate >> 24);
    buf_push_crc2(&crc, &crc_BA, bitrate >> 16);
    buf_push_crc2(&crc, &crc_BA, bitrate >> 8);
    buf_push_crc2(&crc, &crc_BA, bitrate);
    buf_push_crc(&crc, crc_BA);
    CBUF_Push(send_buf, crc);
    return 1;
}

u8 CRSF_speed_response(u8 accept, usart_callback_t tx_callback) {
    if (CBUF_Space(send_buf) < 11) return 0;
    if (tx_callback) UART_TxCallback(tx_callback);
    u8 crc = 0;
    u8 crc_BA = 0;
    CBUF_Push(send_buf, ADDR_MODULE);
    CBUF_Push(send_buf, 9);
    buf_push_crc2(&crc, &crc_BA, TYPE_COMMAND_ID);
    buf_push_crc2(&crc, &crc_BA, ADDR_MODULE);
    buf_push_crc2(&crc, &crc_BA, ADDR_RADIO);
    buf_push_crc2(&crc, &crc_BA, GENERAL_SUBCMD);
    buf_push_crc2(&crc, &crc_BA, SUBCMD_SPD_RESPONSE);
    buf_push_crc2(&crc, &crc_BA, 0);
    buf_push_crc2(&crc, &crc_BA, accept ? 1 : 0);
    buf_push_crc(&crc, crc_BA);
    CBUF_Push(send_buf, crc);
    return 1;
}

u8 CRSF_command_ack(u8 cmd_id, u8 sub_cmd_id, u8 action) {
    if (CBUF_Space(send_buf) < 12) return 0;
    u8 crc = 0;
    u8 crc_BA = 0;
    CBUF_Push(send_buf, ADDR_MODULE);
    CBUF_Push(send_buf, 10);
    buf_push_crc2(&crc, &crc_BA, TYPE_COMMAND_ID);
    buf_push_crc2(&crc, &crc_BA, ADDR_MODULE);
    buf_push_crc2(&crc, &crc_BA, ADDR_RADIO);
    buf_push_crc2(&crc, &crc_BA, ACK_SUBCMD);
    buf_push_crc2(&crc, &crc_BA, cmd_id);
    buf_push_crc2(&crc, &crc_BA, sub_cmd_id);
    buf_push_crc2(&crc, &crc_BA, action ? 1 : 0);
    buf_push_crc2(&crc, &crc_BA, 0);     // optional null terminated string
    buf_push_crc(&crc, crc_BA);
    CBUF_Push(send_buf, crc);
    return 1;
}

// Request parameter info from known device
void CRSF_read_param(u8 device, u8 id, u8 chunk) {
    if (!device_active || device != device_idx || !id || id != next_param ||
        id > crsf_devices[device].number_of_params || awaiting != IDLE) return;
    if (chunk == 0) {
        received = 0;
        next_chunk = remaining = 0;
    }
    if (crsf_devices[device].address == ADDR_RADIO) {
        protocol_read_params(device_idx, crsf_params);
        next_param = 0;
        return;
    }

    // Keep a deadline even when the queue is full so the page can recover.
    read_timeout = CLOCK_getms();
    awaiting = RETRY_PENDING;
    if (CBUF_Space(send_buf) < 8) return;
    awaiting = WAITING;
    u8 crc = 0;
    CBUF_Push(send_buf, ADDR_MODULE);
    CBUF_Push(send_buf, 6);
    buf_push_crc(&crc, TYPE_SETTINGS_READ);
    buf_push_crc(&crc, crsf_devices[device].address);
    buf_push_crc(&crc, ADDR_RADIO);
    buf_push_crc(&crc, id);
    buf_push_crc(&crc, chunk);
    CBUF_Push(send_buf, crc);
}

void CRSF_get_elrs() {
    // request ELRS_info message
    if (CBUF_Space(send_buf) < 8 || (device_active && next_param)) return;
    u8 crc = 0;
    CBUF_Push(send_buf, ADDR_MODULE);
    CBUF_Push(send_buf, 6);
    buf_push_crc(&crc, TYPE_SETTINGS_WRITE);
    buf_push_crc(&crc, ADDR_MODULE);
    buf_push_crc(&crc, ADDR_RADIO);
    buf_push_crc(&crc, 0);
    buf_push_crc(&crc, 0);
    CBUF_Push(send_buf, crc);
}

static u8 param_len(crsf_param_t *param) {
        switch (param->type) {
        case UINT8:
        case INT8:
        case TEXT_SELECTION:
            return 1;
        case UINT16:
        case INT16:
            return 2;
        case FLOAT:
            return 4;
        case STRING:
            return strlen(param->value) + 1;
        case OUT_OF_RANGE:
        default:
            break;
        }
        return 0;
}

int CRSF_set_param(crsf_param_t *param) {
    if (crsf_devices[param->device].address == ADDR_RADIO) {
        protocol_set_param(param);
        return 1;
    }

    if (param->type == STRING && (!param->value || strlen(param->value) > MAX_WRITE_STRING)) return 0;
    u16 length = param_len(param) + 5;
    if ((u16)CBUF_Space(send_buf) < length+2) return 0;

    u8 crc = 0;
    CBUF_Push(send_buf, ADDR_MODULE);
    CBUF_Push(send_buf, length);
    buf_push_crc(&crc, TYPE_SETTINGS_WRITE);
    buf_push_crc(&crc, crsf_devices[param->device].address);
    buf_push_crc(&crc, ADDR_RADIO);
    buf_push_crc(&crc, param->id);

    switch (param->type) {
    case UINT8:
        buf_push_crc(&crc, (u8)(uintptr_t)param->value);
        break;
    case INT8:
        buf_push_crc(&crc, (s8)(intptr_t)param->value);
        break;
    case UINT16:
        buf_push_crc(&crc, (u16)(uintptr_t)param->value >> 8);
        buf_push_crc(&crc, (u16)(uintptr_t)param->value);
        break;
    case INT16:
        buf_push_crc(&crc, (s16)(intptr_t)param->value >> 8);
        buf_push_crc(&crc, (s16)(intptr_t)param->value);
        break;
    case FLOAT:
        buf_push_crc(&crc, (intptr_t)param->value >> 24);
        buf_push_crc(&crc, (intptr_t)param->value >> 16);
        buf_push_crc(&crc, (intptr_t)param->value >> 8);
        buf_push_crc(&crc, (intptr_t)param->value);
        break;
    case TEXT_SELECTION:
        buf_push_crc(&crc, (u8)param->u.text_sel);
        break;
    case STRING:
        for (int i = 0; i < length - 5; ++i)
            buf_push_crc(&crc, ((const u8 *)param->value)[i]);
        break;
    case OUT_OF_RANGE:
    default:
        break;
    }
    CBUF_Push(send_buf, crc);
    return 1;
}

void CRSF_send_command(crsf_param_t *param, enum cmd_status status) {
    if (CBUF_Space(send_buf) < 8) return;

    command.param = param;
    received = next_chunk = remaining = 0;

    u8 crc = 0;
    CBUF_Push(send_buf, ADDR_MODULE);
    CBUF_Push(send_buf, 6);
    buf_push_crc(&crc, TYPE_SETTINGS_WRITE);
    buf_push_crc(&crc, crsf_devices[param->device].address);
    buf_push_crc(&crc, ADDR_RADIO);
    buf_push_crc(&crc, param->id);
    buf_push_crc(&crc, status);
    CBUF_Push(send_buf, crc);

    command.time = CLOCK_getms();
}

/**************************************************************************/
// Called from CRSF protocol callback to send data if available
// Copy send data to transmit buffer. Buffer must be large enough (64 bytes)
// Return number of bytes to send. Must be complete CRSF packet.
u8 CRSF_serial_txd(u8 *buffer) {
    u8 len = CBUF_Len(send_buf);
    if (len < 2) return 0;

    unsigned pkt_size = CBUF_Get(send_buf, 1) + 2;
    if (pkt_size > TELEMETRY_RX_PACKET_SIZE || pkt_size < 4) return 0;
    if (len >= pkt_size) {
        for (unsigned i = 0; i < pkt_size; i++)
            buffer[i] = CBUF_Pop(send_buf);
        return pkt_size;
    }
    return 0;
}
/**************************************************************************/

/*****************************************************************************************/
// All parsing below runs on the main loop, never in the telemetry ISR.
static u32 parse_u32(const u8 *buffer)
{
    return ((u32)buffer[0] << 24) | (buffer[1] << 16) | (buffer[2] << 8) | buffer[3];
}

static s32 read_number(const u8 **cursor, enum data_type type)
{
    const u8 *p = *cursor;
    if (type == FLOAT) {
        *cursor += 4;
        return (s32)parse_u32(p);
    }
    if (type == INT16 || type == UINT16) {
        *cursor += 2;
        u16 v = (p[0] << 8) | p[1];
        return type == INT16 ? (s16)v : v;
    }
    ++*cursor;
    return type == INT8 ? (s8)*p : *p;
}

static void parse_device(u8* buffer, crsf_device_t *device) {
    buffer += 2;
    device->address = (u8) *buffer++;
    strlcpy(device->name, (const char *)buffer, CRSF_MAX_NAME_LEN);
    buffer += strlen((const char*)buffer) + 1;
    device->serial_number = parse_u32(buffer);
    buffer += 4;
    device->hardware_id = parse_u32(buffer);
    buffer += 4;
    device->firmware_id = parse_u32(buffer);
    buffer += 4;
    device->number_of_params = *buffer;
    buffer += 1;
    device->params_version = *buffer;
    if (device->address == ADDR_MODULE) {
        if (device->serial_number == 0x454C5253)
            protocol_module_info(MODULE_ELRS, device->firmware_id);
        else
            protocol_module_info(MODULE_OTHER, device->firmware_id);
    }
}

static void add_device(u8 *buffer, size_t len) {
    // Origin, terminated name and 14 bytes of fixed device metadata.
    if (len < 18 || !buffer[2] || buffer[2] == ADDR_RADIO || device_active) return;
    const u8 *end = memchr(buffer + 3, 0, len - 17);
    if (!end || end[13] > CRSF_MAX_PARAMS) return;
    for (int i=0; i < CRSF_MAX_DEVICES; i++) {
        if (crsf_devices[i].address == buffer[2]        //  device already in table
         || crsf_devices[i].address == 0) {             //  not found, add to table
            parse_device(buffer, &crsf_devices[i]);
            return;
        }
    }
    // no empty slot: replace deviation device if necessary
    for (int i=0; i < CRSF_MAX_DEVICES; i++) {
        if (crsf_devices[i].address == ADDR_RADIO) {
            parse_device(buffer, &crsf_devices[i]);
            return;
        }
    }
    //  no new device added if no more space in table
}

/*  ELRS flag meanings as of 17 March 2022
enum lua_Flags{
      //bit 0 and 1 are status flags, show up as the little icon in the lua top right corner
      LUA_FLAG_CONNECTED = 0,
      LUA_FLAG_STATUS1,
      //bit 2,3,4 are warning flags, change the tittle bar every 0.5s
      LUA_FLAG_MODEL_MATCH,
      LUA_FLAG_ISARMED,
      LUA_FLAG_WARNING1,
      //bit 5,6,7 are critical warning flag, block the lua screen until user confirm to suppress the warning.
      LUA_FLAG_ERROR_CONNECTED,
      LUA_FLAG_CRITICAL_WARNING1,
      LUA_FLAG_CRITICAL_WARNING2,
  };
*/
static void parse_elrs_info(u8 *buffer) {
    elrs_info_t local_info = {0};

    local_info.bad_pkts = buffer[3];                      // bad packet rate (should be 0)
    local_info.good_pkts = (buffer[4] << 8) + buffer[5];  // good packet rate (configured rate)
    // flags bit 0 indicates receiver connected
    // other bits indicate errors - error text in flags_info
    local_info.flags = buffer[6];
    strlcpy(local_info.flag_info, (const char*)&buffer[7], CRSF_MAX_NAME_LEN);  // null-terminated text of flags

    // save in global for use in UI
    local_info.update = elrs_info.update;
    if (memcmp((void*)&elrs_info, (void*)&local_info, sizeof(elrs_info_t)-CRSF_MAX_NAME_LEN)) {
        if (local_info.flag_info[0] && strncmp(local_info.flag_info, elrs_info.flag_info, CRSF_MAX_NAME_LEN)) {
            if (local_info.flags & FLAG_MMIS)
                PAGE_ShowWarning(NULL, local_info.flag_info);       // show warning dialog if model mismatch
            MUSIC_Beep("d2", 100, 100, 5);
        }

        memcpy((void*)&elrs_info, (void*)&local_info, sizeof(elrs_info_t));
        elrs_info.update += 1;
    }
}

// All fields must fit in this response, including string terminators.
// Reserve the entire block before publishing any pointers to the UI.
static int parse_entry(u8 id, int reply)
{
    const u8 *end = recv_param_buffer + received;
    if (received < 3) return 0;
    crsf_param_t *old = &crsf_params[id-1];
    crsf_param_t entry = {
        .device = device_idx, .id = id,
        .parent = recv_param_buffer[0],
        .type = recv_param_buffer[1] & 0x7f,
        .hidden = recv_param_buffer[1] >> 7,
        .child_row_idx = old->child_row_idx,
        .parent_row_idx = old->parent_row_idx,
    };
    if (entry.parent > crsf_devices[device_idx].number_of_params || entry.parent == id) return 0;
    const u8 *name = recv_param_buffer + 2;
    const u8 *nul = memchr(name, 0, end - name);
    if (!nul) return 0;
    const u8 *data = nul + 1;
    size_t name_len = data - name;
    size_t size = 0, len = 0;
    const u8 *text = data;
    if (reply && entry.type != COMMAND) return 0;

    switch (entry.type) {
    case UINT8:
    case INT8:
    case UINT16:
    case INT16:
    case FLOAT: {
        int required = entry.type == FLOAT ? 21 : entry.type <= INT8 ? 4 : 8;
        if (end - data < required) return 0;
        entry.value = (void *)(intptr_t)read_number(&data, entry.type);
        entry.min_value = read_number(&data, entry.type);
        entry.max_value = read_number(&data, entry.type);
        entry.default_value = (void *)(intptr_t)read_number(&data, entry.type);
        if (entry.min_value > entry.max_value) return 0;
        entry.step = 1;
        if (entry.type == FLOAT) {
            entry.u.point = *data++;
            entry.step = read_number(&data, FLOAT);
            if (entry.u.point > 9 || entry.step < 0) return 0;
        }
        if (data < end && *data) {
            text = data;
            nul = memchr(data, 0, end - data);
            if (!nul) return 0;
            size = len = nul - data + 1;
        }
        break;
    }
    case TEXT_SELECTION:
    case STRING:
    case INFO:
        nul = memchr(data, 0, end - data);
        if (!nul) return 0;
        size = len = nul - data + 1;
        data = nul + 1;
        if (entry.type == TEXT_SELECTION) {
            if (end - data < 4) return 0;
            entry.u.text_sel = data[0];
            entry.min_value = data[1];
            entry.max_value = data[2];
            entry.default_value = (void *)(uintptr_t)data[3];
            int choices = 1;
            for (const u8 *p = text; p < nul; ++p)
                if (*p == ';') ++choices;
            if (entry.max_value >= choices || entry.min_value > entry.max_value ||
                entry.u.text_sel > entry.max_value) return 0;
        } else if (entry.type == STRING) {
            if (data == end) return 0;
            entry.u.string_max_len = *data;
            size = *data + 1;
            if (len > size) return 0;
        }
        break;
    case COMMAND:
        if (end - data < 3) return 0;
        entry.u.status = *data++;
        entry.timeout = *data++;
        text = data;
        nul = memchr(data, 0, end - data);
        if (!nul) return 0;
        size = 40;
        len = nul - data + 1;
        if (len > size) len = size;
        break;
    case FOLDER:
        break;
    default:
        entry.type = OUT_OF_RANGE;
        entry.hidden = 1;
        break;
    }

    if (reply) {
        // Polling a command must never consume more pool space.
        if (old->type != COMMAND || !old->s.info) return 0;
        old->u.status = entry.u.status;
        old->timeout = entry.timeout;
        memcpy(old->s.info, text, len);
        old->s.info[len-1] = 0;
    } else {
        if (name_len + size > (size_t)CRSF_STRING_BYTES_AVAIL(next_string)) return -1;
        entry.storage_size = name_len + size;
        entry.name = next_string;
        memcpy(next_string, name, name_len);
        next_string += name_len;
        if (size) {
            char *dst = next_string;
            next_string += size;
            memcpy(dst, text, len);
            dst[len-1] = 0;
            if (entry.type == INFO || entry.type == TEXT_SELECTION || entry.type == STRING)
                entry.value = dst;
            else
                entry.s.info = dst;
            if (entry.type == TEXT_SELECTION) {
                for (size_t i = 0; i < len; ++i) {
                    u8 c = dst[i];
                    if (c == ';') dst[i] = 0;
                    else if (c >= 0x80) dst[i] = c == 0xc0 ? 'u' : c == 0xc1 ? 'd' : '?';
                }
            }
        }
        entry.loaded = 1;
        *old = entry;
    }
    if (entry.type == COMMAND && (reply || entry.u.status != READY)) {
        command.param = old;
        command.time = entry.u.status == PROGRESS ? CLOCK_getms() : 0;
        command.dialog = entry.u.status == READY ? 2 : 1;
        if (entry.u.status == READY) command.param = NULL;
    }
    return 1;
}

static void add_param(const u8 *buffer, size_t len)
{
    if (!device_active || load_error || len <= 5 || len > TELEMETRY_RX_PACKET_SIZE - 3 ||
        buffer[2] != crsf_devices[device_idx].address) return;
    u8 id = buffer[3], left = buffer[4];
    if (!id || id > crsf_devices[device_idx].number_of_params) return;
    int reply = !next_param;
    if (reply) {
        if (command.param != &crsf_params[id-1]) return;
    } else if (id != next_param || awaiting != WAITING) {
        return;
    }

    // The response carries chunks remaining, not the requested index.
    // Ignore repeats and gaps without cancelling the request deadline.
    if (left >= CRSF_MAX_CHUNKS || (next_chunk && left + 1 != remaining) ||
        len - 5 > sizeof recv_param_buffer - received) return;
    memcpy(recv_param_buffer + received, buffer + 5, len - 5);
    received += len - 5;
    if (left) {
        remaining = left;
        awaiting = IDLE;
        if (reply) next_param = id;
        CRSF_read_param(device_idx, id, ++next_chunk);
        return;
    }

    int result = parse_entry(id, reply || crsf_params[id-1].loaded);
    received = remaining = next_chunk = 0;
    if (!result) {
        if (!reply) awaiting = RETRY_PENDING;  // discard late fragments until retry
        return;
    }
    if (result < 0) {
        reset_read();
        load_error = 1;
        show_page(0);
        return;
    }
    awaiting = IDLE;
    retries = 0;
    next_param = param_next(id);
    if (next_param) CRSF_read_param(device_idx, next_param, 0);
}

void CRSF_serial_rcv(u8 *buffer, u8 len)
{
    if (len < 3 || len > TELEMETRY_RX_PACKET_SIZE - 3 ||
        (buffer[1] != ADDR_RADIO && buffer[1] != ADDR_BROADCAST && buffer[1] != ADDR_ELRS_LUA))
        return;
    if (buffer[0] != TYPE_DEVICE_INFO && buffer[0] != TYPE_ELRS_INFO &&
        buffer[0] != TYPE_SETTINGS_ENTRY) return;
    u8 put = __atomic_load_n(&posted, __ATOMIC_RELAXED);
    u8 capacity = sizeof pending / sizeof pending[0];
    if ((u8)(put - __atomic_load_n(&consumed, __ATOMIC_ACQUIRE)) >= capacity) return;
    struct pending_frame *frame = &pending[put % capacity];
    frame->len = len;
    memcpy(frame->data, buffer, len);
    __atomic_store_n(&posted, put + 1, __ATOMIC_RELEASE);
}

void CRSF_process_pending(void)
{
    u8 get = __atomic_load_n(&consumed, __ATOMIC_RELAXED);
    u8 stop = __atomic_load_n(&posted, __ATOMIC_ACQUIRE);
    while (get != stop) {
        struct pending_frame *frame = &pending[get % (sizeof pending / sizeof pending[0])];
        u8 *buffer = frame->data;
        switch (buffer[0]) {
        case TYPE_DEVICE_INFO:
            add_device(buffer, frame->len);
            break;
        case TYPE_ELRS_INFO:
            if (frame->len >= 8 && memchr(buffer + 7, 0, frame->len - 7))
                parse_elrs_info(buffer);
            break;
        case TYPE_SETTINGS_ENTRY:
            add_param(buffer, frame->len);
            break;
        }
        __atomic_store_n(&consumed, ++get, __ATOMIC_RELEASE);
    }
    protocol_crsf_background();
}

#endif
