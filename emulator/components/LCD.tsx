'use client';

import { useEffect, useRef, useState } from 'react';
import { loadAssets, LcdPainter, Rect } from '@/lib/lcd';
import { buildPage } from '@/lib/pagedraw';
import { engine } from '@/lib/engine';

/** Deviation devo8 320x240 LCD, rendered at 2x scale. */
export default function LCD() {
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const [ready, setReady] = useState(false);

  useEffect(() => {
    let disposed = false;
    let timer: ReturnType<typeof setInterval> | null = null;
    loadAssets().then(() => {
      if (disposed) return;
      setReady(true);
      const cv = canvasRef.current!;
      const ctx = cv.getContext('2d')!;
      const painter = new LcdPainter(ctx);
      timer = setInterval(() => {
        const { ops, focusRects } = buildPage(engine);
        const sel = engine.selIdx;
        const focus: Rect | undefined =
          sel >= 0 && sel < focusRects.length ? focusRects[sel] : undefined;
        painter.draw(ops, focus);
      }, 66); // ~15 fps redraw
    });
    return () => {
      disposed = true;
      if (timer) clearInterval(timer);
    };
  }, []);

  return (
    <div className="lcd-frame">
      <canvas ref={canvasRef} width={320} height={240} className="lcd-canvas" />
      {!ready && <div className="lcd-boot">Deviation</div>}
    </div>
  );
}
