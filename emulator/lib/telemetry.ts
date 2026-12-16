/**
 * Telemetry state and display formatting — ported from
 * src/telemetry/telem_crsf.c, src/telemetry.c and src/protocol/crsf_uart.c
 * (processCrossfireTelemetryFrame) of saydals/devo8s.
 */

import { TYPE_ATTITUDE, TYPE_BATTERY, TYPE_FLIGHT_MODE, TYPE_GPS, TYPE_LINK, TYPE_VARIO, TYPE_BARO_ALT, crsf_crc8, ADDR_RADIO } from './crsf';

// Telemetry value ids (telemetry.h crossfire_telem_t + GPS ids)
export const T = {
  RX_RSSI1: 1,
  RX_RSSI2: 2,
  RX_QUALITY: 3,
  RX_SNR: 4,
  RX_ANTENNA: 5,
  RF_MODE: 6,
  TX_POWER: 7,
  TX_RSSI: 8,
  TX_QUALITY: 9,
  TX_SNR: 10,
  BATT_VOLTAGE: 11,
  BATT_CURRENT: 12,
  BATT_CAPACITY: 13,
  ATTITUDE_PITCH: 14,
  ATTITUDE_ROLL: 15,
  ATTITUDE_YAW: 16,
  FLIGHT_MODE: 17,
  VTX_FREQ: 18,
  VTX_PITMODE: 19,
  VTX_POWER: 20,
  BATT_REMAINING: 21,
  VERTSPD: 22,
  ALTITUDE: 23,
  RX_RSSI_PERC: 24,
  RX_RF_POWER: 25,
  TX_FPS: 26,
  TX_RF_POWER: 27,
  TX_RSSI_PERC: 28,
  AIRSPEED: 29,
  RPM_SRC: 30,
  RPM_1: 31,
  TEMP_SRC: 32,
  TEMP_1: 33,
  VTX_SRC: 34,
  VTX_PITCTRL: 35,
  VTX_PITSW: 36,
} as const;

// GPS ids as strings to avoid caring about the exact enum packing
export const GPS_KEYS = {
  LAT: 'gps_lat',
  LONG: 'gps_long',
  ALT: 'gps_alt',
  SPEED: 'gps_speed',
  TIME: 'gps_time',
  SATCOUNT: 'gps_sats',
  HEADING: 'gps_heading',
} as const;

export interface TelemetryState {
  values: Record<number, number>;
  lastUpdated: Record<number, number>;
  gps: {
    lat: number; // seconds*1000 (deg*3600000)
    long: number;
    alt: number; // mm
    velocity: number; // mm/s
    heading: number; // 0.01 deg
    satcount: number;
    time: number; // packed RTC-like value
  };
}

/** Faithful port of _get_value_str() from telemetry.c — verified against the
 *  compiled C original (includes the trailing-digit quirk, e.g. 120@3dec -> "0.12R"). */
export function getValueStr(value: number, decimals: number, unit: string): string {
  const neg = value < 0;
  if (neg) value = -value;
  // sprintf("%0*d", 1+decimals) — zero pad to that width
  const width = 1 + decimals;
  let s = String(value);
  if (s.length < width) s = s.padStart(width, '0');
  let len = s.length;
  if (decimals > 0 && len <= 2 + decimals && value !== 0) {
    const pt = len - decimals;
    const out = s.slice(0, pt) + '.' + s.slice(pt); // shifted string, length len+1
    len += len < 4 ? 1 : 0;
    return (neg ? '-' : '') + out.slice(0, len) + unit;
  }
  len -= decimals;
  return (neg ? '-' : '') + s.slice(0, len) + unit;
}

// power_values[] from crsf_uart.c TYPE_LINK handling
const POWER_VALUES = [0, 10, 25, 100, 500, 1000, 2000, 250, 50];

/** port of _crsf_str_by_value() (relevant ids) for LCD display */
export function crsfValueStr(id: number, value: number, gpsVal?: string): string {
  switch (id) {
    case T.TX_SNR:
    case T.TX_RSSI:
    case T.RX_SNR:
    case T.RX_RSSI1:
    case T.RX_RSSI2:
      return getValueStr(value, 0, 'D');
    case T.FLIGHT_MODE:
      return flightModeStr(value);
    case T.RF_MODE:
    case T.RX_ANTENNA:
    case T.RX_RSSI_PERC:
    case T.TX_RSSI_PERC:
    case T.BATT_REMAINING:
    case T.TX_QUALITY:
    case T.RX_QUALITY:
      return getValueStr(value, 0, '%');
    case T.TX_POWER:
      return getValueStr(value, 0, 'w');
    case T.BATT_VOLTAGE:
      return getValueStr(value, 1, 'V');
    case T.BATT_CURRENT:
      return getValueStr(value, 1, 'A');
    case T.BATT_CAPACITY:
      return getValueStr(value, 0, 'a');
    case T.ATTITUDE_PITCH:
    case T.ATTITUDE_ROLL:
    case T.ATTITUDE_YAW:
      return getValueStr(value, 3, 'R');
    case T.VERTSPD:
      return getValueStr(value, 2, 's');
    case T.ALTITUDE:
      return getValueStr(value, 2, 'm');
    case T.RX_RF_POWER:
    case T.TX_RF_POWER:
      return getValueStr(value, 0, 'd');
    case T.TX_FPS:
      return getValueStr(value, 0, 'H');
    case T.AIRSPEED:
      return getValueStr(value, 0, 'k');
    case T.RPM_1:
      return getValueStr(value, 0, '');
    case T.TEMP_1:
      return getValueStr(value, 0, 'C');
    default:
      return '';
  }
}

function flightModeStr(value: number): string {
  // value packs 4 ascii bytes
  const chars = [
    String.fromCharCode((value >> 0) & 0xff),
    String.fromCharCode((value >> 8) & 0xff),
    String.fromCharCode((value >> 16) & 0xff),
    String.fromCharCode((value >> 24) & 0xff),
  ];
  return chars.join('');
}

export function packFlightMode(str4: string): number {
  const s = (str4 + '    ').slice(0, 4);
  return (
    (s.charCodeAt(0)) |
    (s.charCodeAt(1) << 8) |
    (s.charCodeAt(2) << 16) |
    (s.charCodeAt(3) << 24)
  );
}

// short names (labels) — _crsf_short_name
export function telemShortName(id: number | string): string {
  if (typeof id === 'string') {
    switch (id) {
      case GPS_KEYS.LAT: return 'Latitude';
      case GPS_KEYS.LONG: return 'Longitude';
      case GPS_KEYS.ALT: return 'Altitude';
      case GPS_KEYS.SPEED: return 'Speed';
      case GPS_KEYS.TIME: return 'Time';
      case GPS_KEYS.SATCOUNT: return 'Sats';
      case GPS_KEYS.HEADING: return 'Heading';
    }
    return '';
  }
  switch (id) {
    case T.TX_SNR: return 'tx SNR';
    case T.TX_RSSI: return 'txRSSI';
    case T.RX_SNR: return 'rx SNR';
    case T.RX_RSSI1: return 'rxRSSI1';
    case T.RX_RSSI2: return 'rxRSSI2';
    case T.RF_MODE: return 'RFMode';
    case T.RX_ANTENNA: return 'ANT';
    case T.TX_POWER: return 'Power';
    case T.RX_QUALITY: return 'rxQual';
    case T.TX_QUALITY: return 'txQual';
    case T.BATT_VOLTAGE: return 'Volt';
    case T.BATT_CURRENT: return 'Curr';
    case T.BATT_CAPACITY: return 'Cap';
    case T.ATTITUDE_PITCH: return 'Pitch';
    case T.ATTITUDE_ROLL: return 'Roll';
    case T.ATTITUDE_YAW: return 'Yaw';
    case T.FLIGHT_MODE: return 'FMode';
    case T.BATT_REMAINING: return 'Remain';
    case T.VERTSPD: return 'Vario';
    case T.ALTITUDE: return 'Alt';
    case T.RX_RF_POWER: return 'RxRfP';
    case T.TX_RF_POWER: return 'TxRfP';
    case T.RPM_1: return 'RPM1';
    case T.TEMP_1: return 'TEMP1';
    default: return '';
  }
}

export function telemValueStr(telem: TelemetryState, id: number | string): string {
  if (typeof id === 'string') {
    const g = telem.gps;
    switch (id) {
      case GPS_KEYS.LAT:
      case GPS_KEYS.LONG: {
        let v = id === GPS_KEYS.LAT ? g.lat : g.long;
        const letter = (id === GPS_KEYS.LAT ? (v < 0 ? 'S' : 'N') : v < 0 ? 'W' : 'E');
        if (v < 0) v = -v;
        const h = Math.floor(v / 1000 / 60 / 60);
        const m = Math.floor((v - h * 3600000) / 1000 / 60);
        const s = Math.floor((v - h * 3600000 - m * 60000) / 1000);
        const ss = Math.floor(v % 1000);
        return `${letter} ${String(h).padStart(3, ' ')}\u00B0 ${String(m).padStart(2, '0')}' ${String(s).padStart(2, '0')}.${String(ss).padStart(3, '0')}"`;
      }
      case GPS_KEYS.ALT: {
        let v = g.alt;
        const neg = v < 0 ? '-' : '';
        v = Math.abs(v);
        return `${neg}${Math.floor(v / 1000)}.${String(v % 1000).padStart(3, '0')}m`;
      }
      case GPS_KEYS.SPEED: {
        const v = g.velocity * 3600 / 1000;
        return `${Math.floor(v / 1000)}.${String(Math.floor(v % 1000)).padStart(3, '0')}km/h`;
      }
      case GPS_KEYS.TIME: {
        const t = g.time >>> 0;
        const year = 2000 + ((t >> 26) & 0x3f);
        const month = (t >> 22) & 0x0f;
        const day = (t >> 17) & 0x1f;
        const hour = (t >> 12) & 0x1f;
        const min = (t >> 6) & 0x3f;
        const sec = t & 0x3f;
        return `${String(hour).padStart(2, ' ')}:${String(min).padStart(2, '0')}:${String(sec).padStart(2, '0')} ${year}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}`;
      }
      case GPS_KEYS.SATCOUNT:
        return String(g.satcount);
      case GPS_KEYS.HEADING:
        return getValueStr(g.heading, 1, '\u00B0');
    }
    return '';
  }
  return crsfValueStr(id, telem.values[id] ?? 0);
}

/**
 * Apply a module->radio telemetry frame to the telemetry state — port of
 * processCrossfireTelemetryFrame() with the unit conversions used by the
 * devo8 firmware display path (see analysis of _get_value_str consumers).
 * frames: full frame bytes [addr][len][type][payload][crc]
 */
export function applyTelemetryFrame(telem: TelemetryState, frame: number[] | Uint8Array) {
  const b = frame;
  const id = b[2];
  const rd = (idx: number, len: number): number => {
    // getCrossfireTelemetryValue: signed big-endian with 0x80 sign extension
    let v = b[idx] & 0x80 ? -1 : 0;
    let result = false;
    for (let i = 0; i < len; i++) {
      v <<= 8;
      if (b[idx + i] !== 0xff) result = true;
      v += b[idx + i];
    }
    return result ? v : 0;
  };
  switch (id) {
    case TYPE_LINK: {
      // for i=1..TELEM_CRSF_TX_SNR (10 values starting at byte 3)
      const rxQual = rd(3 + 2, 1);
      const txQual = rd(3 + 8, 1);
      if (rxQual === 0 && txQual === 0) {
        // Receiver link lost: preserve previous link stats and let them go stale
        break;
      }
      const ids = [T.RX_RSSI1, T.RX_RSSI2, T.RX_QUALITY, T.RX_SNR, T.RX_ANTENNA, T.RF_MODE, T.TX_POWER, T.TX_RSSI, T.TX_QUALITY, T.TX_SNR];
      const now = Date.now();
      for (let i = 0; i < ids.length; i++) {
        let v = rd(3 + i, 1);
        if (ids[i] === T.TX_POWER) {
          if (v >= 0 && v < POWER_VALUES.length) v = POWER_VALUES[v];
          else continue;
        }
        telem.values[ids[i]] = v;
        telem.lastUpdated[ids[i]] = now;
      }
      break;
    }
    case TYPE_BATTERY: {
      const now = Date.now();
      const v = rd(3, 2);
      if (v) { telem.values[T.BATT_VOLTAGE] = v; telem.lastUpdated[T.BATT_VOLTAGE] = now; } // decivolts for the display path
      const c = rd(5, 2);
      if (c) { telem.values[T.BATT_CURRENT] = c; telem.lastUpdated[T.BATT_CURRENT] = now; }
      const cap = rd(7, 3);
      if (cap) { telem.values[T.BATT_CAPACITY] = cap; telem.lastUpdated[T.BATT_CAPACITY] = now; }
      const rem = rd(10, 1);
      if (rem) { telem.values[T.BATT_REMAINING] = rem; telem.lastUpdated[T.BATT_REMAINING] = now; }
      break;
    }
    case TYPE_GPS: {
      const lat = rd(3, 4);
      if (lat) telem.gps.lat = Math.floor(lat / 25) * 9;
      const lon = rd(7, 4);
      if (lon) telem.gps.long = Math.floor(lon / 25) * 9;
      const vel = rd(11, 2);
      if (vel) telem.gps.velocity = vel * 10; // mm/s for display
      const head = rd(13, 2);
      if (head) telem.gps.heading = head;
      const alt = rd(15, 2);
      if (alt) telem.gps.alt = (alt - 1000) * 1000; // mm for display
      const sats = rd(17, 1);
      if (sats) telem.gps.satcount = sats;
      break;
    }
    case TYPE_ATTITUDE: {
      const now = Date.now();
      const pitch = rd(3, 2);
      if (pitch) { telem.values[T.ATTITUDE_PITCH] = Math.trunc(pitch / 10); telem.lastUpdated[T.ATTITUDE_PITCH] = now; }
      const roll = rd(5, 2);
      if (roll) { telem.values[T.ATTITUDE_ROLL] = Math.trunc(roll / 10); telem.lastUpdated[T.ATTITUDE_ROLL] = now; }
      const yaw = rd(7, 2);
      if (yaw) { telem.values[T.ATTITUDE_YAW] = Math.trunc(yaw / 10); telem.lastUpdated[T.ATTITUDE_YAW] = now; }
      break;
    }
    case TYPE_FLIGHT_MODE: {
      const now = Date.now();
      telem.values[T.FLIGHT_MODE] =
        b[3] | (b[4] << 8) | (b[5] << 16) | (b[6] << 24);
      telem.lastUpdated[T.FLIGHT_MODE] = now;
      break;
    }
    case TYPE_VARIO: {
      const now = Date.now();
      const v = rd(3, 2);
      if (v) { telem.values[T.VERTSPD] = v; telem.lastUpdated[T.VERTSPD] = now; }
      break;
    }
    case TYPE_BARO_ALT: {
      const now = Date.now();
      let v = rd(3, 2);
      if (v) {
        if (v & 0x8000) {
          v &= ~0x8000;
          v *= 100; // cm
        } else {
          v = (v - 10000) * 10;
        }
        telem.values[T.ALTITUDE] = v;
        telem.lastUpdated[T.ALTITUDE] = now;
      }
      break;
    }
  }
  // (ELRS_INFO and device-info frames are not consumed when
  //  SUPPORT_CRSF_CONFIG == 0, as in the devo8 build)
}

export function telemetryFrameOk(frame: number[] | Uint8Array): boolean {
  const len = frame[1];
  const crc = crsf_crc8(frame.slice(2, 2 + len - 1));
  return crc === frame[len + 1];
}

export const RADIO_ADDR = ADDR_RADIO;
