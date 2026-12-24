"use client";

import React, { useCallback, useEffect, useRef, useState } from "react";
import { LCD } from "./LCD";

type ButtonId = "EXIT" | "UP" | "DOWN" | "ENTER" | "RIGHT" | "LEFT";
type ViewMode = "full" | "zoom";

interface RectPct {
  leftPct: number;
  topPct: number;
  widthPct: number;
  heightPct: number;
}

interface ButtonDef extends RectPct {
  id: ButtonId;
  label: string;
  shortcut: string;
  tilt: "left" | "right";
}

interface ViewLayout {
  imageSrc: string;
  imageAlt: string;
  lcd: RectPct;
  buttons: ButtonDef[];
}

function makeLayout(
  imgW: number,
  imgH: number,
  imageSrc: string,
  imageAlt: string,
  lcdPx: [number, number, number, number],
  btnsPx: Record<ButtonId, [number, number, number, number]>
): ViewLayout {
  const toPct = ([x, y, w, h]: [number, number, number, number]): RectPct => ({
    leftPct: (x / imgW) * 100,
    topPct: (y / imgH) * 100,
    widthPct: (w / imgW) * 100,
    heightPct: (h / imgH) * 100,
  });

  const meta: Array<{ id: ButtonId; label: string; shortcut: string; tilt: "left" | "right" }> = [
    { id: "EXIT", label: "Exit (Cancel / Return)", shortcut: "Esc", tilt: "left" },
    { id: "UP", label: "Up (Navigate / Value Up)", shortcut: "↑", tilt: "left" },
    { id: "DOWN", label: "Dn (Navigate / Value Down)", shortcut: "↓", tilt: "left" },
    { id: "ENTER", label: "Ent (Enter / Confirm)", shortcut: "Enter", tilt: "right" },
    { id: "RIGHT", label: "R (Right / Select)", shortcut: "→", tilt: "right" },
    { id: "LEFT", label: "L (Left / Select)", shortcut: "←", tilt: "right" },
  ];

  return {
    imageSrc,
    imageAlt,
    lcd: toPct(lcdPx),
    buttons: meta.map((m) => ({ ...m, ...toPct(btnsPx[m.id]) })),
  };
}

const LAYOUTS: Record<ViewMode, ViewLayout> = {
  // Full schematic: emulator/devoschematic.png (1728 x 2304)
  full: makeLayout(
    1728,
    2304,
    "/api/schematic",
    "Walkera Devo 8S Front Schematic",
    [656, 1596, 415, 305],
    {
      EXIT: [482, 1626, 103, 74],
      UP: [482, 1722, 103, 74],
      DOWN: [482, 1818, 103, 74],
      ENTER: [1143, 1626, 103, 74],
      RIGHT: [1143, 1722, 103, 74],
      LEFT: [1143, 1818, 103, 74],
    }
  ),
  // Clean cropped LCD + 6-button panel: emulator/devoschematic_panel.png (1344 x 673)
  zoom: makeLayout(
    1344,
    673,
    "/api/schematic?view=zoom",
    "Walkera Devo 8S LCD and Button Panel",
    [360, 78, 621, 461],
    {
      EXIT: [93, 123, 155, 113],
      UP: [95, 269, 155, 113],
      DOWN: [97, 413, 155, 113],
      ENTER: [1093, 123, 155, 113],
      RIGHT: [1092, 269, 155, 113],
      LEFT: [1090, 413, 155, 113],
    }
  ),
};

const KEY_TO_BUTTON: Record<string, ButtonId> = {
  Escape: "EXIT",
  ArrowUp: "UP",
  ArrowDown: "DOWN",
  Enter: "ENTER",
  ArrowRight: "RIGHT",
  ArrowLeft: "LEFT",
};

export function Transmitter() {
  const [connected, setConnected] = useState(false);
  const [viewMode, setViewMode] = useState<ViewMode>("full");
  const [pressedMap, setPressedMap] = useState<Partial<Record<ButtonId, boolean>>>({});
  const pressedRef = useRef<Partial<Record<ButtonId, boolean>>>({});

  const layout = LAYOUTS[viewMode];

  const sendInput = useCallback((payload: Record<string, unknown>) => {
    void fetch("/api/emu/input", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });
  }, []);

  const setButtonState = useCallback(
    (id: ButtonId, pressed: boolean) => {
      if (Boolean(pressedRef.current[id]) === pressed) return;
      pressedRef.current[id] = pressed;
      setPressedMap({ ...pressedRef.current });
      sendInput({ type: "button", button: id, pressed });
    },
    [sendInput]
  );

  const handleTouchInput = useCallback(
    (down: boolean, x: number, y: number) => {
      sendInput({ type: "touch", down, x, y });
    },
    [sendInput]
  );

  const handleReset = useCallback(async (resetStorage: boolean) => {
    await fetch("/api/emu/reset", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ resetStorage }),
    });
  }, []);

  // Keyboard shortcuts for the 6 hardware buttons
  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      const btn = KEY_TO_BUTTON[e.key];
      if (!btn) return;
      e.preventDefault();
      setButtonState(btn, true);
    };
    const onKeyUp = (e: KeyboardEvent) => {
      const btn = KEY_TO_BUTTON[e.key];
      if (!btn) return;
      e.preventDefault();
      setButtonState(btn, false);
    };
    const onBlur = () => {
      for (const id of Object.keys(pressedRef.current) as ButtonId[]) {
        if (pressedRef.current[id]) {
          setButtonState(id, false);
        }
      }
    };

    window.addEventListener("keydown", onKeyDown);
    window.addEventListener("keyup", onKeyUp);
    window.addEventListener("blur", onBlur);
    return () => {
      window.removeEventListener("keydown", onKeyDown);
      window.removeEventListener("keyup", onKeyUp);
      window.removeEventListener("blur", onBlur);
    };
  }, [setButtonState]);

  return (
    <div className="emu-page">
      <header className="emu-toolbar">
        <div className="emu-title-group">
          <span className="emu-title">WALKERA DEVO 8S · DeviationTX Real Firmware</span>
          <span className="emu-status">
            <span className={`emu-dot ${connected ? "connected" : ""}`} />
            {connected ? "Connected" : "Connecting..."}
          </span>
        </div>

        <div className="emu-actions">
          <button
            type="button"
            className={`emu-btn ${viewMode === "full" ? "active" : ""}`}
            onClick={() => setViewMode("full")}
          >
            전체 조종기
          </button>
          <button
            type="button"
            className={`emu-btn ${viewMode === "zoom" ? "active" : ""}`}
            onClick={() => setViewMode("zoom")}
          >
            LCD · 버튼 확대
          </button>
          <button
            type="button"
            className="emu-btn"
            onClick={() => void handleReset(false)}
            title="조종기 재부팅 (현재 설정 유지)"
          >
            재부팅
          </button>
          <button
            type="button"
            className="emu-btn"
            onClick={() => void handleReset(true)}
            title="internal-storage 초기 상태로 복원 후 재부팅"
          >
            초기화
          </button>
        </div>
      </header>

      <main className="emu-stage">
        <div className={`tx-viewport mode-${viewMode}`}>
          <div className="tx-canvas-wrapper">
            <img
              src={layout.imageSrc}
              alt={layout.imageAlt}
              className="tx-bg-img"
              draggable={false}
            />

            {/* 320x240 Touchscreen LCD overlay */}
            <div
              className="tx-lcd-slot"
              style={{
                left: `${layout.lcd.leftPct}%`,
                top: `${layout.lcd.topPct}%`,
                width: `${layout.lcd.widthPct}%`,
                height: `${layout.lcd.heightPct}%`,
              }}
            >
              <LCD
                onConnectionChange={setConnected}
                onTouchInput={handleTouchInput}
              />
            </div>

            {/* 6 Hardware Buttons: Exit, Up, Dn (Left) & Ent, R, L (Right) */}
            {layout.buttons.map((btn) => {
              const isPressed = Boolean(pressedMap[btn.id]);
              return (
                <button
                  key={btn.id}
                  type="button"
                  aria-label={btn.label}
                  title={`${btn.label} [${btn.shortcut}]`}
                  className={`tx-hw-button tilt-${btn.tilt} ${isPressed ? "pressed" : ""}`}
                  style={{
                    left: `${btn.leftPct}%`,
                    top: `${btn.topPct}%`,
                    width: `${btn.widthPct}%`,
                    height: `${btn.heightPct}%`,
                  }}
                  onPointerDown={(e) => {
                    e.preventDefault();
                    e.currentTarget.setPointerCapture(e.pointerId);
                    setButtonState(btn.id, true);
                  }}
                  onPointerUp={(e) => {
                    e.preventDefault();
                    setButtonState(btn.id, false);
                  }}
                  onPointerCancel={() => setButtonState(btn.id, false)}
                  onContextMenu={(e) => e.preventDefault()}
                />
              );
            })}
          </div>
        </div>
      </main>

      <footer className="emu-footer">
        <span>LCD: 마우스 클릭/드래그로 터치</span>
        <span>
          좌측: <span className="emu-kbd">Esc</span> Exit · <span className="emu-kbd">↑</span> Up ·{" "}
          <span className="emu-kbd">↓</span> Dn
        </span>
        <span>
          우측: <span className="emu-kbd">Enter</span> Ent · <span className="emu-kbd">→</span> R ·{" "}
          <span className="emu-kbd">←</span> L
        </span>
      </footer>
    </div>
  );
}
