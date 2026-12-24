/*
 * Headless Devo 8S DeviationTX firmware host driver.
 * Runs the real DeviationTX firmware C code without FLTK/X11,
 * streaming the 320x240 RGB24 LCD framebuffer over stdout (binary frames)
 * and reading button/touch events from stdin (newline-delimited ASCII).
 *
 * Frame protocol on stdout:
 *   4 bytes: magic "DV8F"
 *   4 bytes: uint32_t little-endian payload size (320 * 240 * 3 = 230400)
 *   N bytes: raw RGB24 pixels (top-to-bottom, left-to-right)
 *
 * Input protocol on stdin:
 *   B <EXIT|UP|DOWN|DN|ENTER|ENT|RIGHT|R|LEFT|L> <0|1>
 *   T <0|1> <x> <y>
 *   F            (force immediate frame send)
 *   S            (save model & tx config)
 *   Q            (save & exit)
 */

#define _POSIX_C_SOURCE 200809L

#include <errno.h>
#include <fcntl.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <io.h>
#else
#include <poll.h>
#endif
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define USE_OWN_PRINTF 0

#include "common.h"
#include "config/tx.h"
#include "fltk.h"
#include "mixer.h"

struct Gui gui;
volatile mixsync_t mixer_sync;

extern void EventLoop(void *);
extern volatile u8 priority_ready;
#ifdef HAS_LCD_INIT
extern void _lcd_init(void);
#endif

static int frame_fd = -1;
static int frame_dirty = 0;
static u32 last_frame_sent_ms = 0;

static u16 (*timer_callback)(void) = NULL;
static u32 msec_cbtime[NUM_MSEC_CALLBACKS];
static u8 timer_enable = 0;

static struct timespec start_ts;
static int start_ts_init = 0;

static struct {
    s32 xscale;
    s32 yscale;
    s32 xoffset;
    s32 yoffset;
} calibration = {0x10000, 0x10000, 0, 0};

__attribute__((constructor))
static void init_stdio_channels(void) {
#ifdef _WIN32
    frame_fd = _dup(_fileno(stdout));
    if (frame_fd >= 0) {
        _setmode(frame_fd, _O_BINARY);
        _dup2(_fileno(stderr), _fileno(stdout));
        setvbuf(stderr, NULL, _IONBF, 0);
        setvbuf(stdout, NULL, _IONBF, 0);
    }
    _setmode(_fileno(stdin), _O_BINARY);
#else
    frame_fd = dup(STDOUT_FILENO);
    if (frame_fd >= 0) {
        dup2(STDERR_FILENO, STDOUT_FILENO);
        setvbuf(stderr, NULL, _IOLBF, 0);
        setvbuf(stdout, NULL, _IOLBF, 0);
    }
    clock_gettime(CLOCK_MONOTONIC, &start_ts);
    start_ts_init = 1;
#endif
}

static int write_all(int fd, const void *buf, size_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    while (len > 0) {
#ifdef _WIN32
        int n = _write(fd, p, (unsigned int)len);
#else
        ssize_t n = write(fd, p, len);
#endif
        if (n < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        if (n == 0) return -1;
        p += (size_t)n;
        len -= (size_t)n;
    }
    return 0;
}

static void emit_frame(int force) {
    if (frame_fd < 0) return;
    u32 now = CLOCK_getms();
    if (!force) {
        if (!frame_dirty) return;
        if (now - last_frame_sent_ms < 16) return;
    }
    frame_dirty = 0;
    last_frame_sent_ms = now;

    uint32_t payload_len = (uint32_t)(IMAGE_X * IMAGE_Y * 3);
    uint8_t header[8];
    header[0] = 'D';
    header[1] = 'V';
    header[2] = '8';
    header[3] = 'F';
    header[4] = (uint8_t)(payload_len & 0xff);
    header[5] = (uint8_t)((payload_len >> 8) & 0xff);
    header[6] = (uint8_t)((payload_len >> 16) & 0xff);
    header[7] = (uint8_t)((payload_len >> 24) & 0xff);

    if (write_all(frame_fd, header, sizeof(header)) < 0 ||
        write_all(frame_fd, gui.image, payload_len) < 0) {
        _exit(0);
    }
}

static u32 button_name_to_mask(const char *name) {
    if (strcmp(name, "EXIT") == 0) return CHAN_ButtonMask(BUT_EXIT);
    if (strcmp(name, "UP") == 0) return CHAN_ButtonMask(BUT_UP);
    if (strcmp(name, "DOWN") == 0 || strcmp(name, "DN") == 0) return CHAN_ButtonMask(BUT_DOWN);
    if (strcmp(name, "ENTER") == 0 || strcmp(name, "ENT") == 0) return CHAN_ButtonMask(BUT_ENTER);
    if (strcmp(name, "RIGHT") == 0 || strcmp(name, "R") == 0) return CHAN_ButtonMask(BUT_RIGHT);
    if (strcmp(name, "LEFT") == 0 || strcmp(name, "L") == 0) return CHAN_ButtonMask(BUT_LEFT);
    return 0;
}

static void handle_command_line(char *line) {
    if (!line[0]) return;

    if (line[0] == 'B' && line[1] == ' ') {
        char name[32];
        int pressed = 0;
        if (sscanf(line + 2, "%31s %d", name, &pressed) == 2) {
            u32 mask = button_name_to_mask(name);
            if (mask) {
                if (pressed) {
                    gui.buttons |= mask;
                } else {
                    gui.buttons &= ~mask;
                }
            }
        }
    } else if (line[0] == 'T' && line[1] == ' ') {
        int down = 0, x = 0, y = 0;
        if (sscanf(line + 2, "%d %d %d", &down, &x, &y) == 3) {
            if (x < 0) x = 0;
            if (x >= LCD_WIDTH) x = LCD_WIDTH - 1;
            if (y < 0) y = 0;
            if (y >= LCD_HEIGHT) y = LCD_HEIGHT - 1;
            gui.mousex = (u16)x;
            gui.mousey = (u16)y;
            gui.mouse = down ? 1 : 0;
        }
    } else if (line[0] == 'F') {
        emit_frame(1);
    } else if (line[0] == 'S') {
        CONFIG_SaveModelIfNeeded();
        CONFIG_SaveTxIfNeeded();
    } else if (line[0] == 'Q') {
        CONFIG_SaveModelIfNeeded();
        CONFIG_SaveTxIfNeeded();
        exit(0);
    }
}

static char stdin_buf[1024];
static size_t stdin_len = 0;

static void poll_stdin(int timeout_ms) {
#ifdef _WIN32
    HANDLE hStdin = GetStdHandle(STD_INPUT_HANDLE);
    DWORD avail = 0;
    if (!PeekNamedPipe(hStdin, NULL, 0, NULL, &avail, NULL)) {
        DWORD err = GetLastError();
        if (err == ERROR_BROKEN_PIPE || err == ERROR_HANDLE_EOF) {
            exit(0);
        }
        Sleep((DWORD)timeout_ms);
        return;
    }
    if (avail == 0) {
        Sleep((DWORD)timeout_ms);
        return;
    }
    if (stdin_len >= sizeof(stdin_buf) - 1) {
        stdin_len = 0;
    }
    DWORD to_read = (DWORD)(sizeof(stdin_buf) - 1 - stdin_len);
    if (avail < to_read) to_read = avail;
    DWORD nread = 0;
    if (!ReadFile(hStdin, stdin_buf + stdin_len, to_read, &nread, NULL) || nread == 0) {
        if (GetLastError() == ERROR_BROKEN_PIPE || nread == 0) exit(0);
        return;
    }
    ssize_t n = (ssize_t)nread;
#else
    struct pollfd pfd;
    pfd.fd = STDIN_FILENO;
    pfd.events = POLLIN;
    pfd.revents = 0;

    int rc = poll(&pfd, 1, timeout_ms);
    if (rc <= 0) return;

    if (pfd.revents & (POLLHUP | POLLERR | POLLNVAL)) {
        if (!(pfd.revents & POLLIN)) {
            exit(0);
        }
    }

    if (!(pfd.revents & POLLIN)) return;

    if (stdin_len >= sizeof(stdin_buf) - 1) {
        stdin_len = 0;
    }
    ssize_t n = read(STDIN_FILENO, stdin_buf + stdin_len, sizeof(stdin_buf) - 1 - stdin_len);
    if (n <= 0) {
        if (n == 0) exit(0);
        return;
    }
#endif
    {
        stdin_len += (size_t)n;
        stdin_buf[stdin_len] = '\0';

        char *start = stdin_buf;
        char *nl = NULL;
        while ((nl = strchr(start, '\n')) != NULL) {
            *nl = '\0';
            if (nl > start && *(nl - 1) == '\r') {
                *(nl - 1) = '\0';
            }
            handle_command_line(start);
            start = nl + 1;
        }
        size_t rem = (size_t)(stdin_buf + stdin_len - start);
        if (rem > 0 && start != stdin_buf) {
            memmove(stdin_buf, start, rem);
        }
        stdin_len = rem;
    }
}

static void run_timers(void) {
    u32 now = CLOCK_getms();

    if (timer_callback && (timer_enable & (1 << TIMER_ENABLE)) &&
        (s32)(now - msec_cbtime[TIMER_ENABLE]) >= 0) {
        u16 us = timer_callback();
        if (us > 0) {
            msec_cbtime[TIMER_ENABLE] = now + (us >= 1000 ? us / 1000 : 1);
        }
    }
    if ((timer_enable & (1 << MEDIUM_PRIORITY)) &&
        (s32)(now - msec_cbtime[MEDIUM_PRIORITY]) >= 0) {
        MIXER_CalcChannels();
        priority_ready |= (1 << MEDIUM_PRIORITY);
        msec_cbtime[MEDIUM_PRIORITY] = now + MEDIUM_PRIORITY_MSEC;
    }
    if ((timer_enable & (1 << LOW_PRIORITY)) &&
        (s32)(now - msec_cbtime[LOW_PRIORITY]) >= 0) {
        priority_ready |= (1 << LOW_PRIORITY);
        msec_cbtime[LOW_PRIORITY] = now + LOW_PRIORITY_MSEC;
    }
}

void set_stick_positions(void) {
    gui.throttle = 5;
    gui.elevator = 5;
    gui.aileron  = 5;
    gui.rudder   = 5;
    switch (Transmitter.mode) {
    case MODE_1:
    case MODE_3:
        gui.throttle = 0;
        break;
    case MODE_2:
    case MODE_4:
        gui.elevator = 0;
        break;
    }
    gui.aux2 = 5;
    gui.aux3 = 5;
    gui.aux4 = 5;
    gui.aux5 = 5;
    gui.aux6 = 5;
    gui.aux7 = 5;
}

void LCD_Init(void) {
    memset(&gui, 0, sizeof(gui));
    gui.last_redraw = CLOCK_getms();
    gui.init = 1;
#ifdef HAS_LCD_INIT
    _lcd_init();
#endif
}

struct touch SPITouch_GetCoords(void) {
    struct touch t = {gui.mousex, gui.mousey, 0, 0};
    return t;
}

int SPITouch_IRQ(void) {
    return gui.mouse;
}

void LCD_DrawStart(unsigned int x0, unsigned int y0, unsigned int x1, unsigned int y1, enum DrawDir dir) {
    gui.xstart = (u16)x0;
    gui.ystart = (u16)y0;
    gui.xend   = (u16)x1;
    gui.yend   = (u16)y1;
    gui.x = (u16)x0;
    if (dir == DRAW_NWSE) {
        gui.y = (u16)y0;
        gui.dir = 1;
    } else if (dir == DRAW_SWNE) {
        gui.y = (u16)y1;
        gui.dir = -1;
    }
}

void LCD_DrawStop(void) {
    frame_dirty = 1;
}

void LCD_DrawPixelXY(unsigned int x, unsigned int y, unsigned int color) {
    gui.xstart = (u16)x;
    gui.x = (u16)x;
    gui.y = (u16)y;
    LCD_DrawPixel(color);
    frame_dirty = 1;
}

void LCD_ForceUpdate(void) {
    emit_frame(0);
}

u32 ScanButtons(void) {
    return gui.buttons;
}

int PWR_CheckPowerSwitch(void) {
    return gui.powerdown;
}

void PWR_Shutdown(void) {
    exit(0);
}

u32 ReadFlashID(void) {
    return 0;
}

void SPITouch_Calibrate(s32 xscale, s32 yscale, s32 xoff, s32 yoff) {
    calibration.xscale = xscale;
    calibration.yscale = yscale;
    calibration.xoffset = xoff;
    calibration.yoffset = yoff;
}

void CLOCK_Init(void) {
    timer_callback = NULL;
    timer_enable = 0;
}

void CLOCK_StartTimer(unsigned us, u16 (*cb)(void)) {
    timer_callback = cb;
    msec_cbtime[TIMER_ENABLE] = CLOCK_getms() + (us >= 1000 ? us / 1000 : 1);
    timer_enable |= (1 << TIMER_ENABLE);
}

void CLOCK_StopTimer(void) {
    timer_enable &= ~(1 << TIMER_ENABLE);
}

void CLOCK_SetMsecCallback(int cb, u32 msec) {
    msec_cbtime[cb] = CLOCK_getms() + msec;
    timer_enable |= (1 << cb);
}

void CLOCK_ClearMsecCallback(int cb) {
    timer_enable &= ~(1 << cb);
}

void CLOCK_RunMixer(void) {}
void CLOCK_StartMixer(void) {}

u32 CLOCK_getms(void) {
#ifdef _WIN32
    static ULONGLONG start_ms = 0;
    if (!start_ms) {
        start_ms = GetTickCount64();
    }
    return (u32)(1000 + (GetTickCount64() - start_ms));
#else
    struct timespec now;
    if (!start_ts_init) {
        clock_gettime(CLOCK_MONOTONIC, &start_ts);
        start_ts_init = 1;
    }
    clock_gettime(CLOCK_MONOTONIC, &now);
    int64_t sec = (int64_t)(now.tv_sec - start_ts.tv_sec);
    int64_t nsec = (int64_t)(now.tv_nsec - start_ts.tv_nsec);
    return (u32)(1000 + sec * 1000 + nsec / 1000000);
#endif
}

void PWR_Sleep(void) {
    poll_stdin(5);
    run_timers();
    emit_frame(0);
}

void start_event_loop(void) {
    emit_frame(1);
    for (;;) {
        poll_stdin(5);
        run_timers();
        if (priority_ready) {
            EventLoop(NULL);
        }
        emit_frame(0);
    }
}
