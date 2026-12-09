'use client';

import { useSyncExternalStore } from 'react';
import { engine } from '@/lib/engine';
import { protocolById, CRSF_PROTOCOL_ID } from '@/lib/protocols';

/** Module bay wiring: 4-in-1 on SPI1 + CRSF/ELRS module on UART1 (PA9/PA10). */
export default function ModuleBay() {
  useSyncExternalStore(engine.subscribe, engine.getVersion, engine.getVersion);
  const m = engine.model;
  const p = protocolById(m.protocol);
  const isSpi = ['CYRF6936', 'A7105', 'CC2500', 'NRF24L01'].includes(p.module);
  const isCrsf = m.protocol === CRSF_PROTOCOL_ID;
  const duplexFull = m.protoOpts[3] === 1;

  const pinRow = (pin: string, signal: string, state: 'tx' | 'rx' | 'idle' | 'off', note: string) => (
    <div className="pin-row">
      <span className="pin-name">{pin}</span>
      <span className="pin-signal">{signal}</span>
      <span className={`pin-activity pin-activity--${state}`} />
      <span className="pin-note">{note}</span>
    </div>
  );

  return (
    <div className="panel">
      <div className="panel-head">
        <span className="panel-title">Module Bay</span>
        <span className="panel-sub">installed hardware (devo8 · trainer port shared with USART1)</span>
      </div>

      <div className="bay">
        <div className={`bay-card ${isSpi ? 'bay-card--active' : ''}`}>
          <div className="bay-card-title">
            4-in-1 MultiModule
            <span className="bay-tag">SPI1</span>
          </div>
          <div className="bay-desc">
            CYRF6936 · A7105 · CC2500 · NRF24L01
            <br />
            chip select via SPI switch (HAS_MULTIMOD_SUPPORT)
          </div>
          <div className="bay-pins">
            {pinRow('PA5', 'SPI1 SCK', 'idle', 'clock')}
            {pinRow('PA6', 'SPI1 MISO', 'idle', 'data in')}
            {pinRow('PA7', 'SPI1 MOSI', 'idle', 'data out')}
            {pinRow('—', 'CSN / enable', 'off', 'module select')}
          </div>
          {isSpi && (
            <div className="bay-status bay-status--on">
              selected protocol: {p.name} → {p.module} chip · {m.numChannels}ch
            </div>
          )}
          {!isSpi && <div className="bay-status">idle (USART1 free for UART protocols)</div>}
        </div>

        <div className={`bay-card bay-card--crsf ${isCrsf ? 'bay-card--active' : ''}`}>
          <div className="bay-card-title">
            CRSF / ELRS TX module
            <span className="bay-tag">USART1</span>
          </div>
          <div className="bay-desc">
            ExpressLRS 2.4GHz TX · fw 4.3.0 · 3.3V TTL
            <br />
            {duplexFull ? 'full-duplex (TX/RX separate)' : 'half-duplex (single wire PA9)'}
          </div>
          <div className="bay-pins">
            {pinRow('PA9', 'USART1_TX', isCrsf ? 'tx' : 'off', duplexFull ? '→ module RX' : 'single-wire CRSF line')}
            {pinRow('PA10', 'USART1_RX', isCrsf && duplexFull ? 'rx' : 'off', duplexFull ? '← module TX' : 'unused in half-duplex')}
          </div>
          {isCrsf ? (
            <div className="bay-status bay-status--on">
              250Hz RC_CHANNELS · telemetry · LQI feed
            </div>
          ) : (
            <div className="bay-status">idle — set protocol to CRSF on Model setup</div>
          )}
        </div>
      </div>
    </div>
  );
}
