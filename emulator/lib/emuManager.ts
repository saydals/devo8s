import { spawn, ChildProcess } from "child_process";
import fs from "fs";
import path from "path";
import zlib from "zlib";

export type DevoButton = "EXIT" | "UP" | "DOWN" | "ENTER" | "RIGHT" | "LEFT";

const VALID_BUTTONS = new Set<DevoButton>([
  "EXIT",
  "UP",
  "DOWN",
  "ENTER",
  "RIGHT",
  "LEFT",
]);

const LCD_WIDTH = 320;
const LCD_HEIGHT = 240;
const EXPECTED_FRAME_BYTES = LCD_WIDTH * LCD_HEIGHT * 3;
const MAGIC = Buffer.from("DV8F", "ascii");

type FrameListener = (compressedBase64: string, seq: number) => void;

class EmuManager {
  private proc: ChildProcess | null = null;
  private stdoutBuf: Buffer = Buffer.alloc(0);
  private latestFrameB64: string | null = null;
  private frameSeq = 0;
  private listeners = new Set<FrameListener>();
  private starting = false;

  private readonly emuRoot: string;
  private readonly binaryPath: string;
  private readonly sourceFsDir: string;
  private readonly runtimeFsDir: string;

  constructor() {
    this.emuRoot = process.cwd();
    this.binaryPath = path.join(this.emuRoot, "native", "emu_devo8_headless");
    this.sourceFsDir = path.resolve(this.emuRoot, "..", "internal-storage");
    this.runtimeFsDir = path.join(this.emuRoot, ".runtime-fs");
  }

  private ensureRuntimeFs(forceReset = false) {
    if (forceReset && fs.existsSync(this.runtimeFsDir)) {
      fs.rmSync(this.runtimeFsDir, { recursive: true, force: true });
    }
    if (!fs.existsSync(this.runtimeFsDir)) {
      fs.cpSync(this.sourceFsDir, this.runtimeFsDir, { recursive: true });
    }
  }

  public ensureStarted() {
    if (this.proc && !this.proc.killed && this.proc.exitCode === null) {
      return;
    }
    if (this.starting) return;
    this.starting = true;

    try {
      this.ensureRuntimeFs(false);
      this.stdoutBuf = Buffer.alloc(0);

      const child = spawn(this.binaryPath, [], {
        cwd: this.runtimeFsDir,
        stdio: ["pipe", "pipe", "pipe"],
      });

      this.proc = child;

      child.stdout.on("data", (chunk: Buffer) => {
        this.handleStdoutChunk(chunk);
      });

      child.stderr.on("data", (chunk: Buffer) => {
        const text = chunk.toString("utf8").trim();
        if (text && process.env.EMU_DEBUG === "1") {
          console.log("[devo8s-fw]", text);
        }
      });

      child.on("exit", () => {
        if (this.proc === child) {
          this.proc = null;
        }
      });

      child.on("error", (err) => {
        console.error("[devo8s-emu] process error:", err);
        if (this.proc === child) {
          this.proc = null;
        }
      });
    } finally {
      this.starting = false;
    }
  }

  private handleStdoutChunk(chunk: Buffer) {
    this.stdoutBuf =
      this.stdoutBuf.length === 0
        ? chunk
        : Buffer.concat([this.stdoutBuf, chunk]);

    while (this.stdoutBuf.length >= 8) {
      const magicIdx = this.stdoutBuf.indexOf(MAGIC);
      if (magicIdx === -1) {
        // Keep last 3 bytes in case magic spans chunks
        this.stdoutBuf = this.stdoutBuf.subarray(
          Math.max(0, this.stdoutBuf.length - 3)
        );
        return;
      }
      if (magicIdx > 0) {
        this.stdoutBuf = this.stdoutBuf.subarray(magicIdx);
      }
      if (this.stdoutBuf.length < 8) return;

      const payloadLen = this.stdoutBuf.readUInt32LE(4);
      if (payloadLen !== EXPECTED_FRAME_BYTES) {
        // Corrupt header, advance past magic
        this.stdoutBuf = this.stdoutBuf.subarray(4);
        continue;
      }
      if (this.stdoutBuf.length < 8 + payloadLen) {
        return;
      }

      const rgbFrame = this.stdoutBuf.subarray(8, 8 + payloadLen);
      this.stdoutBuf = this.stdoutBuf.subarray(8 + payloadLen);

      const compressed = zlib.deflateSync(rgbFrame, { level: 1 });
      const b64 = compressed.toString("base64");
      this.latestFrameB64 = b64;
      this.frameSeq++;

      for (const listener of this.listeners) {
        try {
          listener(b64, this.frameSeq);
        } catch {
          // Ignore broken client stream
        }
      }
    }
  }

  private writeCommand(cmd: string) {
    this.ensureStarted();
    if (this.proc && this.proc.stdin && !this.proc.stdin.destroyed) {
      this.proc.stdin.write(cmd + "\n");
    }
  }

  public sendButton(button: DevoButton, pressed: boolean) {
    if (!VALID_BUTTONS.has(button)) return;
    this.writeCommand(`B ${button} ${pressed ? 1 : 0}`);
  }

  public sendTouch(down: boolean, x: number, y: number) {
    const cx = Math.max(0, Math.min(LCD_WIDTH - 1, Math.round(x)));
    const cy = Math.max(0, Math.min(LCD_HEIGHT - 1, Math.round(y)));
    this.writeCommand(`T ${down ? 1 : 0} ${cx} ${cy}`);
  }

  public requestFrame() {
    this.writeCommand("F");
  }

  public restart(resetStorage = false) {
    if (this.proc) {
      try {
        this.proc.kill("SIGTERM");
      } catch {
        // ignore
      }
      this.proc = null;
    }
    this.latestFrameB64 = null;
    this.ensureRuntimeFs(resetStorage);
    this.ensureStarted();
  }

  public subscribe(listener: FrameListener): () => void {
    this.ensureStarted();
    this.listeners.add(listener);
    if (this.latestFrameB64) {
      listener(this.latestFrameB64, this.frameSeq);
    } else {
      this.requestFrame();
    }
    return () => {
      this.listeners.delete(listener);
    };
  }
}

const globalForEmu = globalThis as unknown as { __devo8sEmu?: EmuManager };

export function getEmuManager(): EmuManager {
  if (!globalForEmu.__devo8sEmu) {
    globalForEmu.__devo8sEmu = new EmuManager();
  }
  return globalForEmu.__devo8sEmu;
}
