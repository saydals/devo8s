/**
 * Devo8 transmitter emulation engine — state, page navigation,
 * CRSF UART1 link and telemetry simulation.
 *
 * References (saydals/devo8s):
 *   - src/pages/320x240x16/*, src/pages/common/_main_page.c (page layouts)
 *   - src/fs/common/layout/default.ini (main page element layout)
 *   - src/fs/320x240x16/media/config.ini (colors/fonts)
 *   - src/protocol/crsf_uart.c (CRSF engine, 250Hz, options)
 *   - src/pages/pagelist.h (menu tree, devo8: HAS_STANDARD_GUI)
 *   - src/target/tx/devo/devo8/target_defs.h (capabilities)
 */

import {
  ADDR_MODULE,
  CRSF_FRAME_PERIOD,
  TYPE_ATTITUDE,
  TYPE_BARO_ALT,
  TYPE_BATTERY,
  TYPE_FLIGHT_MODE,
  TYPE_GPS,
  TYPE_LINK,
  TYPE_VARIO,
  buildChannelsPacket,
  buildTelemetryFrame,
  crsf_crc8,
  decodeChannelsPacket,
  ticksToUs,
  TYPE_NAMES,
} from './crsf';
import { CRSF_PROTOCOL_ID, PROTOCOLS, protocolById } from './protocols';
import {
  T,
  GPS_KEYS,
  TelemetryState,
  applyTelemetryFrame,
  packFlightMode,
  telemetryFrameOk,
} from './telemetry';

export type Btn = 'up' | 'down' | 'left' | 'right' | 'enter' | 'exit';

export type PageId =
  | 'splash'
  | 'main'
  | 'menu'
  | 'modelmnu'
  | 'txmnu'
  | 'model'
  | 'protocfg'
  | 'typecfg'
  | 'traincfg'
  | 'chanmon'
  | 'telemon'
  | 'txcfg'
  | 'simple'
  | 'bind';

export interface SimplePageDef {
  title: string;
  rows: { label: string; value: string }[];
  note?: string;
}

// ---- menu structure (pagelist.h, mixer_mode = standard) ----
export const MAIN_MENU_ITEMS: { name: string; page: PageId; simple?: SimplePageDef }[] = [
  { name: 'Model menu', page: 'modelmnu' },
  { name: 'Transmitter menu', page: 'txmnu' },
  { name: 'USB', page: 'simple', simple: { title: 'USB', rows: [{ label: 'USB', value: 'Mass Storage' }] } },
];

export const MODEL_MENU_ITEMS: { name: string; page: PageId; simple?: SimplePageDef }[] = [
  { name: 'Model setup', page: 'model' },
  {
    name: 'Reverse', page: 'simple',
    simple: {
      title: 'Reverse',
      rows: [
        { label: 'Ch1 Elevator', value: 'Normal' },
        { label: 'Ch2 Aileron', value: 'Normal' },
        { label: 'Ch3 Throttle', value: 'Normal' },
        { label: 'Ch4 Rudder', value: 'Normal' },
        { label: 'Ch5 Gear', value: 'Normal' },
      ],
    },
  },
  {
    name: 'D/R & Exp', page: 'simple',
    simple: {
      title: 'D/R & Exp',
      rows: [
        { label: 'AIL DR Switch', value: 'FMOD 0' },
        { label: 'AIL D/R 0', value: '100%' },
        { label: 'AIL Expo 0', value: '100%' },
        { label: 'ELE DR Switch', value: 'FMOD 0' },
        { label: 'ELE D/R 0', value: '100%' },
        { label: 'ELE Expo 0', value: '100%' },
        { label: 'RUD DR Switch', value: 'FMOD 0' },
        { label: 'RUD D/R 0', value: '100%' },
        { label: 'RUD Expo 0', value: '100%' },
      ],
    },
  },
  {
    name: 'Subtrim', page: 'simple',
    simple: {
      title: 'Subtrim',
      rows: [
        { label: 'Ch1 Elevator', value: '0' },
        { label: 'Ch2 Aileron', value: '0' },
        { label: 'Ch3 Throttle', value: '0' },
        { label: 'Ch4 Rudder', value: '0' },
      ],
    },
  },
  {
    name: 'Travel adjust', page: 'simple',
    simple: {
      title: 'Travel adjust',
      rows: [
        { label: 'Ch1 Elevator', value: '100% / 100%' },
        { label: 'Ch2 Aileron', value: '100% / 100%' },
        { label: 'Ch3 Throttle', value: '100% / 100%' },
        { label: 'Ch4 Rudder', value: '100% / 100%' },
      ],
    },
  },
  {
    name: 'Throttle curves', page: 'simple',
    simple: { title: 'Throttle curves', rows: [{ label: 'Curve', value: 'Linear (5 pt)' }], note: 'Point editing is not active in the emulator.' },
  },
  {
    name: 'Pitch curves', page: 'simple',
    simple: { title: 'Pitch curves', rows: [{ label: 'Curve', value: 'Linear (5 pt)' }], note: 'Point editing is not active in the emulator.' },
  },
  {
    name: 'Throttle hold', page: 'simple',
    simple: {
      title: 'Throttle hold',
      rows: [
        { label: 'Switch', value: 'MIX 0' },
        { label: 'Hold value', value: '0%' },
      ],
    },
  },
  {
    name: 'Gyro sense', page: 'simple',
    simple: {
      title: 'Gyro sense',
      rows: [
        { label: 'Switch', value: 'FMOD 0' },
        { label: 'Gain (norm)', value: '40%' },
        { label: 'Gain ( stunt)', value: '60%' },
        { label: 'Gain ( hold)', value: '70%' },
      ],
    },
  },
  {
    name: 'Swash', page: 'simple',
    simple: {
      title: 'Swash',
      rows: [
        { label: 'Swash Type', value: '1 Servo 90' },
        { label: 'ELE Inv', value: 'Normal' },
        { label: 'AIL Inv', value: 'Normal' },
        { label: 'COL Inv', value: 'Normal' },
      ],
    },
  },
  {
    name: 'Fail-safe', page: 'simple',
    simple: {
      title: 'Fail-safe',
      rows: [
        { label: 'Mode', value: 'Hold' },
        { label: 'Ch1', value: 'Hold' },
        { label: 'Ch2', value: 'Hold' },
        { label: 'Ch3', value: 'Hold' },
        { label: 'Ch4', value: 'Hold' },
      ],
    },
  },
  {
    name: 'Switch assignment', page: 'simple',
    simple: {
      title: 'Switch assignment',
      rows: [
        { label: 'FMOD', value: 'FMOD 0' },
        { label: 'MIX', value: 'MIX 0' },
        { label: 'GEAR', value: 'GEAR 0' },
        { label: 'RUD DR', value: 'RUD DR 0' },
        { label: 'ELE DR', value: 'ELE DR 0' },
        { label: 'AIL DR', value: 'AIL DR 0' },
      ],
    },
  },
  {
    name: 'Timers', page: 'simple',
    simple: {
      title: 'Timers',
      rows: [
        { label: 'Timer1 source', value: 'Throttle 10%' },
        { label: 'Timer1 reset', value: 'Never' },
        { label: 'Timer1', value: '00:00' },
        { label: 'Timer2 source', value: 'Absolute' },
        { label: 'Timer2 reset', value: 'Never' },
        { label: 'Timer2', value: '00:00' },
      ],
    },
  },
  {
    name: 'Telemetry config', page: 'simple',
    simple: {
      title: 'Telemetry config',
      rows: [
        { label: 'Alarms', value: 'Off' },
        { label: 'Voice', value: 'Off' },
      ],
    },
  },
  {
    name: 'Datalog', page: 'simple',
    simple: { title: 'Datalog', rows: [{ label: 'Datalog', value: 'Off' }] },
  },
  {
    name: 'Main page config', page: 'simple',
    simple: { title: 'Main page config', rows: [{ label: 'Layout', value: 'Default' }] },
  },
];

export const TX_MENU_ITEMS: { name: string; page: PageId; simple?: SimplePageDef }[] = [
  { name: 'Transmitter config', page: 'txcfg' },
  { name: 'Channel monitor', page: 'chanmon' },
  { name: 'Telemetry monitor', page: 'telemon' },
  {
    name: 'Range Test', page: 'simple',
    simple: {
      title: 'Range Test',
      rows: [
        { label: 'Current', value: '0.0 dBm' },
        { label: 'Peak', value: '0.0 dBm' },
        { label: 'RSSI', value: '0.0 dBm' },
      ],
      note: 'Range test needs an active protocol link.',
    },
  },
  {
    name: 'Input monitor', page: 'simple',
    simple: {
      title: 'Input monitor',
      rows: [
        { label: 'AIL', value: '0%' },
        { label: 'ELE', value: '0%' },
        { label: 'THR', value: '0%' },
        { label: 'RUD', value: '0%' },
      ],
      note: 'Stick inputs are not implemented in the emulator.',
    },
  },
  {
    name: 'Button monitor', page: 'simple',
    simple: {
      title: 'Button monitor',
      rows: [
        { label: 'Enter', value: '0' },
        { label: 'Exit', value: '0' },
        { label: 'Up', value: '0' },
        { label: 'Down', value: '0' },
        { label: 'Left', value: '0' },
        { label: 'Right', value: '0' },
      ],
    },
  },
  {
    name: 'Scanner', page: 'simple',
    simple: { title: 'Scanner', rows: [{ label: 'Scan CYRF', value: '2.4GHz' }], note: 'The scanner is not active in the emulator.' },
  },
  {
    name: 'XN297 Dump', page: 'simple',
    simple: { title: 'XN297 Dump', rows: [{ label: 'Listening', value: '' }], note: 'The dump receiver is not active in the emulator.' },
  },
];

// ---- model / tx state ----
export interface ModelS {
  name: string;
  type: number; // 0 heli / 1 plane / 2 multi
  mixerMode: 0 | 1; // 0 standard, 1 advanced
  protocol: number;
  protoOpts: number[];
  numChannels: number;
  fixedId: number;
  txPower: number;
  ppmIn: number; // 0..3
}

export interface UartEntry {
  t: number; // engine ms
  dir: 'tx' | 'rx';
  bytes: number[];
  info: string;
}

export interface LinkSample {
  t: number;
  lq: number;
  rssi: number;
  volt: number;
  curr: number;
  snr: number;
}

const NUM_OUT_CHANNELS = 16;
const NUM_VIRT_CHANNELS = 10;
export const TOTAL_CHANNELS = NUM_OUT_CHANNELS + NUM_VIRT_CHANNELS;

const STORAGE_KEY = 'devo8-emulator-v1';

export class Engine {
  model: ModelS = {
    name: 'Model01',
    type: 0,
    mixerMode: 0,
    protocol: CRSF_PROTOCOL_ID,
    protoOpts: [0, 0, 0, 0], // bitrate, showHidden, elrsArm, duplex
    numChannels: 8,
    fixedId: 0,
    txPower: 0,
    ppmIn: 0,
  };
  txAlarm = 4000; // mV
  stickMode = 2;

  // channel outputs (16 out + 10 virt) in Deviation units -10000..10000
  channels: number[] = new Array(TOTAL_CHANNELS).fill(0);

  // ---- page navigation ----
  pageStack: { id: PageId; cursor?: number; sel?: number; simple?: SimplePageDef }[] = [
    { id: 'splash' },
  ];
  // current transient selection per page instance
  selIdx = -1;

  bind: { active: boolean; remaining: number } = { active: false, remaining: 0 };

  // ---- telemetry / link ----
  telemetry: TelemetryState = {
    values: {},
    gps: { lat: 0, long: 0, alt: 0, velocity: 0, heading: 0, satcount: 0, time: 0 },
  };
  armed = false;

  // ---- uart monitor ----
  uartLog: UartEntry[] = [];
  uartStats = { txBytes: 0, rxBytes: 0, txFrames: 0, rxFrames: 0, txBytesPerSec: 0 };
  private txByteWindow: { t: number; n: number }[] = [];
  uartEnabled = true; // monitor capture toggle

  // ---- tx battery ----
  txBatteryMv = 5200;

  // timers
  timer1Ms = 0;

  // model page 'File' textselect display state (Load.../Copy To.../Template../Reset)
  fileState = 0;

  // link history for graphs
  linkHistory: LinkSample[] = [];

  // sim clock
  ms = 0;

  // listeners (React external store)
  private listeners = new Set<() => void>();
  version = 0;

  private timer: ReturnType<typeof setInterval> | null = null;
  private telemCycle = 0;
  private lastSampleMs = 0;
  private lastUartTrim = 0;

  // virtual ELRS module info (for the module bay / dashboard)
  elrs = {
    name: 'ExpressLRS TX',
    firmware: '4.3.0',
    serialNumber: 0x1a2b3c4d,
    hardware: 0x00e12e10,
    wifi: false,
  };

  constructor() {
    // localStorage restore is deferred to client mount (see start())
    // so that SSR markup matches the first client render.
  }

  // ------------------------------------------------- store plumbing
  subscribe = (cb: () => void) => {
    this.listeners.add(cb);
    return () => {
      this.listeners.delete(cb);
    };
  };
  getVersion = () => this.version;
  private notify() {
    this.version++;
    this.listeners.forEach((l) => l());
  }

  /** public notify for panel-driven state changes */
  touch() {
    this.notify();
  }

  // ------------------------------------------------- lifecycle
  start() {
    this.load(); // restore persisted state on client mount
    if (this.timer) return;
    this.timer = setInterval(() => this.tick(), 4);
    this.notify();
  }
  stop() {
    if (this.timer) clearInterval(this.timer);
    this.timer = null;
  }

  get powered(): boolean {
    // transmitter is always powered in the emulator (no power button)
    return true;
  }

  get page() {
    return this.pageStack[this.pageStack.length - 1];
  }
  get pageId(): PageId {
    return this.page.id;
  }
  currentPage() {
    return this.pageStack[this.pageStack.length - 1];
  }

  pushPage(id: PageId, simple?: SimplePageDef) {
    this.pageStack.push({ id, sel: -1, simple, cursor: 0 });
    this.selIdx = 0; // GUI selects the first object when a page opens
    this.notify();
  }
  popPage() {
    if (this.pageStack.length > 1) this.pageStack.pop();
    this.notify();
  }

  // ------------------------------------------------- persistence
  save() {
    try {
      const data = {
        model: this.model,
        txAlarm: this.txAlarm,
        stickMode: this.stickMode,
        channels: this.channels,
      };
      localStorage.setItem(STORAGE_KEY, JSON.stringify(data));
    } catch {
      /* ignore */
    }
  }
  load() {
    try {
      const raw = localStorage.getItem(STORAGE_KEY);
      if (!raw) return;
      const data = JSON.parse(raw);
      if (data.model) {
        Object.assign(this.model, data.model);
        // validate protocol bounds
        if (!(this.model.protocol >= 0 && this.model.protocol < PROTOCOLS.length)) {
          this.model.protocol = CRSF_PROTOCOL_ID;
        }
      }
      if (typeof data.txAlarm === 'number') this.txAlarm = data.txAlarm;
      if (typeof data.stickMode === 'number') this.stickMode = data.stickMode;
      if (Array.isArray(data.channels)) {
        for (let i = 0; i < TOTAL_CHANNELS && i < data.channels.length; i++) {
          this.channels[i] = data.channels[i] | 0;
        }
      }
      // start on the main page when restoring
      this.pageStack = [{ id: 'main' }];
    } catch {
      /* ignore */
    }
  }
  reset() {
    try {
      localStorage.removeItem(STORAGE_KEY);
    } catch {
      /* ignore */
    }
    this.model = {
      name: 'Model01',
      type: 0,
      mixerMode: 0,
      protocol: CRSF_PROTOCOL_ID,
      protoOpts: [0, 0, 0, 0],
      numChannels: 8,
      fixedId: 0,
      txPower: 0,
      ppmIn: 0,
    };
    this.channels.fill(0);
    this.pageStack = [{ id: 'main' }];
    this.selIdx = -1;
    this.notify();
  }

  // ------------------------------------------------- buttons
  button(btn: Btn, long = false) {
    const pg = this.page;

    if (pg.id === 'splash') {
      // any button skips the splash
      this.pageStack = [{ id: 'main' }];
      this.notify();
      return;
    }

    if (pg.id === 'bind') {
      if (btn === 'exit') {
        this.bind.active = false;
        this.popPage();
        this.notify();
      }
      return;
    }

    const focusables = this.focusables();

    if (focusables.length === 0) {
      // main page: ENTER with nothing selected opens the main menu (_action_cb)
      if (btn === 'enter' && pg.id === 'main') {
        this.pushPage('menu');
        return;
      }
      if (btn === 'exit' && !long && this.pageStack.length > 1) this.popPage();
      return;
    }

    if (this.selIdx < 0 || this.selIdx >= focusables.length) this.selIdx = 0;

    if (btn === 'up') {
      this.selIdx = (this.selIdx - 1 + focusables.length) % focusables.length;
      this.notify();
    } else if (btn === 'down') {
      this.selIdx = (this.selIdx + 1) % focusables.length;
      this.notify();
    } else if (btn === 'left' || btn === 'right') {
      focusables[this.selIdx]?.adjust?.(btn === 'right' ? 1 : -1);
    } else if (btn === 'enter') {
      focusables[this.selIdx]?.press?.();
    } else if (btn === 'exit') {
      if (this.pageStack.length > 1) this.popPage();
    }
    this.notify();
  }

  private pushPageSafe(id: PageId) {
    this.pageStack = [{ id }];
  }

  /** Which focusable widgets exist on the current page (in order). */
  focusables(): {
    key: string;
    adjust?: (dir: number) => void;
    press?: () => void;
  }[] {
    const pg = this.page;
    const m = this.model;
    const p = protocolById(m.protocol);

    switch (pg.id) {
      case 'main':
        return []; // main page: ENTER (no selection) opens the menu — handled in Transmitter
      case 'menu':
      case 'modelmnu':
      case 'txmnu': {
        const items =
          pg.id === 'menu' ? MAIN_MENU_ITEMS : pg.id === 'modelmnu' ? MODEL_MENU_ITEMS : TX_MENU_ITEMS;
        return items.map((it, i) => ({
          key: `menu${i}`,
          press: () => {
            this.pushPage(it.page, it.simple);
          },
        }));
      }
      case 'model': {
        const out: { key: string; adjust?: (dir: number) => void; press?: () => void }[] = [];
        // 1. File
        out.push({
          key: 'file',
          adjust: (dir) => {
            this.fileState = wrap(this.fileState, 0, 3, dir);
          },
        });
        // 2. Mixer GUI
        out.push({
          key: 'guimode',
          adjust: (dir) => {
            m.mixerMode = wrap(m.mixerMode, 0, m.type === 0 ? 1 : 0, dir) as 0 | 1;
          },
        });
        // 3. Model name (button) / Icon (button)
        out.push({ key: 'name', press: () => {} });
        // 4. Model type
        out.push({
          key: 'type',
          adjust: (dir) => {
            m.type = wrap(m.type, 0, 2, dir);
          },
          press: () => {
            if (m.type === 0) this.pushPage('typecfg');
          },
        });
        // 5. PPM In
        out.push({
          key: 'ppmin',
          adjust: (dir) => {
            m.ppmIn = wrap(m.ppmIn, 0, 3, dir);
          },
          press: () => {
            if (m.ppmIn > 0) this.pushPage('traincfg');
          },
        });
        // 6. Protocol
        out.push({
          key: 'proto',
          adjust: (dir) => {
            const before = m.protocol;
            m.protocol = wrap(m.protocol, 0, 60, dir);
            if (m.protocol !== before) this.protocolChanged();
          },
          press: () => {
            if (p.opts && p.opts.length > 0) {
              // PROTOCMD_OPTIONSPAGE → PAGEID_PROTOCFG (devo8 build: SUPPORT_CRSF_CONFIG=0)
              this.pushPage('protocfg');
            }
          },
        });
        // 7. # Channels
        out.push({
          key: 'numch',
          adjust: (dir) => {
            m.numChannels = wrap(m.numChannels, 1, p.numChannels, dir);
          },
        });
        // 8. Tx power
        out.push({
          key: 'power',
          adjust: (dir) => {
            const pm = protocolById(m.protocol);
            const max =
              pm.module === 'NRF24L01' ? 3 : pm.module === 'A7105' ? 6 : pm.module === 'R9M' ? 3 : 7;
            m.txPower = wrap(m.txPower, 0, pm.module === 'TX_MODULE_LAST' ? 0 : max, dir);
          },
        });
        // 9. Fixed ID + Bind
        out.push({
          key: 'fixedid',
          press: () => {
            /* numeric keyboard not active in the emulator */
          },
        });
        out.push({
          key: 'bind',
          press: () => this.startBind(),
        });
        return out;
      }
      case 'protocfg': {
        if (!p.opts) return [];
        return p.opts.map((o, i) => ({
          key: `opt${i}`,
          adjust: (dir: number) => {
            this.setProtoOpt(i, dir);
          },
        }));
      }
      case 'txcfg': {
        return [
          {
            key: 'stickmode',
            adjust: (dir) => {
              this.stickMode = wrap(this.stickMode, 1, 4, dir);
            },
          },
          {
            key: 'battalarm',
            adjust: (dir) => {
              this.txAlarm = Math.min(12000, Math.max(3300, this.txAlarm + dir * 100));
            },
          },
        ];
      }
      default:
        return [];
    }
  }

  setProtoOpt(i: number, dir: number) {
    const p = protocolById(this.model.protocol);
    if (!p.opts) return;
    const o = p.opts[i];
    const cur = this.model.protoOpts[i] ?? 0;
    if (o.numeric) {
      const step = o.numeric.step ?? 1;
      let v = cur + dir * step;
      v = Math.min(o.numeric.max, Math.max(o.numeric.min, v));
      this.model.protoOpts[i] = v;
    } else {
      this.model.protoOpts[i] = wrap(cur, 0, o.choices.length - 1, dir);
    }
    this.notify();
    this.save();
  }

  protocolChanged() {
    const p = protocolById(this.model.protocol);
    this.model.numChannels = p.defaultChannels;
    this.model.protoOpts = new Array(p.opts?.length ?? 0).fill(0);
    this.model.txPower = 0;
    // reset telemetry on protocol change (PROTOCOL_Load clears Telemetry)
    this.telemetry = {
      values: {},
      gps: { lat: 0, long: 0, alt: 0, velocity: 0, heading: 0, satcount: 0, time: 0 },
    };
    this.save();
  }

  startBind() {
    const p = protocolById(this.model.protocol);
    if (this.model.protocol === CRSF_PROTOCOL_ID) return; // CRSF: PROTOCMD_BIND returns 0
    if (p.module === 'TX_MODULE_LAST') return;
    this.bind = { active: true, remaining: 3000 };
    this.pushPage('bind');
  }

  setChannel(i: number, pct: number) {
    this.channels[i] = Math.round(pct * 100);
    this.notify();
    this.save();
  }

  // ------------------------------------------------- main loop (4ms)
  private tick() {
    this.ms += 4;

    // splash auto-advance (DEFAULT_SPLASH_DELAY 3.5s)
    if (this.pageStack[0]?.id === 'splash' && this.ms > 3500) {
      this.pageStack = [{ id: 'main' }];
      this.notify();
    }

    // bind countdown
    if (this.bind.active) {
      this.bind.remaining -= 4;
      if (this.bind.remaining <= 0) {
        this.bind.active = false;
        if (this.pageId === 'bind') this.popPage();
      }
    }

    // timer 1 runs when armed
    if (this.armed) this.timer1Ms += 4;

    if (this.model.protocol === CRSF_PROTOCOL_ID) {
      this.crsfTick();
    }

    // telemetry history sampling (5 Hz)
    if (this.ms - this.lastSampleMs >= 200) {
      this.lastSampleMs = this.ms;
      const v = this.telemetry.values;
      this.linkHistory.push({
        t: this.ms,
        lq: v[T.RX_QUALITY] ?? 0,
        rssi: v[T.RX_RSSI1] ?? 0,
        snr: v[T.RX_SNR] ?? 0,
        volt: v[T.BATT_VOLTAGE] ?? 0,
        curr: v[T.BATT_CURRENT] ?? 0,
      });
      if (this.linkHistory.length > 600) this.linkHistory.shift();
      this.notify(); // panels update at 5Hz
    }

    // uart rate estimate (1 Hz)
    if (this.ms - this.lastUartTrim >= 1000) {
      this.lastUartTrim = this.ms;
      const cutoff = this.ms - 1000;
      while (this.txByteWindow.length && this.txByteWindow[0].t < cutoff) this.txByteWindow.shift();
      this.uartStats.txBytesPerSec = this.txByteWindow.reduce((a, b) => a + b.n, 0);
      this.notify();
    }
  }

  /** CRSF transmit path — serial_cb()/build_rcdata_pkt() from crsf_uart.c */
  private crsfTick() {
    // ST_DATA0: run mixer; ST_DATA1: send. We send every tick (250Hz).
    const m = this.model;
    const elrsArmOpt = m.protoOpts[2] ?? 0;
    // arm source: CH5 -> channels[4]; Virt1..10 -> channels[15+n]
    let armValue = 0;
    if (elrsArmOpt === 0) {
      armValue = m.numChannels > 4 ? this.channels[4] : 0;
    } else {
      armValue = this.channels[15 + elrsArmOpt];
    }
    this.armed = armValue > 0;

    const useArmExt = elrsArmOpt > 0 ? 1 : 0; // protocol_module_is_elrs(4)
    const pkt = buildChannelsPacket(
      this.channels.slice(0, 16),
      m.numChannels,
      useArmExt,
      armValue,
    );
    if (this.uartEnabled) this.logUart('tx', pkt, describeChannelsFrame(pkt, m.numChannels));
    this.uartStats.txBytes += pkt.length;
    this.uartStats.txFrames++;
    this.txByteWindow.push({ t: this.ms, n: pkt.length });

    // telemetry from the virtual ELRS TX module every 4th frame (16ms)
    if (this.telemCycle % 4 === 0) {
      const frame = this.makeTelemetryFrame();
      if (frame) {
        // receive path: the radio parses module->radio telemetry frames
        // (processCrossfireTelemetryFrame port)
        if (telemetryFrameOk(frame)) applyTelemetryFrame(this.telemetry, frame);
        if (this.uartEnabled) this.logUart('rx', frame, describeTelemetryFrame(frame));
        this.uartStats.rxBytes += frame.length;
        this.uartStats.rxFrames++;
      }
    }
    this.telemCycle++;
  }

  // simulated craft battery / link state (frame sources)
  private sim = { voltDv: 158, currDa: 34, capMah: 1250, remainPct: 87 };

  private makeTelemetryFrame(): Uint8Array | null {
    const order = [
      TYPE_LINK,
      TYPE_BATTERY,
      TYPE_GPS,
      TYPE_ATTITUDE,
      TYPE_FLIGHT_MODE,
      TYPE_VARIO,
      TYPE_BARO_ALT,
    ];
    const type = order[Math.floor(this.telemCycle / 4) % order.length];
    const t = this.ms / 1000;

    switch (type) {
      case TYPE_LINK: {
        const rssi = -(42 + Math.round(Math.random() * 6));
        const payload = [
          rssi & 0xff, // uplink RSSI 1
          (rssi + 2) & 0xff, // uplink RSSI 2
          97 + Math.round(Math.random() * 2) - 1, // LQ %
          9 + Math.round(Math.random() * 4) - 2, // SNR
          0, // antenna
          2, // RF mode
          3, // TX power index -> 100mW
          (rssi + 4) & 0xff, // downlink RSSI
          99, // downlink LQ
          12, // downlink SNR
        ];
        return buildTelemetryFrame(TYPE_LINK, payload);
      }
      case TYPE_BATTERY: {
        // values in decivolts/deciamps so the devo8 display path shows 15.2V style
        this.sim.voltDv = Math.max(140, this.sim.voltDv - (Math.random() < 0.02 ? 1 : 0));
        this.sim.currDa = Math.max(
          0,
          this.sim.currDa + (Math.random() < 0.5 ? 0 : Math.random() < 0.5 ? -1 : 1),
        );
        const volt = this.sim.voltDv;
        const curr = this.sim.currDa;
        const cap = this.sim.capMah;
        const rem = this.sim.remainPct;
        const b3 = cap >> 16;
        const b2 = (cap >> 8) & 0xff;
        const b1 = cap & 0xff;
        return buildTelemetryFrame(TYPE_BATTERY, [
          (volt >> 8) & 0xff,
          volt & 0xff,
          (curr >> 8) & 0xff,
          curr & 0xff,
          b3,
          b2,
          b1,
          rem,
        ]);
      }
      case TYPE_GPS: {
        const lat = Math.round((37.5123 + 0.00001 * Math.sin(t / 40)) * 1e7);
        const lon = Math.round((127.0679 + 0.00001 * Math.cos(t / 33)) * 1e7);
        const speed = 500 + Math.round(50 * Math.sin(t / 10)); // 0.01 m/s units
        const heading = Math.round(((t * 2) % 360) * 100); // 0.01 deg
        const alt = 1120 + Math.round(3 * Math.sin(t / 15)); // m + 1000
        const sats = 12;
        const now = gpsPackedTime();
        this.telemetry.gps.time = now;
        return buildTelemetryFrame(TYPE_GPS, [
          i32b(lat, 0), i32b(lat, 1), i32b(lat, 2), i32b(lat, 3),
          i32b(lon, 0), i32b(lon, 1), i32b(lon, 2), i32b(lon, 3),
          (speed >> 8) & 0xff, speed & 0xff,
          (heading >> 8) & 0xff, heading & 0xff,
          (alt >> 8) & 0xff, alt & 0xff,
          sats,
        ]);
      }
      case TYPE_ATTITUDE: {
        const pitch = Math.round(1200 * Math.sin(t / 9)); // rad*10000
        const roll = Math.round(-800 * Math.sin(t / 7));
        const yaw = Math.round((((t * 2) % 360) / 180) * Math.PI * 10000) % 32767;
        return buildTelemetryFrame(TYPE_ATTITUDE, [
          (pitch >> 8) & 0xff, pitch & 0xff,
          (roll >> 8) & 0xff, roll & 0xff,
          (yaw >> 8) & 0xff, yaw & 0xff,
        ]);
      }
      case TYPE_FLIGHT_MODE: {
        const s = this.armed ? 'ARM!' : 'ACRO';
        const packed = packFlightMode(s);
        return buildTelemetryFrame(TYPE_FLIGHT_MODE, [
          packed & 0xff, (packed >> 8) & 0xff, (packed >> 16) & 0xff, (packed >> 24) & 0xff,
        ]);
      }
      case TYPE_VARIO: {
        const vs = Math.round(125 * Math.sin(t / 6)); // cm/s
        return buildTelemetryFrame(TYPE_VARIO, [(vs >> 8) & 0xff, vs & 0xff]);
      }
      case TYPE_BARO_ALT: {
        const meters = 120 + Math.round(4 * Math.sin(t / 12));
        const field = 0x8000 | meters; // altitude in meters flag
        return buildTelemetryFrame(TYPE_BARO_ALT, [(field >> 8) & 0xff, field & 0xff]);
      }
    }
    return null;
  }

  private logUart(dir: 'tx' | 'rx', bytes: Uint8Array, info: string) {
    this.uartLog.push({ t: this.ms, dir, bytes: Array.from(bytes), info });
    if (this.uartLog.length > 160) this.uartLog.splice(0, this.uartLog.length - 160);
  }
}

function wrap(v: number, min: number, max: number, dir: number): number {
  if (max < min) return min;
  v += dir > 0 ? 1 : -1;
  if (v > max) v = min;
  if (v < min) v = max;
  return v;
}

function i32b(v: number, i: number): number {
  return (v >> (8 * (3 - i))) & 0xff; // big endian
}

function gpsPackedTime(): number {
  const d = new Date();
  const year = d.getFullYear() - 2000;
  const packed =
    ((year & 0x3f) << 26) |
    (((d.getMonth() + 1) & 0x0f) << 22) |
    ((d.getDate() & 0x1f) << 17) |
    ((d.getHours() & 0x1f) << 12) |
    ((d.getMinutes() & 0x3f) << 6) |
    (d.getSeconds() & 0x3f);
  return packed >>> 0;
}

// ---- frame description for the UART monitor ----
export function describeChannelsFrame(bytes: Uint8Array, numCh: number): string {
  const ticks = decodeChannelsPacket(bytes);
  const arm = bytes.length === 27 ? ` ARM=${bytes[25]}` : '';
  const chList = ticks
    .slice(0, numCh)
    .map((tk) => `${ticksToUs(tk).toFixed(0)}\u00B5s`)
    .join(' ');
  return `RC_CHANNELS_PACKED ${numCh}ch: ${chList}${arm}`;
}

export function describeTelemetryFrame(bytes: Uint8Array): string {
  const type = bytes[2];
  const b = bytes;
  const s16 = (i: number) => ((b[i] << 8) | b[i + 1]) | 0;
  switch (type) {
    case TYPE_LINK:
      return `LINK rxRSSI1=${s8(b[3])}dBm rxRSSI2=${s8(b[4])}dBm LQ=${b[5]}% SNR=${s8(b[6])}dB rfMode=${b[8]} pwr=100mW`;
    case TYPE_BATTERY:
      return `BATTERY ${((s16(3) / 10).toFixed(1))}V ${((s16(5) / 10).toFixed(1))}A cap=${(b[7] << 16) | (b[8] << 8) | b[9]}mAh remain=${b[10]}%`;
    case TYPE_GPS: {
      const lat = i32(b, 3) / 1e7;
      const lon = i32(b, 7) / 1e7;
      return `GPS lat=${lat.toFixed(5)} lon=${lon.toFixed(5)} spd=${(i16(b, 11) / 100).toFixed(2)}m/s hdg=${(i16(b, 13) / 100).toFixed(1)}\u00B0 alt=${(i16(b, 15) - 1000)}m sats=${b[17]}`;
    }
    case TYPE_ATTITUDE:
      return `ATTITUDE pitch=${(s16(3) / 10000).toFixed(3)} roll=${(s16(5) / 10000).toFixed(3)} yaw=${(s16(7) / 10000).toFixed(3)} rad`;
    case TYPE_FLIGHT_MODE:
      return `FLIGHT_MODE "${String.fromCharCode(b[3], b[4], b[5], b[6])}"`;
    case TYPE_VARIO:
      return `VARIO ${s16(3)}cm/s`;
    case TYPE_BARO_ALT:
      return `BARO_ALT ${s16(3) & 0x7fff}m`;
    default:
      return `${TYPE_NAMES[type] ?? '0x' + type.toString(16)}`;
  }
}

function s8(v: number): number {
  return v > 127 ? v - 256 : v;
}
function i16(b: Uint8Array, i: number): number {
  return ((b[i] << 8) | b[i + 1]) | 0;
}
function i32(b: Uint8Array, i: number): number {
  return (((b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3]) | 0) >>> 0;
}

export const engine = new Engine();
