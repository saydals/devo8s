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
  { id: 0, name: 'None', module: 'TX_MODULE_LAST', numChannels: 0, defaultChannels: 0, opts: null },
  {
    id: 1, name: 'DEVO', module: 'CYRF6936', numChannels: 12, defaultChannels: 8, telemetry: true,
    opts: opts([
      ['Telemetry', ['Std', 'X350', 'Off']],
      ['Freq-Fine', ['-1000', '1000', '655361']],
    ]),
  },
  {
    id: 2, name: 'DSM2', module: 'CYRF6936', numChannels: 12, defaultChannels: 7, telemetry: true,
    opts: opts([
      ['Telemetry', ['Off', 'On']],
      ['OrangeRx', ['No', 'Yes']],
      ['Freq-Fine', ['-1000', '1000', '655361']],
      ['HighSpeed', ['Off', 'On']],
      ['F.Log filter', ['Off', 'On']],
    ]),
  },
  {
    id: 3, name: 'DSMX', module: 'CYRF6936', numChannels: 12, defaultChannels: 7, telemetry: true,
    opts: opts([
      ['Telemetry', ['Off', 'On']],
      ['OrangeRx', ['No', 'Yes']],
      ['Freq-Fine', ['-1000', '1000', '655361']],
      ['HighSpeed', ['Off', 'On']],
      ['F.Log filter', ['Off', 'On']],
    ]),
  },
  {
    id: 4, name: 'AFHDS-2A', module: 'A7105', numChannels: 14, defaultChannels: 8,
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
  {
    id: 5, name: 'Frsky', module: 'CC2500', numChannels: 8, defaultChannels: 8, telemetry: true,
    opts: opts([
      ['Telemetry', ['On', 'Off']],
      ['Freq-Fine', ['-127', '127']],
      ['Freq-Coarse', ['-127', '127']],
      ['AD2GAIN', ['1', '255']],
      ['RSSIChan', ['None', 'LastChan']],
    ]),
  },
  {
    id: 6, name: 'Frsky-V8', module: 'CC2500', numChannels: 8, defaultChannels: 8,
    opts: opts([
      ['Freq-Fine', ['-127', '127']],
      ['Freq-Coarse', ['-127', '127']],
    ]),
  },
  {
    id: 7, name: 'FrskyX', module: 'CC2500', numChannels: 16, defaultChannels: 8, telemetry: true,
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
    id: 8, name: 'S-FHSS', module: 'CC2500', numChannels: 8, defaultChannels: 8,
    opts: opts([
      ['Freq-Fine', ['-127', '127']],
      ['Freq-Coarse', ['-127', '127']],
    ]),
  },
  {
    id: 9, name: 'CRSF', module: 'TX_MODULE_LAST', numChannels: 16, defaultChannels: 8,
    telemetry: true,
    opts: CRSF_OPTS,
  },
];

/** Maximum selectable protocol index (Scan CYRF excluded). */
export const PROTOCOL_MAX_SELECT = 9;

export const CRSF_PROTOCOL_ID = 9;

export function protocolById(id: number): ProtocolDef {
  return PROTOCOLS[id] ?? PROTOCOLS[0];
}
