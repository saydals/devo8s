/**
 * Protocol table — compiled from src/protocol/protocol.h (PROTODEF list),
 * the PROTOCMD_NUMCHAN / PROTOCMD_DEFAULT_NUMCHAN values in each protocol
 * implementation and the *_opts[] arrays of
 * https://github.com/saydals/devo8s (devo8 build: BUILD_TYPE=0).
 *
 * Radio module enum (target.h): CYRF6936=0, A7105=1, CC2500=2, NRF24L01=3,
 * MULTIMOD=4, R9M=5, TX_MODULE_LAST=6.
 * With the 4-in-1 multi-module installed on SPI1 all four SPI chips are
 * available; UART protocols (PPM/USBHID/CRSF/SBUS/SUMD) use the trainer
 * port (USART1 PA9/PA10) and are always present; PXX maps to R9M.
 */

export type RadioModule =
  | 'CYRF6936'
  | 'A7105'
  | 'CC2500'
  | 'NRF24L01'
  | 'MULTIMOD'
  | 'R9M'
  | 'TX_MODULE_LAST';

export interface ProtoOpt {
  label: string;
  /** choices; numeric ranges are given as [min, max] or [min, max, step] */
  choices: string[];
  numeric?: { min: number; max: number; step?: number; small?: number };
}

export interface ProtocolDef {
  /** protocol enum value (index) as in Deviation */
  id: number;
  name: string;
  module: RadioModule;
  numChannels: number;
  defaultChannels: number;
  /** options array as in the firmware's PROTOCMD_GETOPTIONS (crsf_opts etc.) */
  opts: ProtoOpt[] | null;
  telemetry?: boolean;
}

function opts(list: [string, string[]][]): ProtoOpt[] {
  return list.map(([label, choices]) => {
    const nums = choices.map((c) => Number(c));
    const numeric =
      choices.length >= 2 &&
      nums.every((n) => !Number.isNaN(n)) &&
      /^\s*-?\d/.test(choices[0]) &&
      /^\s*-?\d/.test(choices[1]);
    if (numeric) {
      const o: ProtoOpt = {
        label,
        choices,
        numeric: { min: nums[0], max: nums[1] },
      };
      if (choices.length >= 3 && !Number.isNaN(nums[2])) {
        // packed step: low 16 bits big step, high 16 bits small step (655361 = 10/1)
        o.numeric!.step = nums[2] & 0xffff;
        o.numeric!.small = (nums[2] >> 16) & 0xffff;
      }
      return o;
    }
    return { label, choices };
  });
}

// CRSF options — exactly crsf_opts[] from crsf_uart.c
export const CRSF_OPTS: ProtoOpt[] = [
  { label: 'Bit Rate', choices: ['400K', '1.87M', '2.00M', '2.25M'] },
  { label: 'Show Hidden', choices: ['No', 'Yes'] },
  {
    label: 'ELRS Arm',
    choices: ['CH5', 'Virt1', 'Virt2', 'Virt3', 'Virt4', 'Virt5', 'Virt6', 'Virt7', 'Virt8', 'Virt9', 'Virt10'],
  },
  { label: 'Duplex', choices: ['Half (Ext)', 'Full (Int)'] },
];

export const PROTOCOLS: ProtocolDef[] = [
  // --- CYRF6936 (on the 4-in-1) ---
  { id: 0, name: 'None', module: 'TX_MODULE_LAST', numChannels: 0, defaultChannels: 0, opts: null },
  {
    id: 1, name: 'DEVO', module: 'CYRF6936', numChannels: 12, defaultChannels: 8, telemetry: true,
    opts: opts([
      ['Telemetry', ['Std', 'X350', 'Off']],
      ['Freq-Fine', ['-1000', '1000', '655361']],
    ]),
  },
  {
    id: 2, name: 'WK2801', module: 'CYRF6936', numChannels: 8, defaultChannels: 8,
    opts: null,
  },
  {
    id: 3, name: 'WK2601', module: 'CYRF6936', numChannels: 7, defaultChannels: 6,
    opts: opts([
      ['Chan mode', ['5+1', 'Heli', '6+1']],
      ['COL Inv', ['Normal', 'Inverted']],
      ['COL Limit', ['-100', '100']],
    ]),
  },
  { id: 4, name: 'WK2401', module: 'CYRF6936', numChannels: 4, defaultChannels: 4, opts: null },
  {
    id: 5, name: 'DSM2', module: 'CYRF6936', numChannels: 12, defaultChannels: 7, telemetry: true,
    opts: opts([
      ['Telemetry', ['Off', 'On']],
      ['OrangeRx', ['No', 'Yes']],
      ['Freq-Fine', ['-1000', '1000', '655361']],
      ['HighSpeed', ['Off', 'On']],
      ['F.Log filter', ['Off', 'On']],
    ]),
  },
  {
    id: 6, name: 'DSMX', module: 'CYRF6936', numChannels: 12, defaultChannels: 7, telemetry: true,
    opts: opts([
      ['Telemetry', ['Off', 'On']],
      ['OrangeRx', ['No', 'Yes']],
      ['Freq-Fine', ['-1000', '1000', '655361']],
      ['HighSpeed', ['Off', 'On']],
      ['F.Log filter', ['Off', 'On']],
    ]),
  },
  {
    id: 7, name: 'J6Pro', module: 'CYRF6936', numChannels: 12, defaultChannels: 6,
    opts: opts([['Freq-Fine', ['-1000', '1000', '655361']]]),
  },
  {
    id: 8, name: 'WFLY', module: 'CYRF6936', numChannels: 9, defaultChannels: 9,
    opts: opts([['Freq-Fine', ['-1000', '1000', '655361']]]),
  },
  // --- A7105 ---
  {
    id: 9, name: 'Flysky', module: 'A7105', numChannels: 12, defaultChannels: 8,
    opts: opts([
      ['WLToys ext.', ['Off', 'V9x9', 'V6x6', 'V912', 'CX20']],
      ['Freq Tune', ['-300', '300', '655361']],
    ]),
  },
  {
    id: 10, name: 'AFHDS-2A', module: 'A7105', numChannels: 14, defaultChannels: 8,
    opts: opts([
      ['Outputs', ['PWM/IBUS', 'PPM/IBUS', 'PWM/SBUS', 'PPM/SBUS']],
      ['Servo Hz', ['50', '400', '5']],
      ['LQI output', ['None', 'Ch5', 'Ch6', 'Ch7', 'Ch8', 'Ch9', 'Ch10', 'Ch11', 'Ch12', 'Ch13', 'Ch14']],
      ['Freq Tune', ['-300', '300', '655361']],
      ['RX ID', ['-32768', '32767', '1']],
      ['RX ID2', ['-32768', '32767', '1']],
      ['Telem Out', ['Disabled', 'Enabled']],
    ]),
  },
  // (Hubsan4 requires BUILD_TYPE == 1 — not in the devo8 build)
  {
    id: 11, name: 'Joysway', module: 'A7105', numChannels: 4, defaultChannels: 4,
    opts: opts([['Freq Tune', ['-300', '300', '655361']]]),
  },
  {
    id: 12, name: 'Bugs3', module: 'A7105', numChannels: 10, defaultChannels: 10,
    opts: opts([['Freq Tune', ['-300', '300', '655361']]]),
  },
  // --- CC2500 ---
  {
    id: 13, name: 'Frsky', module: 'CC2500', numChannels: 8, defaultChannels: 8, telemetry: true,
    opts: opts([
      ['Telemetry', ['On', 'Off']],
      ['Freq-Fine', ['-127', '127']],
      ['Freq-Coarse', ['-127', '127']],
      ['AD2GAIN', ['1', '255']],
      ['RSSIChan', ['None', 'LastChan']],
    ]),
  },
  {
    id: 14, name: 'Frsky-V8', module: 'CC2500', numChannels: 8, defaultChannels: 8,
    opts: opts([
      ['Freq-Fine', ['-127', '127']],
      ['Freq-Coarse', ['-127', '127']],
    ]),
  },
  {
    id: 15, name: 'FrskyX', module: 'CC2500', numChannels: 16, defaultChannels: 8, telemetry: true,
    opts: opts([
      ['Failsafe', ['Hold', 'NoPulse', 'RX']],
      ['AD2GAIN', ['0', '2000', '655361']],
      ['Freq-Fine', ['-127', '127']],
      ['Format', ['FCC', 'EU']],
      ['RSSIChan', ['None', 'LastChan']],
      ['S.PORT Out', ['Disabled', 'Enabled']],
      ['Bind Mode', ['1-8, On', '1-8, Off', '9-16, On', '9-16, Off']],
      ['Version', ['V1', 'V2']],
    ]),
  },
  {
    id: 16, name: 'Redpine', module: 'CC2500', numChannels: 16, defaultChannels: 16,
    opts: opts([
      ['Format', ['Fast', 'Slow']],
      ['Fast .1ms', ['1', '250']],
      ['Slow 1ms', ['1', '250']],
      ['VTX Band', ['A', 'B', 'E', 'F', 'R']],
      ['VTX Channel', ['1', '8']],
      ['VTX Power', ['0', '4']],
      ['VTX Send', ['OFF', 'SENDING']],
    ]),
  },
  {
    id: 17, name: 'Skyartec', module: 'CC2500', numChannels: 7, defaultChannels: 7, opts: null,
  },
  {
    id: 18, name: 'S-FHSS', module: 'CC2500', numChannels: 8, defaultChannels: 8,
    opts: opts([
      ['Freq-Fine', ['-127', '127']],
      ['Freq-Coarse', ['-127', '127']],
    ]),
  },
  {
    id: 19, name: 'Corona', module: 'CC2500', numChannels: 8, defaultChannels: 8,
    opts: opts([
      ['Format', ['V1', 'V2', 'FDV3']],
      ['Freq-Fine', ['-127', '127']],
    ]),
  },
  {
    id: 20, name: 'Hitec', module: 'CC2500', numChannels: 8, defaultChannels: 8,
    opts: opts([
      ['Format', ['OPTIMA', 'MINIMA']],
      ['Freq-Fine', ['-127', '127']],
    ]),
  },
  {
    id: 21, name: 'E010', module: 'CC2500', numChannels: 8, defaultChannels: 8,
    opts: opts([
      ['Format', ['E010', 'Phoenix']],
      ['Freq-Fine', ['-127', '127']],
    ]),
  },
  // (Radiolink not built for devo8 targets)
  // --- NRF24L01 ---
  { id: 22, name: 'V202', module: 'NRF24L01', numChannels: 12, defaultChannels: 6, opts: null },
  { id: 23, name: 'SLT', module: 'NRF24L01', numChannels: 13, defaultChannels: 13, opts: null },
  {
    id: 24, name: 'HiSky', module: 'NRF24L01', numChannels: 7, defaultChannels: 6,
    opts: opts([['Format', ['Default', 'HK310 3Ch']]]),
  },
  { id: 25, name: 'YD717', module: 'NRF24L01', numChannels: 9, defaultChannels: 5, opts: null },
  { id: 26, name: 'SymaX', module: 'NRF24L01', numChannels: 9, defaultChannels: 6, opts: null },
  { id: 27, name: 'CFlie', module: 'NRF24L01', numChannels: 5, defaultChannels: 5, telemetry: true,
    opts: opts([
      ['Telemetry', ['Off', 'ACKPKT', 'CRTPLOG']],
      ['CRTP Mode', ['RPYT', 'CPPM']],
    ]),
  },
  { id: 28, name: 'H377', module: 'NRF24L01', numChannels: 6, defaultChannels: 6, opts: null },
  { id: 29, name: 'HM830', module: 'NRF24L01', numChannels: 5, defaultChannels: 5, opts: null },
  { id: 30, name: 'KN', module: 'NRF24L01', numChannels: 12, defaultChannels: 12, opts: null },
  { id: 31, name: 'ESky150', module: 'NRF24L01', numChannels: 7, defaultChannels: 6, opts: null },
  { id: 32, name: 'ESky', module: 'NRF24L01', numChannels: 6, defaultChannels: 6, opts: null },
  {
    id: 33, name: 'CX10', module: 'NRF24L01', numChannels: 12, defaultChannels: 5,
    opts: opts([
      ['Format', ['Green', 'Blue-A', 'DM007', 'Q282', 'JC3015-1', 'JC3015-2', 'MK33041', 'Q242', 'Q222']],
    ]),
  },
  { id: 34, name: 'CG023', module: 'NRF24L01', numChannels: 9, defaultChannels: 9, opts: null },
  {
    id: 35, name: 'HonTai', module: 'NRF24L01', numChannels: 11, defaultChannels: 11,
    opts: null,
  },
  { id: 36, name: 'FY326', module: 'NRF24L01', numChannels: 11, defaultChannels: 11, opts: null },
  {
    id: 37, name: 'Bayang', module: 'NRF24L01', numChannels: 12, defaultChannels: 12, telemetry: true,
    opts: opts([
      ['Telemetry', ['Off', 'On']],
      ['Format', ['regular', 'X16-AH', 'IRDRONE', 'DHD D4', 'H8S 3D']],
      ['Analog Aux', ['Off', 'On']],
    ]),
  },
  { id: 38, name: 'H8-3D', module: 'NRF24L01', numChannels: 11, defaultChannels: 11, opts: null },
  {
    id: 39, name: 'MJXq', module: 'NRF24L01', numChannels: 12, defaultChannels: 12,
    opts: opts([['Format', ['WLH08', 'X600', 'X800', 'H26D', 'H26WH', 'E010', 'Phoenix']]]),
  },
  { id: 40, name: 'MT99XX', module: 'NRF24L01', numChannels: 9, defaultChannels: 9, opts: null },
  { id: 41, name: 'ASSAN', module: 'NRF24L01', numChannels: 8, defaultChannels: 8, opts: null },
  { id: 42, name: 'FQ777', module: 'NRF24L01', numChannels: 10, defaultChannels: 10, opts: null },
  { id: 43, name: 'Q303', module: 'NRF24L01', numChannels: 11, defaultChannels: 11, opts: null },
  { id: 44, name: 'GW008', module: 'NRF24L01', numChannels: 6, defaultChannels: 6, opts: null },
  { id: 45, name: 'DM002', module: 'NRF24L01', numChannels: 10, defaultChannels: 10, opts: null },
  { id: 46, name: 'Bugs3Mini', module: 'NRF24L01', numChannels: 10, defaultChannels: 10, opts: null },
  { id: 47, name: 'E012', module: 'NRF24L01', numChannels: 10, defaultChannels: 10, opts: null },
  { id: 48, name: 'E015', module: 'NRF24L01', numChannels: 10, defaultChannels: 10, opts: null },
  { id: 49, name: 'NCC1701', module: 'NRF24L01', numChannels: 5, defaultChannels: 5, telemetry: true, opts: null },
  { id: 50, name: 'V911S', module: 'NRF24L01', numChannels: 5, defaultChannels: 5, opts: null },
  { id: 51, name: 'GD00X', module: 'NRF24L01', numChannels: 5, defaultChannels: 5, opts: null },
  { id: 52, name: 'LOLI', module: 'NRF24L01', numChannels: 8, defaultChannels: 8, opts: null },
  { id: 53, name: 'Propel', module: 'NRF24L01', numChannels: 14, defaultChannels: 14, opts: null },
  { id: 54, name: 'V761', module: 'NRF24L01', numChannels: 5, defaultChannels: 5, opts: null },
  // --- UART / trainer port (TX_MODULE_LAST) and PXX (R9M) ---
  {
    id: 55, name: 'PPM', module: 'TX_MODULE_LAST', numChannels: 10, defaultChannels: 6,
    opts: opts([
      ['Center PW', ['1000', '1800', '655371']],
      ['Delta PW', ['100', '700', '655371']],
      ['Notch PW', ['100', '500', '655371']],
      ['Frame Size', ['10000', '30000', '131073']],
      ['Polarity', ['Normal', 'Inverted']],
    ]),
  },
  {
    id: 56, name: 'USBHID', module: 'TX_MODULE_LAST', numChannels: 12, defaultChannels: 6,
    opts: opts([['Period (Hz)', ['125', '250', '500', '1000']]]),
  },
  {
    id: 57, name: 'CRSF', module: 'TX_MODULE_LAST', numChannels: 16, defaultChannels: 8,
    telemetry: true,
    opts: CRSF_OPTS,
  },
  {
    id: 58, name: 'SBUS', module: 'TX_MODULE_LAST', numChannels: 16, defaultChannels: 8,
    opts: opts([['Period (ms)', ['6', '14']]]),
  },
  {
    id: 59, name: 'SUMD', module: 'TX_MODULE_LAST', numChannels: 16, defaultChannels: 8,
    opts: opts([['Period (ms)', ['6', '14']]]),
  },
  {
    id: 60, name: 'PXX', module: 'R9M', numChannels: 16, defaultChannels: 8,
    opts: opts([
      ['Failsafe', ['Hold', 'NoPulse', 'RX']],
      ['Country', ['US', 'JP', 'EU']],
      ['Rx PWM out', ['1-8', '9-16']],
      ['Rx Telem', ['On', 'Off']],
    ]),
  },
];

/** Maximum selectable protocol index (Scan CYRF excluded). */
export const PROTOCOL_MAX_SELECT = 60;

export const CRSF_PROTOCOL_ID = 57;

export function protocolById(id: number): ProtocolDef {
  return PROTOCOLS[id] ?? PROTOCOLS[0];
}
