/**
 * Page layout builders — coordinates ported from the Deviation devo8 sources:
 *  - main page:      src/pages/320x240x16/main_page.c + fs/common/layout/default.ini
 *  - menus:          src/pages/320x240x16/menus.c (HEADER_HEIGHT 37, LINE_SPACE 29)
 *  - model setup:    src/pages/320x240x16/model_page.c (COL1 8 / COL2 136 / ROW1 44)
 *  - protocol opts:  src/pages/320x240x16/model_config.c PAGE_ModelProtoInit
 *  - telemetry mon:  src/pages/320x240x16/telemtest_page.c crsf_layout
 *  - channel mon:    src/pages/320x240x16/chantest_page.c (SEPARATION 32)
 */

import { DrawOp, Rect } from './lcd';
import { Engine, MAIN_MENU_ITEMS, MODEL_MENU_ITEMS, TX_MENU_ITEMS } from './engine';
import { protocolById } from './protocols';
import { T, GPS_KEYS, telemShortName, telemValueStr } from './telemetry';

const MODEL_TYPES = ['Helicopter', 'Airplane', 'Multirotor'];
const PPMIN_VALUES = ['None', 'Channel', 'Stick', 'Extend'];
const FILE_STATES = ['Load...', 'Copy To...', 'Template..', 'Reset'];
const STD_POWERS = ['100uW', '300uW', '1mW', '3mW', '10mW', '30mW', '100mW', '150mW'];
const NRF_POWERS = ['1mW', '6mW', '25mW', '100mW'];

export interface PageView {
  ops: DrawOp[];
  focusRects: Rect[];
}

export function buildPage(eng: Engine): PageView {
  const page = eng.page;
  switch (page.id) {
    case 'splash':
      return drawSplash();
    case 'main':
      return drawMain(eng);
    case 'menu':
      return drawMenu(eng, 'Main menu', MAIN_MENU_ITEMS.map((i) => i.name));
    case 'modelmnu':
      return drawMenu(eng, 'Model menu', MODEL_MENU_ITEMS.map((i) => i.name));
    case 'txmnu':
      return drawMenu(eng, 'Transmitter menu', TX_MENU_ITEMS.map((i) => i.name));
    case 'model':
      return drawModelSetup(eng);
    case 'protocfg':
      return drawProtoOpts(eng);
    case 'typecfg':
      return drawSimplePage({
        title: 'Helicopter',
        rows: [
          { label: 'SwashType', value: '1 Servo 90' },
          { label: 'ELE Inv', value: 'Normal' },
          { label: 'AIL Inv', value: 'Normal' },
          { label: 'COL Inv', value: 'Normal' },
          { label: 'ELE Mix', value: '0' },
          { label: 'AIL Mix', value: '0' },
          { label: 'COL Mix', value: '0' },
        ],
      });
    case 'traincfg':
      return drawSimplePage({
        title: 'PPMIn Cfg (Extend)',
        rows: [
          { label: 'Num Channels', value: '8' },
          { label: 'Center PW', value: '1500' },
          { label: 'Delta PW', value: '500' },
        ],
        note: 'Trainer PPM-In is not active in the emulator.',
      });
    case 'chanmon':
      return drawChannelMonitor(eng);
    case 'telemon':
      return drawTelemetryMonitor(eng);
    case 'txcfg':
      return drawTxConfig(eng);
    case 'bind':
      return drawBind(eng);
    case 'simple':
    default:
      return drawSimplePage(page.simple ?? { title: '', rows: [] });
  }
}

// ---------------------------------------------------------------- header
function header(title: string): DrawOp[] {
  return [
    { op: 'image', file: 'exit', x: 0, y: 0, w: 32, h: 31 },
    { op: 'label', x: 40, y: 10, w: 280, h: 18, text: title, font: 'n', color: '#FFFFFF', align: 'l' },
  ];
}

// ---------------------------------------------------------------- splash
function drawSplash(): PageView {
  return {
    ops: [
      { op: 'rect', x: 0, y: 0, w: 320, h: 240, color: '#000000', width: 400 },
      { op: 'image', file: 'splash', x: 25, y: 42, w: 270, h: 156 },
    ],
    focusRects: [],
  };
}

// ---------------------------------------------------------------- main page
function drawMain(eng: Engine): PageView {
  const ops: DrawOp[] = [];
  const m = eng.model;

  // battery (mV) — voltage_cb format "%2d.%02dV"
  const batt = eng.txBatteryMv;
  const battStr = `${Math.floor(batt / 1000)}.${String(Math.floor((batt % 1000) / 10)).padStart(2, '0')}V`;
  const battColor = batt < eng.txAlarm ? '#FF0000' : '#B5FF00';

  // model icon (noicon 96x96)
  ops.push({ op: 'image', file: 'noicon', x: 206, y: 40, w: 96, h: 96 });
  // model name — centered, white
  ops.push({ op: 'label', x: 96, y: 8, w: 128, h: 24, text: m.name, font: 'n', color: '#FFFFFF', align: 'c' });
  // battery label
  ops.push({ op: 'label', x: 275, y: 10, w: 45, h: 20, text: battStr, font: 'n', color: battColor, align: 'l' });
  // tx power image (48x24, index tx_power)
  ops.push({ op: 'image', file: 'txpower', x: 225, y: 4, w: 48, h: 24, sx: 48 * m.txPower, sy: 0 });

  // trims (default.ini): V-trim 133/183,75 10x140; H-trim 6/191,220 125x10
  ops.push({ op: 'vtrim', x: 133, y: 75, w: 10, h: 140, value: 0 });
  ops.push({ op: 'vtrim', x: 183, y: 75, w: 10, h: 140, value: 0 });
  ops.push({ op: 'htrim', x: 6, y: 220, w: 125, h: 10, value: 0 });
  ops.push({ op: 'htrim', x: 191, y: 220, w: 125, h: 10, value: 0 });

  // Big-box: Ch3 (throttle %) — 23bold black on white fill
  const thr = Math.round(eng.channels[2] / 100); // RANGE_TO_PCT
  ops.push({ op: 'label', x: 9, y: 40, w: 113, h: 39, text: `${thr}`, font: 'b', color: '#000000', bg: '#FFFFFF', align: 'c' });
  // Big-box: Timer1
  ops.push({ op: 'label', x: 9, y: 90, w: 113, h: 39, text: timerStr(eng.timer1Ms), font: 'b', color: '#000000', bg: '#FFFFFF', align: 'c' });
  // Small-box: Timer2
  ops.push({ op: 'label', x: 9, y: 150, w: 113, h: 24, text: timerStr(0), font: 'n', color: '#000000', bg: '#FFFFFF', align: 'c' });

  // bargraphs Ch1..Ch4 (10x59 at 205/235/265/295,150)
  for (let i = 0; i < 4; i++) {
    ops.push({ op: 'vbar', x: 205 + i * 30, y: 150, w: 10, h: 59, value: eng.channels[i] / 100, min: -100, max: 100 });
  }

  // toggles (static switch icons, default.ini entries)
  const toggles: { x: number; y: number; icons: [number, number] }[] = [
    { x: 130, y: 38, icons: [64, 128] },
    { x: 168, y: 38, icons: [65, 129] },
    { x: 147, y: 76, icons: [66, 0] },
    { x: 147, y: 115, icons: [67, 0] },
    { x: 147, y: 153, icons: [68, 0] },
    { x: 147, y: 192, icons: [71, 0] },
  ];
  for (const tg of toggles) {
    const idx = tg.icons[0];
    const fnum = idx >> 6;
    const off = idx & 0x3f;
    ops.push({ op: 'image', file: `toggle${fnum}`, x: tg.x, y: tg.y, w: 32, h: 31, sx: off * 32, sy: 0 });
  }

  return { ops, focusRects: [] };
}

function timerStr(ms: number): string {
  const s = Math.floor(ms / 1000);
  const mm = Math.floor(s / 60);
  const ss = s % 60;
  return `${String(mm).padStart(2, '0')}:${String(ss).padStart(2, '0')}`;
}

// ---------------------------------------------------------------- menus
function drawMenu(eng: Engine, title: string, items: string[]): PageView {
  const ops: DrawOp[] = header(title);
  const focusRects: Rect[] = [];
  const sel = eng.selIdx < 0 ? 0 : eng.selIdx;
  const lineSpace = 29;
  const top = 37;
  const visible = Math.floor((240 - top) / lineSpace); // 7 rows
  const first = Math.max(0, sel - (visible - 1));
  const y0 = top + 8;

  for (let r = 0; r < visible && first + r < items.length; r++) {
    const i = first + r;
    const y = y0 + r * lineSpace;
    ops.push({ op: 'label', x: 0, y, w: 16, h: 20, text: `${i + 1}.`, font: 'n', align: 'l' });
    ops.push({ op: 'label', x: 20, y, w: 280, h: 20, text: items[i], font: 'n', align: 'l' });
    focusRects.push({ x: 18, y: y - 2, w: 284, h: 24 });
  }
  // scrollbar when needed
  if (items.length > visible) {
    const trackH = 240 - top - 4;
    ops.push({ op: 'rect', x: 312, y: top + 2, w: 6, h: trackH, color: '#555555', width: 1 });
    const thumbH = Math.max(12, Math.round((trackH * visible) / items.length));
    const thumbY = top + 2 + Math.round((trackH - thumbH) * (first / (items.length - visible)));
    ops.push({ op: 'rect', x: 312, y: thumbY, w: 6, h: thumbH, color: '#CCCCCC', width: 6 });
  }
  return { ops, focusRects };
}

// ---------------------------------------------------------------- model setup
function drawModelSetup(eng: Engine): PageView {
  const m = eng.model;
  const p = protocolById(m.protocol);
  const ops: DrawOp[] = header('Model setup');
  const focusRects: Rect[] = [];

  const L = (x: number, y: number, text: string) =>
    ops.push({ op: 'label', x, y, w: 128, h: 18, text, font: 'n', align: 'l' });
  const TS = (y: number, text: string, arrows = true) => {
    ops.push({ op: 'textsel', x: 136, y, w: 96, text, arrows });
    focusRects.push({ x: 134, y: y - 2, w: 100, h: 20 });
  };
  const BTN = (x: number, y: number, w: number, text: string) => {
    ops.push({ op: 'button', x, y, w, h: 16, text });
    focusRects.push({ x: x - 1, y: y - 2, w: w + 2, h: 20 });
  };

  // row 44: File
  L(8, 46, 'File');
  TS(44, FILE_STATES[eng.fileState % 4]);
  // row 64: Mixer GUI
  L(8, 66, 'Mixer GUI');
  TS(64, m.mixerMode === 0 ? 'Standard' : 'Advanced');
  // row 84: Model name + Icon
  L(8, 86, 'Model name');
  BTN(136, 84, 96, m.name);
  BTN(236, 84, 64, 'Icon');
  // row 104: Model type
  L(8, 106, 'Model type');
  TS(104, MODEL_TYPES[m.type]);
  // row 128: PPM In
  L(8, 130, 'PPM In');
  TS(128, PPMIN_VALUES[m.ppmIn]);
  // row 148: Protocol
  L(8, 150, 'Protocol');
  TS(148, p.name, !!p.opts);
  // row 168: # Channels
  L(8, 170, '# Channels');
  TS(168, String(m.numChannels));
  // row 192: Tx power
  L(8, 194, 'Tx power');
  const powerStr = powerLabel(eng);
  TS(192, powerStr, !!powerStr && powerStr !== 'Default');
  // row 212: Fixed ID + Bind
  L(8, 214, 'Fixed ID');
  BTN(136, 212, 96, m.fixedId === 0 ? 'None' : String(m.fixedId));
  BTN(236, 212, 64, 'Bind');

  return { ops, focusRects };
}

function powerLabel(eng: Engine): string {
  const m = eng.model;
  const p = protocolById(m.protocol);
  if (p.module === 'TX_MODULE_LAST') return 'Default';
  if (p.module === 'R9M') return ['10/25mW', '100/25mW', '500/500', 'Auto/200'][m.txPower % 4];
  if (p.module === 'NRF24L01') return NRF_POWERS[m.txPower % 4];
  if (p.module === 'A7105') return STD_POWERS[m.txPower % 7];
  return STD_POWERS[m.txPower % 8];
}

// ---------------------------------------------------------------- protocol options
function drawProtoOpts(eng: Engine): PageView {
  const m = eng.model;
  const p = protocolById(m.protocol);
  const ops: DrawOp[] = header(p.name);
  const focusRects: Rect[] = [];
  if (!p.opts) return { ops, focusRects };
  p.opts.forEach((o, i) => {
    const y = 44 + i * 24;
    ops.push({ op: 'label', x: 8, y: y + 2, w: 128, h: 18, text: o.label, font: 'n', align: 'l' });
    let text: string;
    if (o.numeric) {
      text = String(m.protoOpts[i] ?? 0);
    } else {
      text = o.choices[m.protoOpts[i] ?? 0] ?? o.choices[0];
    }
    ops.push({ op: 'textsel', x: 136, y, w: 96, text, arrows: true });
    focusRects.push({ x: 134, y: y - 2, w: 100, h: 20 });
  });
  return { ops, focusRects };
}

// ---------------------------------------------------------------- channel monitor
function drawChannelMonitor(eng: Engine): PageView {
  const ops: DrawOp[] = header('Channel monitor');
  const m = eng.model;
  const n = Math.min(16, m.numChannels);
  // layout per chantest_page.c: 16 bars → two rows of 8, offset 43, sep 32
  const offset = 43;
  const sep = 32;
  const height = 70;
  for (let i = 0; i < n; i++) {
    const row = i < 8 ? 0 : 1;
    const x = offset + sep * (i - row * 8);
    if (row === 0) {
      ops.push({ op: 'label', x: x - 11, y: 32, w: 32, h: 19, text: `Ch${i + 1}`, font: 'n', align: 'l' });
      ops.push({ op: 'vbar', x, y: 52, w: 10, h: height, value: eng.channels[i] / 100, min: -100, max: 100 });
      ops.push({ op: 'label', x: x - 11, y: 123, w: 32, h: 10, text: `${Math.round(eng.channels[i] / 100)}`, font: 'n', align: 'l' });
    } else {
      ops.push({ op: 'label', x: x - 11, y: 140, w: 32, h: 19, text: `Ch${i + 1}`, font: 'n', align: 'l' });
      ops.push({ op: 'vbar', x, y: 160, w: 10, h: height, value: eng.channels[i] / 100, min: -100, max: 100 });
      ops.push({ op: 'label', x: x - 11, y: 230, w: 32, h: 10, text: `${Math.round(eng.channels[i] / 100)}`, font: 'n', align: 'l' });
    }
  }
  return { ops, focusRects: [] };
}

// ---------------------------------------------------------------- telemetry monitor
function drawTelemetryMonitor(eng: Engine): PageView {
  const ops: DrawOp[] = header('Telemetry monitor');
  const t = eng.telemetry;
  const items: { lx: number; ly: number; vx: number; vw: number; id: number | string }[] = [
    // crsf_layout from telemtest_page.c
    { lx: 15, ly: 40, vx: 60, vw: 40, id: T.RX_RSSI1 },
    { lx: 15, ly: 60, vx: 60, vw: 40, id: T.RX_RSSI2 },
    { lx: 15, ly: 80, vx: 60, vw: 40, id: T.RX_SNR },
    { lx: 15, ly: 100, vx: 60, vw: 40, id: T.RX_QUALITY },
    { lx: 15, ly: 120, vx: 60, vw: 40, id: T.ATTITUDE_PITCH },
    { lx: 115, ly: 40, vx: 160, vw: 40, id: T.TX_RSSI },
    { lx: 115, ly: 60, vx: 160, vw: 40, id: T.TX_POWER },
    { lx: 115, ly: 80, vx: 160, vw: 40, id: T.TX_SNR },
    { lx: 115, ly: 100, vx: 160, vw: 40, id: T.TX_QUALITY },
    { lx: 115, ly: 120, vx: 160, vw: 40, id: T.ATTITUDE_ROLL },
    { lx: 210, ly: 40, vx: 253, vw: 40, id: T.BATT_VOLTAGE },
    { lx: 210, ly: 60, vx: 253, vw: 40, id: T.BATT_CURRENT },
    { lx: 210, ly: 80, vx: 253, vw: 40, id: T.BATT_CAPACITY },
    { lx: 210, ly: 100, vx: 253, vw: 60, id: T.FLIGHT_MODE },
    { lx: 210, ly: 120, vx: 253, vw: 40, id: T.ATTITUDE_YAW },
    { lx: 210, ly: 140, vx: 253, vw: 40, id: T.RF_MODE },
    { lx: 210, ly: 160, vx: 253, vw: 40, id: T.VERTSPD },
    { lx: 210, ly: 180, vx: 253, vw: 40, id: T.BATT_REMAINING },
    { lx: 210, ly: 200, vx: 253, vw: 40, id: 25 }, // RX_RF_POWER
    { lx: 210, ly: 220, vx: 253, vw: 40, id: 27 }, // TX_RF_POWER
    { lx: 0, ly: 140, vx: 60, vw: 140, id: GPS_KEYS.LAT },
    { lx: 0, ly: 160, vx: 60, vw: 140, id: GPS_KEYS.LONG },
    { lx: 0, ly: 180, vx: 60, vw: 90, id: GPS_KEYS.ALT },
    { lx: 0, ly: 200, vx: 60, vw: 140, id: GPS_KEYS.SPEED },
    { lx: 0, ly: 220, vx: 60, vw: 140, id: GPS_KEYS.TIME },
    { lx: 150, ly: 180, vx: 170, vw: 30, id: GPS_KEYS.SATCOUNT },
  ];
  for (const it of items) {
    ops.push({ op: 'label', x: it.lx, y: it.ly + 2, w: it.vx - it.lx - 2, h: 18, text: `${telemShortName(it.id)}:`, font: 'n', align: 'l' });
    const val = telemValueStr(t, it.id);
    const color = val ? '#000000' : '#FF0000';
    ops.push({ op: 'label', x: it.vx, y: it.ly + 2, w: it.vw + 25, h: 18, text: val || '--', font: 'n', color, align: 'l' });
  }
  return { ops, focusRects: [] };
}

// ---------------------------------------------------------------- transmitter config
function drawTxConfig(eng: Engine): PageView {
  const ops: DrawOp[] = header('Transmitter config');
  const focusRects: Rect[] = [];
  const L = (y: number, text: string) => ops.push({ op: 'label', x: 16, y, w: 106, h: 18, text, font: 'n', align: 'l' });
  const TS = (y: number, text: string) => {
    ops.push({ op: 'textsel', x: 122, y, w: 96, text, arrows: true });
    focusRects.push({ x: 120, y: y - 2, w: 100, h: 20 });
  };

  ops.push({ op: 'label', x: 16, y: 44, w: 200, h: 18, text: 'Generic settings', font: 'n', box: 'underline', align: 'l' });
  L(64, 'Language');
  ops.push({ op: 'button', x: 122, y: 62, w: 96, h: 16, text: 'English' });
  L(84, 'Stick mode');
  TS(84, String(eng.stickMode));
  L(104, 'Touch screen');
  ops.push({ op: 'button', x: 122, y: 102, w: 96, h: 16, text: 'Calibrate' });
  L(124, 'Sticks');
  ops.push({ op: 'button', x: 122, y: 122, w: 96, h: 16, text: 'Calibrate' });
  ops.push({ op: 'label', x: 16, y: 148, w: 200, h: 18, text: 'Buzzer settings', font: 'n', box: 'underline', align: 'l' });
  L(168, 'Battery alarm');
  TS(168, `${(eng.txAlarm / 1000).toFixed(1)}V`);
  L(188, 'Alarm interval');
  TS(188, '30s');
  L(208, 'Buzz volume');
  TS(208, '3');
  L(228, 'Backlight');
  TS(228, '5');
  return { ops, focusRects };
}

// ---------------------------------------------------------------- simple pages
function drawSimplePage(def: { title: string; rows: { label: string; value: string }[]; note?: string }): PageView {
  const ops: DrawOp[] = header(def.title);
  let y = 44;
  for (const r of def.rows) {
    ops.push({ op: 'label', x: 8, y, w: 150, h: 18, text: r.label, font: 'n', align: 'l' });
    ops.push({ op: 'label', x: 170, y, w: 140, h: 18, text: r.value, font: 'n', align: 'l' });
    y += 20;
  }
  if (def.note) {
    ops.push({ op: 'label', x: 8, y: 224, w: 300, h: 16, text: def.note, font: 'n', align: 'l' });
  }
  return { ops, focusRects: [] };
}

// ---------------------------------------------------------------- bind dialog
function drawBind(eng: Engine): PageView {
  // GUI_CreateDialog: 300x188 at (10,42), title = model name
  const ops: DrawOp[] = [];
  const x = 10,
    y = 42,
    w = 300,
    h = 188;
  ops.push({ op: 'rect', x: x - 1, y: y - 1, w: w + 2, h: h + 2, color: '#000000', width: 2 });
  ops.push({ op: 'label', x, y, w, h: 20, text: eng.model.name, font: 'n', color: '#FFFFFF', bg: '#000000', align: 'l' });
  ops.push({ op: 'label', x, y: y + 24, w, h: 120, text: '', font: 'n', bg: '#E6E6E6' });
  const lines = [
    'Binding is in progress...',
    'Make sure model is on!',
    '',
    'Pressing OK will NOT cancel binding procedure',
    'but will allow full control of Tx.',
    '',
    `Binding will end in ${Math.ceil(eng.bind.remaining / 1000)} seconds...`,
  ];
  let ly = y + 30;
  for (const ln of lines) {
    ops.push({ op: 'text', x: x + 8, y: ly, text: ln, font: 'n', color: '#000000' });
    ly += 16;
  }
  ops.push({ op: 'button', x: x + w / 2 - 48, y: y + h - 24, w: 96, h: 16, text: 'OK' });
  return { ops, focusRects: [] };
}
