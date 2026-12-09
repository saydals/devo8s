/**
 * Deviation-style 320x240x16 LCD canvas renderer.
 * Fonts and images are the original devo8 firmware assets
 * (BDF fonts and media BMPs from saydals/devo8s, converted for the web).
 */

export interface Glyph {
  w: number;
  bbx: number[]; // [w, h, xOff, yOff]
  rows: string[];
}
export interface FontDef {
  ascent: number;
  descent: number;
  glyphs: Record<string, Glyph>;
}

export type FontKey = 'n' | 'b'; // 15normal / 23bold

// colors from fs/320x240x16/media/config.ini
export const COLORS = {
  black: '#000000',
  white: '#FFFFFF',
  select: '#00FFFF',
  battery: '#B5FF00',
  battAlarm: '#FF0000',
  dialogBody: '#E6E6E6',
  trimPos: '#0000FF',
  trimNeg: '#FF0000',
};

export interface Rect {
  x: number;
  y: number;
  w: number;
  h: number;
}

export type DrawOp =
  | { op: 'bg' }
  | { op: 'image'; file: string; x: number; y: number; w: number; h: number; sx?: number; sy?: number }
  | {
      op: 'label';
      x: number;
      y: number;
      w: number;
      h: number;
      text: string;
      font: FontKey;
      color?: string;
      bg?: string;
      align?: 'l' | 'c' | 'r';
      box?: 'fill' | 'underline';
    }
  | { op: 'text'; x: number; y: number; text: string; font: FontKey; color?: string }
  | { op: 'textsel'; x: number; y: number; w: number; text: string; arrows: boolean }
  | { op: 'button'; x: number; y: number; w: number; h: number; text: string }
  | { op: 'vbar'; x: number; y: number; w: number; h: number; value: number; min: number; max: number }
  | { op: 'vtrim'; x: number; y: number; w: number; h: number; value: number }
  | { op: 'htrim'; x: number; y: number; w: number; h: number; value: number }
  | { op: 'rect'; x: number; y: number; w: number; h: number; color?: string; width?: number };

export interface LcdAssets {
  fonts: Record<FontKey, FontDef>;
  images: Record<string, HTMLImageElement>;
}

let assets: LcdAssets | null = null;

export function setAssets(a: LcdAssets) {
  assets = a;
}
export function getAssets(): LcdAssets | null {
  return assets;
}

export async function loadAssets(): Promise<LcdAssets> {
  const [n15, b23] = await Promise.all([
    fetch('/fonts/15normal.json').then((r) => r.json()),
    fetch('/fonts/23bold.json').then((r) => r.json()),
  ]);
  const imageFiles = [
    'backgrnd',
    'arrows16',
    'spin96',
    'spinp96',
    'btn96_16',
    'btn64_16',
    'btn32_16',
    'noicon',
    'txpower',
    'toggle0',
    'toggle1',
    'toggle2',
    'exit',
    'splash',
  ];
  const images: Record<string, HTMLImageElement> = {};
  await Promise.all(
    imageFiles.map(async (f) => {
      const img = new Image();
      img.src = `/media/${f}.png`;
      await img.decode().catch(() => undefined);
      images[f] = img;
    }),
  );
  const a: LcdAssets = {
    fonts: { n: n15 as FontDef, b: b23 as FontDef },
    images,
  };
  setAssets(a);
  return a;
}

export class LcdPainter {
  constructor(private ctx: CanvasRenderingContext2D) {}

  private font(key: FontKey): FontDef {
    return assets!.fonts[key];
  }

  textWidth(str: string, key: FontKey): number {
    const f = this.font(key);
    let w = 0;
    for (const c of str) {
      const g = f.glyphs[String(c.charCodeAt(0))];
      w += g ? g.bbx[0] + g.bbx[2] + 1 : 6; // advance = ink width + xoff + CHAR_SPACING(1)
    }
    return w;
  }

  fontHeight(key: FontKey): number {
    const f = this.font(key);
    return f.ascent + f.descent;
  }

  /** Draw a glyph string. y is the top of the text box; baseline = y + ascent. */
  text(x: number, y: number, str: string, key: FontKey, color: string, clipW?: number) {
    const ctx = this.ctx;
    const f = this.font(key);
    const baseline = y + f.ascent;
    ctx.fillStyle = color;
    let cx = x;
    for (const c of str) {
      if (clipW !== undefined && cx - x > clipW) break;
      const g = f.glyphs[String(c.charCodeAt(0))];
      if (!g) {
        cx += Math.round(f.ascent / 2);
        continue;
      }
      // glyph bitmap: rows top->bottom; row i sits (bbh-1-i+bbyOff) above baseline
      const [bw, bh, xo, yo] = g.bbx;
      for (let r = 0; r < g.rows.length; r++) {
        const bits = g.rows[r];
        const dyFromBaseline = bh - 1 - r + yo; // rows above baseline (can be negative)
        const py = baseline - dyFromBaseline;
        for (let col = 0; col < bw; col++) {
          if (bits[col] === '1') {
            ctx.fillRect(cx + xo + col, py, 1, 1);
          }
        }
      }
      cx += g.bbx[0] + g.bbx[2] + 1; // CHAR_SPACING = 1 (lcd_string.c)
    }
    return cx - x;
  }

  bg() {
    const img = assets!.images['backgrnd'];
    if (img.complete && img.naturalWidth) this.ctx.drawImage(img, 0, 0, 320, 240);
    else {
      this.ctx.fillStyle = '#4A484A';
      this.ctx.fillRect(0, 0, 320, 32);
      this.ctx.fillStyle = '#4191D5';
      this.ctx.fillRect(0, 32, 320, 208);
    }
  }

  image(file: string, x: number, y: number, w: number, h: number, sx = 0, sy = 0) {
    const img = assets!.images[file];
    if (!img || !img.complete || !img.naturalWidth) return;
    this.ctx.drawImage(img, sx, sy, w, h, x, y, w, h);
  }

  rect(x: number, y: number, w: number, h: number, color: string, width = 1) {
    const ctx = this.ctx;
    ctx.strokeStyle = color;
    ctx.lineWidth = width;
    ctx.strokeRect(x + 0.5, y + 0.5, w - 1, h - 1);
  }

  fillRect(x: number, y: number, w: number, h: number, color: string) {
    this.ctx.fillStyle = color;
    this.ctx.fillRect(x, y, w, h);
  }

  label(o: Extract<DrawOp, { op: 'label' }>) {
    const fontKey = o.font;
    if (o.bg) this.fillRect(o.x, o.y, o.w, o.h, o.bg);
    if (o.box === 'underline') {
      this.fillRect(o.x, o.y + o.h - 2, o.w, 2, o.color ?? COLORS.black);
    }
    const th = this.fontHeight(fontKey);
    const ty = o.y + Math.max(0, Math.floor((o.h - th) / 2));
    const tw = this.textWidth(o.text, fontKey);
    let tx = o.x;
    if (o.align === 'c') tx = o.x + Math.max(0, Math.floor((o.w - tw) / 2));
    if (o.align === 'r') tx = o.x + o.w - tw;
    this.text(tx, ty, o.text, fontKey, o.color ?? COLORS.black, o.w);
  }

  textsel(o: Extract<DrawOp, { op: 'textsel' }>) {
    const spinFile = 'spin96';
    this.image(spinFile, o.x, o.y, o.w, 16);
    if (o.arrows) {
      this.image('arrows16', o.x, o.y, 16, 16, 48, 0); // left arrow
      this.image('arrows16', o.x + o.w - 16, o.y, 16, 16, 32, 0); // right arrow
    }
    const tw = this.textWidth(o.text, 'n');
    const tx = o.x + Math.max(0, Math.floor((o.w - tw) / 2));
    this.text(tx, o.y + 1, o.text, 'n', COLORS.black, o.w - 32);
  }

  button(o: Extract<DrawOp, { op: 'button' }>) {
    const file = o.w >= 96 ? 'btn96_16' : o.w >= 64 ? 'btn64_16' : 'btn32_16';
    this.image(file, o.x, o.y, o.w, o.h);
    const tw = this.textWidth(o.text, 'n');
    const tx = o.x + Math.max(0, Math.floor((o.w - tw) / 2));
    this.text(tx, o.y + 1, o.text, 'n', COLORS.black, o.w);
  }

  vbar(o: Extract<DrawOp, { op: 'vbar' }>) {
    // gui/bargraph.c BAR_VERTICAL: fill from the bottom of the box up to the level
    const ctx = this.ctx;
    this.rect(o.x, o.y, o.w, o.h, COLORS.white, 1);
    const range = o.max - o.min;
    let v = Math.max(o.min, Math.min(o.max, o.value));
    const ih = o.h - 4;
    const fillH = Math.round((ih * (v - o.min)) / range);
    ctx.fillStyle = COLORS.black;
    ctx.fillRect(o.x + 2, o.y + 2 + (ih - fillH), o.w - 4, fillH);
  }

  vtrim(o: Extract<DrawOp, { op: 'vtrim' }>) {
    this.rect(o.x, o.y, o.w, o.h, COLORS.white, 1);
    const mid = o.y + o.h / 2;
    const v = Math.max(-100, Math.min(100, o.value / 100));
    const py = mid - (v * o.h) / 200;
    this.fillRect(o.x + 2, py - 1, o.w - 4, 3, v >= 0 ? COLORS.trimPos : COLORS.trimNeg);
    this.fillRect(o.x + 1, mid, o.w - 2, 1, COLORS.white);
  }

  htrim(o: Extract<DrawOp, { op: 'htrim' }>) {
    this.rect(o.x, o.y, o.w, o.h, COLORS.white, 1);
    const mid = o.x + o.w / 2;
    const v = Math.max(-100, Math.min(100, o.value / 100));
    const px = mid + (v * o.w) / 200;
    this.fillRect(px - 1, o.y + 2, 3, o.h - 4, v >= 0 ? COLORS.trimPos : COLORS.trimNeg);
    this.fillRect(mid, o.y + 1, 1, o.h - 2, COLORS.white);
  }

  draw(ops: DrawOp[], focus?: Rect) {
    this.bg();
    for (const o of ops) {
      switch (o.op) {
        case 'bg':
          this.bg();
          break;
        case 'image':
          this.image(o.file, o.x, o.y, o.w, o.h, o.sx ?? 0, o.sy ?? 0);
          break;
        case 'label':
          this.label(o);
          break;
        case 'text':
          this.text(o.x, o.y, o.text, o.font, o.color ?? COLORS.black);
          break;
        case 'textsel':
          this.textsel(o);
          break;
        case 'button':
          this.button(o);
          break;
        case 'vbar':
          this.vbar(o);
          break;
        case 'vtrim':
          this.vtrim(o);
          break;
        case 'htrim':
          this.htrim(o);
          break;
        case 'rect':
          this.rect(o.x, o.y, o.w, o.h, o.color ?? COLORS.select, o.width ?? 1);
          break;
      }
    }
    if (focus) {
      // _gui_hilite_selected: cyan selection rect, width 2
      this.rect(focus.x - 1, focus.y - 1, focus.w + 2, focus.h + 2, COLORS.select, 2);
    }
  }
}
