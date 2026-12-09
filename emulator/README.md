# Devo8 Transmitter Emulator

Web emulator of the Walkera Devo8 RC transmitter running the Deviation firmware UI, in the
"4in1 multi-module + CRSF module on UART1, both installed" configuration.

Live build: https://devo8-emulator-73p7.zai-ai.site

Reference source: https://github.com/saydals/devo8s (Deviation firmware, devo8 target).
All firmware behavior ported from that repository:

- CRSF frame builder ported from `src/protocol/crsf_uart.c`: `0xEE` sync, 16 channels
  x 11 bit packed, CRC8 poly `0xD5`, 250 Hz, ELRS Arm extension via virtual channel.
  Telemetry parsing ported from `processCrossfireTelemetryFrame` including the
  `_get_value_str` display quirks (values sent in 0.1 V / 0.1 A units).
- 4in1 protocol table (61 protocols) from `src/protocol/protocol.h` with per-protocol
  options and the CRSF option list (Bit Rate / Show Hidden / ELRS Arm / Duplex).
- Menu tree and page layout from `src/pages/320x240x16/pagelist.h`, `menus.c`,
  `model_page.c`, `telemtest_page.c`, `chantest_page.c` and
  `fs/common/layout/default.ini`.
- LCD rendering uses the firmware's real BDF fonts (15normal, 23bold) and media bitmaps
  (background, arrows, icons, splash) converted from `fs/320x240x16/media`.

## Controls

- Panel buttons navigate every menu and settings page (mouse click, or keyboard:
  arrow keys / Enter / Esc). Sticks and switches are display only, per spec.
- Channel Panel: CH1-CH16 plus virtual channels 1-10 sliders feed the CRSF stream.
- UART1 monitor: live hex dump and decoded CRSF frames.
- ELRS Link chart: LQI / RSSI / voltage / current telemetry over time.
- Module Bay: SPI1 (4in1, PA5/6/7) and UART1 (CRSF, PA9/PA10, half/full duplex) status.
- State (models, settings, channels) persists in browser localStorage.

## Run locally

```bash
npm install
npm run dev                      # dev server, http://localhost:3000
NEXT_EXPORT=1 npx next build     # static export into ./out
```

## Layout

- `app/` Next.js app router entry (client-only page)
- `components/` Transmitter (LCD + buttons), Dashboard, ChannelPanel, UartMonitor,
  LinkGraph, ModuleBay
- `lib/crsf.ts` CRSF frame builders (RC data, arm extension, telemetry)
- `lib/engine.ts` page-stack navigation, 250 Hz CRSF loop, virtual ELRS telemetry
- `lib/telemetry.ts` telemetry decode and Deviation-style formatting
- `lib/protocols.ts` 4in1 protocol table and options
- `lib/lcd.ts` + `lib/pagedraw.ts` 320x240 canvas LCD with real firmware fonts and media
- `public/fonts/`, `public/media/` converted firmware assets
