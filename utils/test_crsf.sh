#!/bin/sh
set -eu
cd "$(dirname "$0")/../src"
out=$(mktemp)
trap 'rm -f "$out"' EXIT
gcc -DEMULATOR=0 -I. -Itarget/drivers/filesystems -Itarget/tx/devo/emu_devo8 \
    -Igui/320x240x16 -Ipages/320x240x16 -ffunction-sections -fdata-sections \
    -Wl,--gc-sections -funsigned-char -fsanitize=address,undefined \
    -fno-sanitize-recover=all -O1 -g -no-pie ../utils/test_crsf.c misc/printf.c telemetry.c buttons.c \
    pages/320x240x16/batcalib_page.c pages/320x240x16/telemtest_page.c -o "$out"
"$out"
