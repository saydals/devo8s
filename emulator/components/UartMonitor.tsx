'use client';

import { useSyncExternalStore } from 'react';
import { engine } from '@/lib/engine';
import { CRSF_BITRATES, CRSF_BITRATE_LABELS } from '@/lib/crsf';

/** UART1 byte stream monitor: radio ⇄ CRSF module frames, hex + decoded. */
export default function UartMonitor() {
  useSyncExternalStore(engine.subscribe, engine.getVersion, engine.getVersion);
  const entries = engine.uartLog.slice(-36).reverse();
  const stats = engine.uartStats;
  const duplexFull = engine.model.protoOpts[3] === 1;
  const bitrate = CRSF_BITRATES[engine.model.protoOpts[0] ?? 0];

  return (
    <div className="panel">
      <div className="panel-head">
        <span className="panel-title">UART1 Monitor</span>
        <span className="panel-sub">
          PA9 TX → module / PA10 RX ← module · {duplexFull ? 'full-duplex' : 'half-duplex'} · {(bitrate / 1000).toFixed(0)}kbps ({CRSF_BITRATE_LABELS[engine.model.protoOpts[0] ?? 0]})
        </span>
      </div>
      <div className="uart-stats">
        <span>TX {stats.txBytes.toLocaleString()} B ({stats.txBytesPerSec} B/s)</span>
        <span>RX {stats.rxBytes.toLocaleString()} B</span>
        <span>TX frames {stats.txFrames.toLocaleString()}</span>
        <span>RX frames {stats.rxFrames.toLocaleString()}</span>
        <label className="uart-toggle">
          <input
            type="checkbox"
            checked={engine.uartEnabled}
            onChange={(e) => {
              engine.uartEnabled = e.target.checked;
              engine.save();
            }}
          />
          capture
        </label>
      </div>
      <div className="uart-list">
        {entries.length === 0 && <div className="uart-empty">— waiting for frames —</div>}
        {entries.map((e, i) => (
          <div key={`${e.t}-${i}`} className={`uart-row uart-row--${e.dir}`}>
            <span className="uart-time">{(e.t / 1000).toFixed(2)}s</span>
            <span className={`uart-dir uart-dir--${e.dir}`}>{e.dir === 'tx' ? 'TX ▸' : 'RX ◂'}</span>
            <span className="uart-bytes">{e.bytes.map(hex2).join(' ')}</span>
            <span className="uart-info">{e.info}</span>
          </div>
        ))}
      </div>
    </div>
  );
}

function hex2(b: number): string {
  return b.toString(16).toUpperCase().padStart(2, '0');
}
