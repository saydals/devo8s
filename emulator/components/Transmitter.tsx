'use client';

import { useCallback, useEffect } from 'react';
import { engine, type Btn } from '@/lib/engine';
import LCD from './LCD';

/** Devo8 front panel: LCD + navigation buttons (the only interactive controls;
 *  sticks and switches are displayed but not wired, per the emulator scope). */
export default function Transmitter() {
  useEffect(() => {
    engine.start();
    const onKey = (e: KeyboardEvent) => {
      let btn: Btn | null = null;
      switch (e.key) {
        case 'ArrowUp': btn = 'up'; break;
        case 'ArrowDown': btn = 'down'; break;
        case 'ArrowLeft': btn = 'left'; break;
        case 'ArrowRight': btn = 'right'; break;
        case 'Enter': btn = 'enter'; break;
        case 'Escape':
        case 'Backspace': btn = 'exit'; break;
      }
      if (btn) {
        e.preventDefault();
        engine.button(btn);
      }
    };
    window.addEventListener('keydown', onKey);
    return () => {
      window.removeEventListener('keydown', onKey);
      engine.stop();
    };
  }, []);

  const press = useCallback((b: Btn) => engine.button(b), []);
  const navBtn = (b: Btn, label: string, cls = '') => (
    <button className={`tx-btn ${cls}`} onPointerDown={() => press(b)} aria-label={b}>
      {label}
    </button>
  );

  return (
    <div className="transmitter">
      <div className="tx-antenna">
        <div className="tx-antenna-tip" />
        <div className="tx-antenna-body" />
      </div>

      <div className="tx-switch-row">
        <SwitchLabel pos="2-pos" label="RUD DR" />
        <SwitchLabel pos="2-pos" label="ELE DR" />
        <SwitchLabel pos="2-pos" label="AIL DR" />
        <SwitchLabel pos="2-pos" label="GEAR" />
        <SwitchLabel pos="3-pos" label="MIX" />
        <SwitchLabel pos="3-pos" label="FMOD" />
      </div>

      <div className="tx-body">
        <div className="tx-top">
          <div className="tx-brand">
            <span className="tx-brand-name">WALKERA</span>
            <span className="tx-model-name">Devo 8S</span>
          </div>
          <div className="tx-batt-led" title="TX battery" />
        </div>

        <div className="tx-screen-bezel">
          <LCD />
        </div>

        <div className="tx-button-area">
          <div className="tx-cross">
            <div className="tx-cross-up">{navBtn('up', '▲')}</div>
            <div className="tx-cross-left">{navBtn('left', '◀')}</div>
            <div className="tx-cross-right">{navBtn('right', '▶')}</div>
            <div className="tx-cross-down">{navBtn('down', '▼')}</div>
          </div>
          <div className="tx-enter-exit">
            {navBtn('enter', 'ENT', 'tx-btn--enter')}
            {navBtn('exit', 'EXIT', 'tx-btn--exit')}
          </div>
        </div>
        <div className="tx-hint">Keyboard: arrows / Enter / Esc</div>

        <div className="tx-sticks">
          <Stick side="left" labels={['THR', 'RUD']} />
          <div className="tx-stick-center">
            <div className="tx-module-door">
              <span className="tx-module-door-label">MODULE BAY</span>
              <span className="tx-module-door-bay">4in1 + CRSF</span>
            </div>
          </div>
          <Stick side="right" labels={['ELE', 'AIL']} />
        </div>
      </div>
    </div>
  );
}

function SwitchLabel({ pos, label }: { pos: string; label: string }) {
  return (
    <div className="tx-switch">
      <div className={`tx-switch-track tx-switch-track--${pos}`}>
        <div className="tx-switch-knob" />
      </div>
      <span className="tx-switch-label">{label}</span>
    </div>
  );
}

function Stick({ side, labels }: { side: 'left' | 'right'; labels: string[] }) {
  return (
    <div className={`tx-stick tx-stick--${side}`}>
      <div className="tx-trims">
        <div className="tx-trim tx-trim--vt">−</div>
        <div className="tx-trim tx-trim--vz">+</div>
      </div>
      <div className="tx-gimbal">
        <div className="tx-gimbal-cap" data-axis={labels.join('/')} />
      </div>
      <div className="tx-trims tx-trims--bottom">
        <div className="tx-trim">−</div>
        <div className="tx-trim">+</div>
      </div>
      <span className="tx-stick-label">{labels[0]} / {labels[1]}</span>
    </div>
  );
}
