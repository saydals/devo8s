/**
 * CRSF protocol engine — ported from src/protocol/crsf_uart.c and src/crsf.h
 * of https://github.com/saydals/devo8s (Deviation firmware, devo8 target).
 *
 * Frame format: [address][length][type][payload][crc8]
 *   length = size of (type + payload + crc)
 *   crc8   = CRC8 over (type + payload), polynomial 0xD5 table
 */

// Device addresses (crsf.h)
export const ADDR_BROADCAST = 0x00;
export const ADDR_FC = 0xc8;
export const UART_SYNC = 0xc8;
export const ADDR_RADIO = 0xea; // Radio Transmitter (module -> radio frames)
export const ADDR_RECEIVER = 0xec;
export const ADDR_MODULE = 0xee; // Crossfire transmitter module (radio -> module frames)
export const ADDR_ELRS_LUA = 0xef;

// Frame types (crsf.h)
export const TYPE_GPS = 0x02;
export const TYPE_VARIO = 0x07;
export const TYPE_BATTERY = 0x08;
export const TYPE_BARO_ALT = 0x09;
export const TYPE_AIRSPEED = 0x0a;
export const TYPE_HEARTBEAT = 0x0b;
export const TYPE_LINK = 0x14;
export const TYPE_CHANNELS = 0x16;
export const TYPE_RX_ID = 0x1c;
export const TYPE_TX_ID = 0x1d;
export const TYPE_ATTITUDE = 0x1e;
export const TYPE_FLIGHT_MODE = 0x21;
export const TYPE_PING_DEVICES = 0x28;
export const TYPE_DEVICE_INFO = 0x29;
export const TYPE_ELRS_INFO = 0x2e;
export const TYPE_RADIO_ID = 0x3a;

export const TYPE_NAMES: Record<number, string> = {
  [TYPE_GPS]: 'GPS',
  [TYPE_VARIO]: 'Vario',
  [TYPE_BATTERY]: 'Battery',
  [TYPE_BARO_ALT]: 'BaroAlt',
  [TYPE_AIRSPEED]: 'AirSpeed',
  [TYPE_HEARTBEAT]: 'Heartbeat',
  [TYPE_LINK]: 'LinkStats',
  [TYPE_CHANNELS]: 'Channels',
  [TYPE_RX_ID]: 'RxID',
  [TYPE_TX_ID]: 'TxID',
  [TYPE_ATTITUDE]: 'Attitude',
  [TYPE_FLIGHT_MODE]: 'FlightMode',
  [TYPE_PING_DEVICES]: 'PingDevices',
  [TYPE_DEVICE_INFO]: 'DeviceInfo',
  [TYPE_ELRS_INFO]: 'ELRSInfo',
  [TYPE_RADIO_ID]: 'RadioID',
};

// CRSF frame periods (crsf_uart.c)
export const CRSF_FRAME_PERIOD = 4000; // us — 250Hz
export const CRSF_FRAME_PERIOD_MIN = 850; // us
export const CRSF_FRAME_PERIOD_MAX = 50000; // us
export const CRSF_CHANNELS = 16;
export const CRSF_PACKET_SIZE = 26;

// bitrates[] from crsf_uart.c
export const CRSF_BITRATES = [400000, 1870000, 2000000, 2250000];
export const CRSF_BITRATE_LABELS = ['400K', '1.87M', '2.00M', '2.25M'];

// crc8tab — CRC implementation from CRSF protocol document rev7 (poly 0xD5)
const CRC8TAB: number[] = [
  0x00, 0xd5, 0x7f, 0xaa, 0xfe, 0x2b, 0x81, 0x54, 0x29, 0xfc, 0x56, 0x83, 0xd7, 0x02, 0xa8, 0x7d,
  0x52, 0x87, 0x2d, 0xf8, 0xac, 0x79, 0xd3, 0x06, 0x7b, 0xae, 0x04, 0xd1, 0x85, 0x50, 0xfa, 0x2f,
  0xa4, 0x71, 0xdb, 0x0e, 0x5a, 0x8f, 0x25, 0xf0, 0x8d, 0x58, 0xf2, 0x27, 0x73, 0xa6, 0x0c, 0xd9,
  0xf6, 0x23, 0x89, 0x5c, 0x08, 0xdd, 0x77, 0xa2, 0xdf, 0x0a, 0xa0, 0x75, 0x21, 0xf4, 0x5e, 0x8b,
  0x9d, 0x48, 0xe2, 0x37, 0x63, 0xb6, 0x1c, 0xc9, 0xb4, 0x61, 0xcb, 0x1e, 0x4a, 0x9f, 0x35, 0xe0,
  0xcf, 0x1a, 0xb0, 0x65, 0x31, 0xe4, 0x4e, 0x9b, 0xe6, 0x33, 0x99, 0x4c, 0x18, 0xcd, 0x67, 0xb2,
  0x39, 0xec, 0x46, 0x93, 0xc7, 0x12, 0xb8, 0x6d, 0x10, 0xc5, 0x6f, 0xba, 0xee, 0x3b, 0x91, 0x44,
  0x6b, 0xbe, 0x14, 0xc1, 0x95, 0x40, 0xea, 0x3f, 0x42, 0x97, 0x3d, 0xe8, 0xbc, 0x69, 0xc3, 0x16,
  0xef, 0x3a, 0x90, 0x45, 0x11, 0xc4, 0x6e, 0xbb, 0xc6, 0x13, 0xb9, 0x6c, 0x38, 0xed, 0x47, 0x92,
  0xbd, 0x68, 0xc2, 0x17, 0x43, 0x96, 0x3c, 0xe9, 0x94, 0x41, 0xeb, 0x3e, 0x6a, 0xbf, 0x15, 0xc0,
  0x4b, 0x9e, 0x34, 0xe1, 0xb5, 0x60, 0xca, 0x1f, 0x62, 0xb7, 0x1d, 0xc8, 0x9c, 0x49, 0xe3, 0x36,
  0x19, 0xcc, 0x66, 0xb3, 0xe7, 0x32, 0x98, 0x4d, 0x30, 0xe5, 0x4f, 0x9a, 0xce, 0x1b, 0xb1, 0x64,
  0x72, 0xa7, 0x0d, 0xd8, 0x8c, 0x59, 0xf3, 0x26, 0x5b, 0x8e, 0x24, 0xf1, 0xa5, 0x70, 0xda, 0x0f,
  0x20, 0xf5, 0x5f, 0x8a, 0xde, 0x0b, 0xa1, 0x74, 0x09, 0xdc, 0x76, 0xa3, 0xf7, 0x22, 0x88, 0x5d,
  0xd6, 0x03, 0xa9, 0x7c, 0x28, 0xfd, 0x57, 0x82, 0xff, 0x2a, 0x80, 0x55, 0x01, 0xd4, 0x7e, 0xab,
  0x84, 0x51, 0xfb, 0x2e, 0x7a, 0xaf, 0x05, 0xd0, 0xad, 0x78, 0xd2, 0x07, 0x53, 0x86, 0x2c, 0xf9,
];

export function crsf_crc8(bytes: number[] | Uint8Array, len = bytes.length): number {
  let crc = 0;
  for (let i = 0; i < len; i++) {
    crc = CRC8TAB[crc ^ bytes[i]];
  }
  return crc;
}

/** Channel scale from build_rcdata_pkt(): STICK_SCALE = 800, CHAN_MAX_VALUE = 10000
 *  ticks = chan*800/10000 + 992 (11-bit, center 992) */
export const CHAN_MAX_VALUE = 10000;
export const STICK_SCALE = 800;

/**
 * Port of build_rcdata_pkt() from crsf_uart.c.
 * channels: 16 values in Deviation units (-10000..10000).
 * numChannels: Model.num_channels (channels beyond get midpoint 992).
 * elrsArm: 0 = none, 1 = arm byte follows (ELRS v4+ extension when
 *          PROTO_OPTS_ELRSARM > 0 selects a virtual channel).
 * Returns the full frame bytes.
 */
export function buildChannelsPacket(
  channels: number[],
  numChannels: number,
  elrsArm: 0 | 1,
  armValue: number,
): Uint8Array {
  const ch: number[] = new Array(CRSF_CHANNELS);
  for (let i = 0; i < CRSF_CHANNELS; i++) {
    ch[i] =
      i < numChannels
        ? Math.floor((channels[i] * STICK_SCALE) / CHAN_MAX_VALUE + 992)
        : 992; // midpoint
  }

  const packet = new Uint8Array(CRSF_PACKET_SIZE + 1);
  packet[0] = ADDR_MODULE;
  packet[1] = 24; // length of type + payload + crc
  packet[2] = TYPE_CHANNELS;

  packet[3] = ch[0] & 0x07ff;
  packet[4] = ((ch[0] & 0x07ff) >> 8) | ((ch[1] & 0x07ff) << 3);
  packet[5] = ((ch[1] & 0x07ff) >> 5) | ((ch[2] & 0x07ff) << 6);
  packet[6] = (ch[2] & 0x07ff) >> 2;
  packet[7] = ((ch[2] & 0x07ff) >> 10) | ((ch[3] & 0x07ff) << 1);
  packet[8] = ((ch[3] & 0x07ff) >> 7) | ((ch[4] & 0x07ff) << 4);
  packet[9] = ((ch[4] & 0x07ff) >> 4) | ((ch[5] & 0x07ff) << 7);
  packet[10] = (ch[5] & 0x07ff) >> 1;
  packet[11] = ((ch[5] & 0x07ff) >> 9) | ((ch[6] & 0x07ff) << 2);
  packet[12] = ((ch[6] & 0x07ff) >> 6) | ((ch[7] & 0x07ff) << 5);
  packet[13] = (ch[7] & 0x07ff) >> 3;
  packet[14] = ch[8] & 0x07ff;
  packet[15] = ((ch[8] & 0x07ff) >> 8) | ((ch[9] & 0x07ff) << 3);
  packet[16] = ((ch[9] & 0x07ff) >> 5) | ((ch[10] & 0x07ff) << 6);
  packet[17] = (ch[10] & 0x07ff) >> 2;
  packet[18] = ((ch[10] & 0x07ff) >> 10) | ((ch[11] & 0x07ff) << 1);
  packet[19] = ((ch[11] & 0x07ff) >> 7) | ((ch[12] & 0x07ff) << 4);
  packet[20] = ((ch[12] & 0x07ff) >> 4) | ((ch[13] & 0x07ff) << 7);
  packet[21] = (ch[13] & 0x07ff) >> 1;
  packet[22] = ((ch[13] & 0x07ff) >> 9) | ((ch[14] & 0x07ff) << 2);
  packet[23] = ((ch[14] & 0x07ff) >> 6) | ((ch[15] & 0x07ff) << 5);
  packet[24] = (ch[15] & 0x07ff) >> 3;

  let len = CRSF_PACKET_SIZE;
  let p = 25;
  if (elrsArm) {
    // ELRS arming extension: length 25, extra byte = 1 when armed
    packet[1] = 25;
    packet[p] = armValue > 0 ? 1 : 0;
    p += 1;
    len = packet[1] + 2;
  }
  packet[p] = crsf_crc8(packet.slice(2, p));
  return packet.slice(0, len);
}

/** Build a module -> radio telemetry frame (destination ADDR_RADIO). */
export function buildTelemetryFrame(type: number, payload: number[]): Uint8Array {
  const bytes = [ADDR_RADIO, payload.length + 2, type, ...payload];
  const crc = crsf_crc8(bytes.slice(2));
  bytes.push(crc);
  return new Uint8Array(bytes);
}

export function decodeChannelsPacket(bytes: Uint8Array): number[] {
  // reverse of buildChannelsPacket — 11-bit channel ticks
  const ch: number[] = [];
  const b = (i: number) => bytes[i];
  ch[0] = (b(3) | ((b(4) & 0x07) << 8)) & 0x07ff;
  ch[1] = ((b(4) >> 3) | (b(5) << 5)) & 0x07ff;
  ch[2] = ((b(5) >> 6) | (b(6) << 2) | (b(7) << 10)) & 0x07ff;
  ch[3] = ((b(7) >> 1) | (b(8) << 7)) & 0x07ff;
  ch[4] = ((b(8) >> 4) | (b(9) << 4)) & 0x07ff;
  ch[5] = ((b(9) >> 7) | (b(10) << 1) | (b(11) << 9)) & 0x07ff;
  ch[6] = ((b(11) >> 2) | (b(12) << 6)) & 0x07ff;
  ch[7] = ((b(12) >> 5) | (b(13) << 3)) & 0x07ff;
  ch[8] = (b(14) | ((b(15) & 0x07) << 8)) & 0x07ff;
  ch[9] = ((b(15) >> 3) | (b(16) << 5)) & 0x07ff;
  ch[10] = ((b(16) >> 6) | (b(17) << 2) | (b(18) << 10)) & 0x07ff;
  ch[11] = ((b(18) >> 1) | (b(19) << 7)) & 0x07ff;
  ch[12] = ((b(19) >> 4) | (b(20) << 4)) & 0x07ff;
  ch[13] = ((b(20) >> 7) | (b(21) << 1) | (b(22) << 9)) & 0x07ff;
  ch[14] = ((b(22) >> 2) | (b(23) << 6)) & 0x07ff;
  ch[15] = ((b(23) >> 5) | (b(24) << 3)) & 0x07ff;
  return ch;
}

/** microseconds for a channel tick: TICKS_TO_US(x) = (x-992)*5/8 + 1500 */
export function ticksToUs(t: number): number {
  return ((t - 992) * 5) / 8 + 1500;
}
