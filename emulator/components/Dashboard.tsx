'use client';

import { useSyncExternalStore } from 'react';
import { engine } from '@/lib/engine';
import { protocolById, CRSF_PROTOCOL_ID } from '@/lib/protocols';
import { CRSF_BITRATES } from '@/lib/crsf';
import { T } from '@/lib/telemetry';

/** Top summary bar: active protocol, modules, link state. */
export default function Dashboard() {
  useSyncExternalStore(engine.subscribe, engine.getVersion, engine.getVersion);
  const m = engine.model;
  const p = protocolById(m.protocol);
  const isCrsf = m.protocol === CRSF_PROTOCOL_ID;
  const telem = engine.telemetry.values;
  const lq = telem[T.RX_QUALITY] ?? 0;
  const volt = telem[T.BATT_VOLTAGE] ?? 0;
  const cur = telem[T.BATT_CURRENT] ?? 0;
  const rssi = telem[T.RX_RSSI1] ?? 0;

  const chip = (label: string, value: string, cls = '') => (
    <div className={`dash-chip ${cls}`}>
      <span className="dash-chip-label">{label}</span>
      <span className="dash-chip-value">{value}</span>
    </div>
  );

  return (
    <div className="dashboard">
      <div className="dash-title">
        <span className="dash-title-main">Devo8 Transmitter Emulator</span>
        <span className="dash-title-sub">Deviation firmware · 4-in-1 multi-module + UART1 CRSF</span>
      </div>
      <div className="dash-chips">
        {chip('Protocol', p.name, isCrsf ? 'dash-chip--accent' : '')}
        {chip('Module', isCrsf ? 'UART1' : p.module === 'TX_MODULE_LAST' ? 'UART' : `4in1 · ${p.module}`)}
        {isCrsf &&
          chip('Bitrate', `${CRSF_BITRATES[m.protoOpts[0] ?? 0] / 1000}k`) &&
          null}
        {isCrsf && chip('Duplex', m.protoOpts[3] === 1 ? 'Full (Int)' : 'Half (Ext)')}
        {isCrsf && chip('Arm', m.protoOpts[2] === 0 ? 'CH5' : `Virt${m.protoOpts[2]}`, engine.armed ? 'dash-chip--arm' : '')}
        {chip('TX batt', `${(engine.txBatteryMv / 1000).toFixed(2)}V`)}
        {chip('Link', isCrsf ? `LQ ${lq}% · ${rssi}dBm` : isCrsf ? '' : '—')}
        {chip('Craft', isCrsf ? `${(volt / 10).toFixed(1)}V · ${(cur / 10).toFixed(1)}A` : '—')}
      </div>
      <div className="dash-actions">
        <button className="mini-btn" onClick={() => engine.save()}>Save</button>
        <button className="mini-btn" onClick={() => engine.reset()}>Reset</button>
        <span className={`link-dot ${isCrsf ? 'link-dot--on' : ''}`} title={isCrsf ? 'CRSF link active' : 'no link'} />
        <span className="dash-status">{isCrsf ? (engine.armed ? 'ARMED' : 'DISARMED') : 'TX ready'}</span>
      </div>
    </div>
  );
}
