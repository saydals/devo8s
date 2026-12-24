CC := gcc
SDIR := ../../src
ifeq ($(OS),Windows_NT)
ODIR := objs_win
OUT := emu_devo8_headless.exe
else
ODIR := objs
OUT := emu_devo8_headless
endif

SCREENSIZE := 320x240x16

SRC_C := \
	$(wildcard $(SDIR)/*.c) \
	$(wildcard $(SDIR)/misc/*.c) \
	$(wildcard $(SDIR)/screen/*.c) \
	$(wildcard $(SDIR)/screen/$(SCREENSIZE)/*.c) \
	$(wildcard $(SDIR)/gui/*.c) \
	$(wildcard $(SDIR)/pages/$(SCREENSIZE)/*.c) \
	$(wildcard $(SDIR)/pages/$(SCREENSIZE)/standard/*.c) \
	$(wildcard $(SDIR)/pages/$(SCREENSIZE)/advanced/*.c) \
	$(wildcard $(SDIR)/config/*.c) \
	$(wildcard $(SDIR)/protocol/*.c) \
	$(wildcard $(SDIR)/protocol/spi/*.c) \
	$(wildcard $(SDIR)/target/tx/devo/emu_devo8/*.c) \
	$(wildcard $(SDIR)/target/drivers/mcu/emu/*.c) \
	$(wildcard $(SDIR)/target/drivers/filesystems/*.c) \
	$(SDIR)/target/drivers/display/emu/emu_color.c

# Exclude any test files if present
SRC_C := $(filter-out $(SDIR)/target/drivers/mcu/emu/fltk%, $(SRC_C))

LOCAL_SRC_C := headless_emu.c

OBJS := $(addprefix $(ODIR)/, $(notdir $(SRC_C:.c=.o))) $(ODIR)/headless_emu.o

VPATH := $(sort $(dir $(SRC_C))) .

CFLAGS := \
	-O2 -g \
	-std=gnu99 \
	-Wall -Wextra -Wno-unused-parameter \
	-DEMULATOR=USE_NATIVE_FS \
	-DNO_SOUND \
	-DSTATUS_SCREEN \
	-DBUILDTYPE_DEV \
	-DBUILD_TYPE=0 \
	-DFILESYSTEM_DIR="\".\"" \
	-DHGVERSION="\"devo8s-emu\"" \
	-I$(SDIR) \
	-I$(SDIR)/target/tx/devo/emu_devo8 \
	-I$(SDIR)/target/drivers/mcu/emu \
	-I$(SDIR)/target/drivers/filesystems \
	-I$(SDIR)/gui/$(SCREENSIZE) \
	-I$(SDIR)/pages/$(SCREENSIZE)

LDFLAGS := -lm

.PHONY: all clean

all: $(OUT)

$(ODIR):
ifeq ($(OS),Windows_NT)
	if not exist "$(ODIR)" mkdir "$(ODIR)"
else
	mkdir -p $(ODIR)
endif

$(ODIR)/%.o: %.c | $(ODIR)
	$(CC) $(CFLAGS) -c $< -o $@

$(OUT): $(OBJS)
	$(CC) $(OBJS) $(LDFLAGS) -o $@

clean:
ifeq ($(OS),Windows_NT)
	if exist "$(ODIR)" rmdir /s /q "$(ODIR)"
	if exist "$(OUT)" del /q "$(OUT)"
else
	rm -rf $(ODIR) $(OUT)
endif
