"use client";

import React, { useCallback, useEffect, useRef } from "react";

const LCD_WIDTH = 320;
const LCD_HEIGHT = 240;

interface LCDProps {
  onConnectionChange?: (connected: boolean) => void;
  onTouchInput: (down: boolean, x: number, y: number) => void;
}

async function inflateDeflateBase64(b64: string): Promise<Uint8Array> {
  const binary = atob(b64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  const ds = new DecompressionStream("deflate");
  const decompressedStream = new Response(bytes).body!.pipeThrough(ds);
  const buf = await new Response(decompressedStream).arrayBuffer();
  return new Uint8Array(buf);
}

export function LCD({ onConnectionChange, onTouchInput }: LCDProps) {
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const imageDataRef = useRef<ImageData | null>(null);
  const pointerDownRef = useRef(false);
  const lastMoveSentRef = useRef(0);
  const renderingRef = useRef(false);
  const pendingFrameRef = useRef<string | null>(null);

  const renderFrame = useCallback(async (b64: string) => {
    if (renderingRef.current) {
      pendingFrameRef.current = b64;
      return;
    }
    renderingRef.current = true;
    try {
      let current: string | null = b64;
      while (current) {
        const rgb = await inflateDeflateBase64(current);
        const canvas = canvasRef.current;
        if (canvas && rgb.length === LCD_WIDTH * LCD_HEIGHT * 3) {
          const ctx = canvas.getContext("2d");
          if (ctx) {
            if (!imageDataRef.current) {
              imageDataRef.current = ctx.createImageData(LCD_WIDTH, LCD_HEIGHT);
            }
            const dst = imageDataRef.current.data;
            let si = 0;
            let di = 0;
            const total = LCD_WIDTH * LCD_HEIGHT;
            for (let p = 0; p < total; p++) {
              dst[di] = rgb[si];
              dst[di + 1] = rgb[si + 1];
              dst[di + 2] = rgb[si + 2];
              dst[di + 3] = 255;
              si += 3;
              di += 4;
            }
            ctx.putImageData(imageDataRef.current, 0, 0);
          }
        }
        current = pendingFrameRef.current;
        pendingFrameRef.current = null;
      }
    } catch {
      // Ignore transient decode errors
    } finally {
      renderingRef.current = false;
    }
  }, []);

  useEffect(() => {
    const es = new EventSource("/api/emu/stream");

    es.onopen = () => {
      onConnectionChange?.(true);
    };

    es.onerror = () => {
      onConnectionChange?.(false);
    };

    const onFrame = (ev: MessageEvent<string>) => {
      onConnectionChange?.(true);
      void renderFrame(ev.data);
    };

    es.addEventListener("frame", onFrame as EventListener);

    return () => {
      es.removeEventListener("frame", onFrame as EventListener);
      es.close();
      onConnectionChange?.(false);
    };
  }, [onConnectionChange, renderFrame]);

  const getLcdCoords = useCallback((e: React.PointerEvent<HTMLCanvasElement>) => {
    const canvas = canvasRef.current;
    if (!canvas) return { x: 0, y: 0 };
    const rect = canvas.getBoundingClientRect();
    const x = Math.max(
      0,
      Math.min(LCD_WIDTH - 1, Math.floor(((e.clientX - rect.left) / rect.width) * LCD_WIDTH))
    );
    const y = Math.max(
      0,
      Math.min(LCD_HEIGHT - 1, Math.floor(((e.clientY - rect.top) / rect.height) * LCD_HEIGHT))
    );
    return { x, y };
  }, []);

  const handlePointerDown = useCallback(
    (e: React.PointerEvent<HTMLCanvasElement>) => {
      e.preventDefault();
      e.currentTarget.setPointerCapture(e.pointerId);
      pointerDownRef.current = true;
      const { x, y } = getLcdCoords(e);
      lastMoveSentRef.current = performance.now();
      onTouchInput(true, x, y);
    },
    [getLcdCoords, onTouchInput]
  );

  const handlePointerMove = useCallback(
    (e: React.PointerEvent<HTMLCanvasElement>) => {
      if (!pointerDownRef.current) return;
      const now = performance.now();
      if (now - lastMoveSentRef.current < 20) return;
      lastMoveSentRef.current = now;
      const { x, y } = getLcdCoords(e);
      onTouchInput(true, x, y);
    },
    [getLcdCoords, onTouchInput]
  );

  const handlePointerUp = useCallback(
    (e: React.PointerEvent<HTMLCanvasElement>) => {
      if (!pointerDownRef.current) return;
      pointerDownRef.current = false;
      const { x, y } = getLcdCoords(e);
      onTouchInput(false, x, y);
    },
    [getLcdCoords, onTouchInput]
  );

  return (
    <canvas
      ref={canvasRef}
      width={LCD_WIDTH}
      height={LCD_HEIGHT}
      className="tx-lcd-canvas"
      onPointerDown={handlePointerDown}
      onPointerMove={handlePointerMove}
      onPointerUp={handlePointerUp}
      onPointerCancel={handlePointerUp}
      onContextMenu={(e) => e.preventDefault()}
    />
  );
}
