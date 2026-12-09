'use client';

import { useEffect, useRef } from 'react';
import { useSyncExternalStore } from 'react';
import { engine } from '@/lib/engine';

/** Live ELRS link quality charts (LQI, RSSI, craft battery V/A). */
export default function LinkGraph() {
  useSyncExternalStore(engine.subscribe, engine.getVersion, engine.getVersion);
  const canvasRef = useRef<HTMLCanvasElement>(null);

  useEffect(() => {
    const cv = canvasRef.current!;
    const ctx = cv.getContext('2d')!;
    const dpr = window.devicePixelRatio || 1;
    cv.width = 520 * dpr;
    cv.height = 230 * dpr;
    ctx.scale(dpr, dpr);
    let raf = 0;
    const draw = () => {
      const data = engine.linkHistory;
      ctx.clearRect(0, 0, 520, 230);
      const charts: { title: string; color: string; get: (d: (typeof data)[0]) => number; min: number; max: number; unit: string }[] = [
        { title: 'LQI (%)', color: '#4ade80', get: (d) => d.lq, min: 0, max: 100, unit: '' },
        { title: 'RSSI (dBm)', color: '#60a5fa', get: (d) => d.rssi, min: -100, max: 0, unit: '' },
        { title: 'Craft volt (V)', color: '#fbbf24', get: (d) => d.volt / 10, min: 13, max: 17, unit: '' },
        { title: 'Craft curr (A)', color: '#f87171', get: (d) => d.curr / 10, min: 0, max: 8, unit: '' },
      ];
      charts.forEach((c, ci) => {
        const y0 = 6 + ci * 56;
        // panel
        ctx.fillStyle = 'rgba(255,255,255,0.04)';
        ctx.fillRect(0, y0, 520, 50);
        ctx.strokeStyle = 'rgba(255,255,255,0.1)';
        ctx.strokeRect(0.5, y0 + 0.5, 519, 49);
        ctx.fillStyle = '#8ea3b8';
        ctx.font = '10px monospace';
        ctx.fillText(`${c.title}`, 6, y0 + 12);
        // series
        if (data.length > 1) {
          ctx.strokeStyle = c.color;
          ctx.lineWidth = 1.5;
          ctx.beginPath();
          const t0 = data[0].t;
          const t1 = data[data.length - 1].t;
          const span = Math.max(1, t1 - t0);
          data.forEach((d, i) => {
            const x = ((d.t - t0) / span) * 500 + 8;
            const v = Math.max(c.min, Math.min(c.max, c.get(d)));
            const y = y0 + 44 - ((v - c.min) / (c.max - c.min)) * 36;
            if (i === 0) ctx.moveTo(x, y);
            else ctx.lineTo(x, y);
          });
          ctx.stroke();
          // current value
          const last = data[data.length - 1];
          const v = c.get(last);
          ctx.fillStyle = c.color;
          ctx.fillText(v.toFixed(1), 470, y0 + 12);
        } else {
          ctx.fillStyle = '#5b6b7d';
          ctx.fillText('waiting for telemetry…', 60, y0 + 30);
        }
      });
      raf = requestAnimationFrame(draw);
    };
    draw();
    return () => cancelAnimationFrame(raf);
  }, []);

  return (
    <div className="panel">
      <div className="panel-head">
        <span className="panel-title">ELRS Link</span>
        <span className="panel-sub">virtual ExpressLRS module telemetry (5 Hz sampling)</span>
      </div>
      <canvas ref={canvasRef} className="link-canvas" style={{ width: 520, height: 230 }} />
    </div>
  );
}
