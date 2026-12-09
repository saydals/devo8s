'use client';

import { useSyncExternalStore } from 'react';
import { engine } from '@/lib/engine';
import { CRSF_PROTOCOL_ID, protocolById } from '@/lib/protocols';
import { ticksToUs } from '@/lib/crsf';

/** Channel source panel: 16 output + 10 virtual channel sliders that feed the
 *  CRSF RC_CHANNELS frames (stick/switch inputs are out of scope). */
export default function ChannelPanel() {
  useSyncExternalStore(engine.subscribe, engine.getVersion, engine.getVersion);
  const m = engine.model;
  const isCrsf = m.protocol === CRSF_PROTOCOL_ID;
  const armOpt = m.protoOpts[2] ?? 0;
  const armIdx = armOpt === 0 ? 4 : 15 + armOpt;

  const slider = (i: number, label: string) => {
    const v = engine.channels[i] / 100;
    const us = ticksToUs(Math.floor((engine.channels[i] * 800) / 10000 + 992));
    return (
      <div key={i} className="ch">
        <span className={`ch-label ${i === armIdx && isCrsf ? 'ch-label--arm' : ''}`}>{label}</span>
        <input
          type="range"
          min={-100}
          max={100}
          step={1}
          value={v}
          className="ch-slider"
          onChange={(e) => engine.setChannel(i, Number(e.target.value))}
        />
        <span className="ch-value">{v.toFixed(0)}%</span>
        {i < 16 && <span className="ch-us">{us.toFixed(0)}µs</span>}
      </div>
    );
  };

  return (
    <div className="panel">
      <div className="panel-head">
        <span className="panel-title">Channel Source</span>
        <span className="panel-sub">
          {isCrsf
            ? `CRSF frames carry CH1–CH${m.numChannels} · ${
                armOpt === 0 ? 'arm = CH5' : `arm = Virt${armOpt}`
              }`
            : `${protocolById(m.protocol).name} · outputs shown in Channel monitor`}
        </span>
      </div>
      <div className="ch-grid">
        {Array.from({ length: 16 }, (_, i) => slider(i, `CH${i + 1}`))}
      </div>
      <div className="ch-virt">
        <div className="ch-virt-title">Virtual channels (ELRS Arm sources)</div>
        <div className="ch-grid ch-grid--virt">
          {Array.from({ length: 10 }, (_, i) => slider(16 + i, `V${i + 1}`))}
        </div>
      </div>
      {isCrsf && (
        <div className={`arm-banner ${engine.armed ? 'arm-banner--armed' : ''}`}>
          {engine.armed ? 'ARMED (arm byte = 1 sent in RC_CHANNELS frame)' : 'DISARMED'}
        </div>
      )}
      <div className="ch-actions">
        <button
          className="mini-btn"
          onClick={() => {
            engine.channels.fill(0);
            engine.touch();
          }}
        >
          Center all
        </button>
      </div>
    </div>
  );
}
