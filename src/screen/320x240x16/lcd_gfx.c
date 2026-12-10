/************************************
This is a our graphics core library, for all our displays. 
We'll be adapting all the
existing libaries to use this core to make updating, support 
and upgrading easier!

Adafruit invests time and resources providing this open source code, 
please support Adafruit and open-source hardware by purchasing 
products from Adafruit!

Written by Limor Fried/Ladyada  for Adafruit Industries.  
BSD license, check license.txt for more information
All text above must be included in any redistribution
****************************************/


#include "common.h"
#include <stdlib.h>
#include <stdio.h>
#include "gui/gui.h"

/* helper functions */

#define swap(x, y) {int __tmp = x; x = y; y = __tmp;}

void LCD_DrawFastVLine(int16_t x, int16_t y, 
                 int16_t h, uint16_t color) {
    LCD_DrawStart(x, y, x, y + h -1, DRAW_NWSE); // bug fix: should be y+ h-1
    while(h--)
        LCD_DrawPixel(color);
    LCD_DrawStop();
}

#if !defined(_DEVO12_TARGET_H_) || defined(EMULATOR)
void LCD_DrawFastHLine(u16 x, u16 y, u16 w, u16 color) {
    LCD_DrawStart(x, y, x + w - 1, y, DRAW_NWSE);
    while(w--)
        LCD_DrawPixel(color);
    LCD_DrawStop();
}
#endif

void LCD_DrawDashedHLine(int16_t x, int16_t y, 
             int16_t w, int16_t space, uint16_t color)
{
    LCD_DrawStart(x, y, x + w -1, y, DRAW_NWSE);
    int16_t x1;
    for (x1 = 0; x1 < w; x1++)
        if ((x1 / space) & 0x01)
            LCD_DrawPixelXY(x1 + x, y, color);
    LCD_DrawStop();
}

void LCD_DrawDashedVLine(int16_t x, int16_t y, 
             int16_t h, int16_t space, uint16_t color) {
    LCD_DrawStart(x, y, x, y + h -1, DRAW_NWSE);
    int16_t y1;
    for (y1 = 0; y1 < h; y1++)
        if ((y1 / space) & 0x01)
            LCD_DrawPixelXY(x, y1 + y, color);
    LCD_DrawStop();
}

struct circle {
    int f;
    int ddF_x;
    int ddF_y;
    int x;
    int y;
};

void _calcCircleHelper(struct circle *c)
{
    if (c->f >= 0) {
        c->y     -= 1;
        c->ddF_y += 2;
        c->f     += c->ddF_y;
    }
    c->x     += 1;
    c->ddF_x += 2;
    c->f     += c->ddF_x;
}
// used to do circles and roundrects!
void fillCircleHelper(int x0, int y0, int r,
                unsigned cornername, int delta, unsigned color) {
  struct circle c = {1 - r, 1, -2 * r, 0, r};

  while (c.x<c.y) {
    _calcCircleHelper(&c);
    if (cornername & 0x1) {
      LCD_DrawFastVLine(x0+c.x, y0-c.y, 2*c.y+1+delta, color);
      LCD_DrawFastVLine(x0+c.y, y0-c.x, 2*c.x+1+delta, color);
    }
    if (cornername & 0x2) {
      LCD_DrawFastVLine(x0-c.x, y0-c.y, 2*c.y+1+delta, color);
      LCD_DrawFastVLine(x0-c.y, y0-c.x, 2*c.x+1+delta, color);
    }
  }
}

void drawCircleHelper( int x0, int y0,
               int r, unsigned cornername, unsigned color) {
  struct circle c = {1 - r, 1, -2 * r, 0, r};

  while (c.x<c.y) {
    _calcCircleHelper(&c);
    if (cornername & 0x4) {
      LCD_DrawPixelXY(x0 + c.x, y0 + c.y, color);
      LCD_DrawPixelXY(x0 + c.y, y0 + c.x, color);
    } 
    if (cornername & 0x2) {
      LCD_DrawPixelXY(x0 + c.x, y0 - c.y, color);
      LCD_DrawPixelXY(x0 + c.y, y0 - c.x, color);
    }
    if (cornername & 0x8) {
      LCD_DrawPixelXY(x0 - c.y, y0 + c.x, color);
      LCD_DrawPixelXY(x0 - c.x, y0 + c.y, color);
    }
    if (cornername & 0x1) {
      LCD_DrawPixelXY(x0 - c.y, y0 - c.x, color);
      LCD_DrawPixelXY(x0 - c.x, y0 - c.y, color);
    }
  }
}

/* end of helper functions */

// draw a circle outline
void LCD_DrawCircle(u16 x0, u16 y0, u16 r, u16 color)
{
  struct circle c = {1 - r, 1, -2 * r, 0, r};

  LCD_DrawPixelXY(x0, y0+r, color);
  LCD_DrawPixelXY(x0, y0-r, color);
  LCD_DrawPixelXY(x0+r, y0, color);
  LCD_DrawPixelXY(x0-r, y0, color);

  while (c.x<c.y) {
    _calcCircleHelper(&c);
    LCD_DrawPixelXY(x0 + c.x, y0 + c.y, color);
    LCD_DrawPixelXY(x0 - c.x, y0 + c.y, color);
    LCD_DrawPixelXY(x0 + c.x, y0 - c.y, color);
    LCD_DrawPixelXY(x0 - c.x, y0 - c.y, color);
    LCD_DrawPixelXY(x0 + c.y, y0 + c.x, color);
    LCD_DrawPixelXY(x0 - c.y, y0 + c.x, color);
    LCD_DrawPixelXY(x0 + c.y, y0 - c.x, color);
    LCD_DrawPixelXY(x0 - c.y, y0 - c.x, color);
    
  }
}

void LCD_FillCircle(u16 x0, u16 y0, u16 r, u16 color)
{
    LCD_DrawFastVLine(x0, y0-r, 2*r+1, color);
    fillCircleHelper(x0, y0, r, 3, 0, color);
}


// bresenham's algorithm - thx wikpedia
void LCD_DrawLine(u16 x0, u16 y0, u16 x1, u16 y1, u16 color)
{
  int steep = abs(y1 - y0) > abs(x1 - x0);
  if (steep) {
    swap(x0, y0);
    swap(x1, y1);
  }

  if (x0 > x1) {
    swap(x0, x1);
    swap(y0, y1);
  }

  int dx, dy;
  dx = x1 - x0;
  dy = abs(y1 - y0);

  int err = dx / 2;
  int ystep;

  if (y0 < y1) {
    ystep = 1;
  } else {
    ystep = -1;
  }

  for (; x0<=x1; x0++) {
    if (steep) {
      LCD_DrawPixelXY(y0, x0, color);
    } else {
      LCD_DrawPixelXY(x0, y0, color);
    }
    err -= dy;
    if (err < 0) {
      y0 += ystep;
      err += dx;
    }
  }
}

// draw a rectangle
void LCD_DrawRect(u16 x, u16 y, u16 w, u16 h, u16 color)
{
  LCD_DrawFastHLine(x, y, w, color);
  LCD_DrawFastHLine(x, y+h-1, w, color);
  LCD_DrawFastVLine(x, y, h, color);
  LCD_DrawFastVLine(x+w-1, y, h, color);
}

#if !defined(_DEVO12_TARGET_H_) || defined(EMULATOR)
void LCD_FillRect(u16 x, u16 y, u16 w, u16 h, u16 color)
{
    u32 bytes = (u32)w * h;
    LCD_DrawStart(x, y, x + w - 1, y + h - 1, DRAW_NWSE);  // Bug fix: should be y+h-1 instead of y+h
    while(bytes--)
        LCD_DrawPixel(color);
    LCD_DrawStop();
}
#endif

// draw a rounded rectangle!
void LCD_DrawRoundRect(u16 x, u16 y, u16 w, u16 h, u16 r, u16 color)
{
  // smarter version
  LCD_DrawFastHLine(x+r  , y    , w-2*r, color); // Top
  LCD_DrawFastHLine(x+r  , y+h-1, w-2*r, color); // Bottom
  LCD_DrawFastVLine(  x    , y+r  , h-2*r, color); // Left
  LCD_DrawFastVLine(  x+w-1, y+r  , h-2*r, color); // Right
  // draw four corners
  drawCircleHelper(x+r    , y+r    , r, 1, color);
  drawCircleHelper(x+w-r-1, y+r    , r, 2, color);
  drawCircleHelper(x+w-r-1, y+h-r-1, r, 4, color);
  drawCircleHelper(x+r    , y+h-r-1, r, 8, color);
}

// fill a rounded rectangle!
void LCD_FillRoundRect(u16 x, u16 y, u16 w, u16 h, u16 r, u16 color)
{
  // smarter version
  LCD_FillRect(x+r, y, w-2*r, h, color);

  // draw four corners
  fillCircleHelper(x+w-r-1, y+r, r, 1, h-2*r-1, color);
  fillCircleHelper(x+r    , y+r, r, 2, h-2*r-1, color);
}

// draw a triangle!
void LCD_DrawTriangle(u16 x0, u16 y0, u16 x1, u16 y1, u16 x2, u16 y2, u16 color)
{
  LCD_DrawLine(x0, y0, x1, y1, color);
  LCD_DrawLine(x1, y1, x2, y2, color);
  LCD_DrawLine(x2, y2, x0, y0, color);
}

// fill a triangle!
void LCD_FillTriangle(u16 x0, u16 y0, u16 x1, u16 y1, u16 x2, u16 y2, u16 color)
{
  int16_t a, b, y, last;

  // Sort coordinates by Y order (y2 >= y1 >= y0)
  if (y0 > y1) {
    swap(y0, y1); swap(x0, x1);
  }
  if (y1 > y2) {
    swap(y2, y1); swap(x2, x1);
  }
  if (y0 > y1) {
    swap(y0, y1); swap(x0, x1);
  }

  if(y0 == y2) { // Handle awkward all-on-same-line case as its own thing
    a = b = x0;
    if(x1 < a)      a = x1;
    else if(x1 > b) b = x1;
    if(x2 < a)      a = x2;
    else if(x2 > b) b = x2;
    LCD_DrawFastHLine(a, y0, b-a+1, color);
    return;
  }

  int
    dx01 = x1 - x0,
    dy01 = y1 - y0,
    dx02 = x2 - x0,
    dy02 = y2 - y0,
    dx12 = x2 - x1,
    dy12 = y2 - y1,
    sa   = 0,
    sb   = 0;

  // For upper part of triangle, find scanline crossings for segments
  // 0-1 and 0-2.  If y1=y2 (flat-bottomed triangle), the scanline y1
  // is included here (and second loop will be skipped, avoiding a /0
  // error there), otherwise scanline y1 is skipped here and handled
  // in the second loop...which also avoids a /0 error here if y0=y1
  // (flat-topped triangle).
  if(y1 == y2) last = y1;   // Include y1 scanline
  else         last = y1-1; // Skip it

  for(y=y0; y<=last; y++) {
    a   = x0 + sa / dy01;
    b   = x0 + sb / dy02;
    sa += dx01;
    sb += dx02;
    /* longhand:
    a = x0 + (x1 - x0) * (y - y0) / (y1 - y0);
    b = x0 + (x2 - x0) * (y - y0) / (y2 - y0);
    */
    if(a > b) swap(a,b);
    LCD_DrawFastHLine(a, y, b-a+1, color);
  }

  // For lower part of triangle, find scanline crossings for segments
  // 0-2 and 1-2.  This loop is skipped if y1=y2.
  sa = dx12 * (y - y1);
  sb = dx02 * (y - y0);
  for(; y<=y2; y++) {
    a   = x1 + sa / dy12;
    b   = x0 + sb / dy02;
    sa += dx12;
    sb += dx02;
    /* longhand:
    a = x1 + (x2 - x1) * (y - y1) / (y2 - y1);
    b = x0 + (x2 - x0) * (y - y0) / (y2 - y0);
    */
    if(a > b) swap(a,b);
    LCD_DrawFastHLine(a, y, b-a+1, color);
  }
}

#ifdef USE_PBM_IMAGE
#define IS_WHITESPACE(x) ((x) == 0x0a || (x) == ' ')
u8 LCD_ImageIsTransparent(const char *file)
{
    (void)file;
    return 0;
}

static int image_read_header(FILE *fh, u16 *w, u16 *h, u32 *black, u32 *white)
{
    u8 buf[48];
    int err = 0;
    u16 *w_h[] = {w, h};
    *white = 0xffffff;
    *black = 0x000000;

    *w = 0;
    *h = 0;
    int ret = fread(buf,3, 1, fh);
    if (ret != 1 || buf[0] != 'P' || buf[1] != '4') {
        err = 1;
    }

    if (fgets((char *)buf, sizeof(buf), fh) == NULL) {
        printf("DEBUG: image_read_header: Error: failed to read comment or dimensions\n");
        return 0;
    }
    if (buf[0] == '#') {
        if (fgets((char *)buf, sizeof(buf), fh) == NULL) {
            printf("DEBUG: image_read_header: Error: failed to read dimensions\n");
            return 0;
        }
    }
    u8 *ptr = buf;
    for (int i = 0; i < 2; i++) {
        u16 *v = w_h[i];
        while(!err) {
            if (ptr == buf + sizeof(buf) || (! IS_WHITESPACE(*ptr) && (*ptr < '0' || *ptr > '9'))) {
                err = 1;
                break;
            }
            if (IS_WHITESPACE(*ptr)) {
                ptr++;
                break;
            }
            *v = *v * 10 + *ptr - '0';
            ptr++;
        }
    }
    if (err) {
        printf("DEBUG: image_read_header: Error: %d, h:%d w:%d\n", err, *h, *w);
        return 0;
    }
    return 1;
}

u8 LCD_ImageDimensions(const char *file, u16 *w, u16 *h)
{
    FILE *fh;
    u32 black, white;
    fh = fopen(file, "r");
    if(! fh) {
        return 0;
    }
    int ret = image_read_header(fh, w, h, &black, &white);
    fclose(fh);
    return ret;
}

void LCD_DrawWindowedImageFromFile(u16 x, u16 y, const char *file, s16 w, s16 h, u16 x_off, u16 y_off)
{
    FILE *fh;
    u32 black, white;
    u8 buf[48];
    u16 img_w = 0, img_h = 0;

    fh = fopen(file, "rb");
    if(! fh) {
        printf("DEBUG: LCD_DrawWindowedImageFromFile: Image not found: %s\n", file);
        if (w > 0 && h > 0)
            LCD_FillRect(x, y, w, h, 0);
        return;
    }
    if (! image_read_header(fh, &img_w, &img_h, &black, &white)) {
        fclose(fh);
        return;
    }
    //printf("DEBUG: LCD_DrawWindowedImageFromFile: %s %dx%d %06x %06x\n", file, img_w, img_h, black, white);
    if (img_w > sizeof(buf)*8) {
        printf("DEBUG: LCD_DrawWindowedImageFromFile: Image is too wide: %d > %d\n", img_w, sizeof(buf)*8);
        fclose(fh);
        return;
    }
    if (w < 0)
        w = img_w;
    if (h < 0)
        h = img_h;
    LCD_DrawStart(x, y, x + w - 1, y + h -1, DRAW_NWSE);
    unsigned bytes = (img_w + 7) / 8;
    fseek(fh, bytes * y_off, SEEK_CUR);
    for (int i = 0; i < h; i++) {
        int ret = fread(buf, bytes, 1, fh);
        if (ret != 1) {
            //printf("DEBUG: LCD_DrawWindowedImageFromFile: Buffer read issue? (%s, %d, %d)\n", file, ret, i);
            break;
        }
        for (int j = 0; j < w; j++) {
            unsigned val = buf[(j + x_off) / 8] & (1 << (7 - ((j + x_off) % 8)));
            LCD_DrawPixelXY(x+j, y+i, val ? black : white);
        }
    }
    fclose(fh);
    LCD_DrawStop(); 
}
#else
u8 LCD_ImageIsTransparent(const char *file)
{
    FILE *fh;
    u8 buf[0x46];
    fh = fopen(file, "r");
    if(! fh) {
        return 0;
    }
    u32 compression;

    if(fread(buf, 0x46, 1, fh) != 1 || buf[0] != 'B' || buf[1] != 'M')
    {
        printf("DEBUG: LCD_ImageIsTransparent: Buffer read issue?\n");
        fclose(fh);
        return 0;
    }
    fclose(fh);
    compression = *((u32 *)(buf + 0x1e));
    if(compression == 3)
    {
        if(*((u16 *)(buf + 0x36)) == 0x7c00 
           && *((u16 *)(buf + 0x3a)) == 0x03e0
           && *((u16 *)(buf + 0x3e)) == 0x001f
           && *((u16 *)(buf + 0x42)) == 0x8000)
        {
            return 1;
        }
        /* V3/V4/V5 headers carry an explicit alpha mask */
        if(*((u32 *)(buf + 0x0e)) >= 56 && *((u32 *)(buf + 0x42)) != 0)
        {
            return 1;
        }
    }
    return 0;
}

u8 LCD_ImageDimensions(const char *file, u16 *w, u16 *h)
{
    FILE *fh;
    u8 buf[0x1a];
    s32 iw, ih;
    *w = 0;
    *h = 0;
    fh = fopen(file, "r");
    if(! fh) {
        return 0;
    }

    if(fread(buf, 0x1a, 1, fh) != 1 || buf[0] != 'B' || buf[1] != 'M')
    {
        fclose(fh);
        printf("DEBUG: LCD_ImageDimensions: Buffer read issue?\n");
        return 0;
    }
    fclose(fh);
    iw = *((s32 *)(buf + 0x12));
    ih = *((s32 *)(buf + 0x16));
    if(ih < 0) /* top-down BMP */
        ih = -ih;
    if(iw <= 0 || ih <= 0)
        return 0;
    *w = iw;
    *h = ih;
    return 1;
}

/* Generic BMP decoder for non-native formats: converts 1/4/8bpp palette
 * and 16/24/32bpp direct BMPs (BI_RGB defaults or arbitrary BI_BITFIELDS
 * masks, top-down or bottom-up, headers of 40/52/56/108/124 bytes) to
 * RGB565 on the fly, streaming row by row. Window semantics (w/h/x_off/
 * y_off, 1:1 crop) match LCD_DrawWindowedImageFromFile. RLE-compressed
 * and OS/2 CORE-header BMPs are rejected. Takes ownership of fh. */
struct bmp_chan {
    u32 mask;
    int shift;
    int bits;
};

static void bmp_chan_init(struct bmp_chan *c, u32 mask)
{
    c->mask = mask;
    c->shift = 0;
    c->bits = 0;
    if (mask) {
        while (! (mask & 1)) {
            mask >>= 1;
            c->shift++;
        }
        while (mask & 1) {
            mask >>= 1;
            c->bits++;
        }
    }
}

static int bmp_chan_valid(const struct bmp_chan *c, u16 bpp)
{
    if (! c->mask || c->bits == 0 || c->bits > 16)
        return 0;
    if (bpp < 32 && (c->mask >> bpp))
        return 0;
    return (c->mask >> c->shift) == ((1u << c->bits) - 1);
}

static unsigned bmp_scale_chan(unsigned val, int bits, unsigned maxout)
{
    unsigned maxin;
    if (bits == 0)
        return 0;
    maxin = (1u << bits) - 1;
    if (maxin == maxout)
        return val;
    return (val * maxout + (maxin >> 1)) / maxin;
}

static u16 bmp_convert_direct(u32 v, const struct bmp_chan *r, const struct bmp_chan *g, const struct bmp_chan *b)
{
    unsigned rv = bmp_scale_chan((v & r->mask) >> r->shift, r->bits, 31);
    unsigned gv = bmp_scale_chan((v & g->mask) >> g->shift, g->bits, 63);
    unsigned bv = bmp_scale_chan((v & b->mask) >> b->shift, b->bits, 31);
    return (u16)((rv << 11) | (gv << 5) | bv);
}

#define BMP_CHUNK 256
struct bmp_cursor {
    FILE *fh;
    u8 buf[BMP_CHUNK];
    unsigned len;
    unsigned pos;
};

static int bmp_next_byte(struct bmp_cursor *c)
{
    if (c->pos >= c->len) {
        c->len = fread(c->buf, 1, sizeof(c->buf), c->fh);
        c->pos = 0;
        if (c->len == 0)
            return -1;
    }
    return c->buf[c->pos++];
}

static u16 bmp_palette[256];

static void bmp_draw_generic(FILE *fh, u16 x, u16 y, const char *file, s16 w, s16 h, u16 x_off, u16 y_off)
{
    u8 hdr[0x46];
    u32 pixoff, hdrsize, compression, clrused;
    s32 img_w_s, img_h_s;
    u32 img_w, img_h, stride;
    u16 planes, bpp;
    int top_down;
    struct bmp_chan rchan, gchan, bchan, achan;
    struct bmp_cursor cur;
    int need_resync = 0;
    int failed = 0;
    u32 row;

    fseek(fh, 0, SEEK_SET);
    if (fread(hdr, 0x46, 1, fh) != 1 || hdr[0] != 'B' || hdr[1] != 'M') {
        fclose(fh);
        return;
    }
    pixoff = *((u32 *)(hdr + 0x0a));
    hdrsize = *((u32 *)(hdr + 0x0e));
    img_w_s = *((s32 *)(hdr + 0x12));
    img_h_s = *((s32 *)(hdr + 0x16));
    planes = *((u16 *)(hdr + 0x1a));
    bpp = *((u16 *)(hdr + 0x1c));
    compression = *((u32 *)(hdr + 0x1e));
    clrused = *((u32 *)(hdr + 0x2e));
    top_down = img_h_s < 0;
    img_w = (u32)img_w_s;
    img_h = top_down ? (u32)(-img_h_s) : (u32)img_h_s;
    if (planes != 1 || ! (hdrsize == 40 || hdrsize == 52 || hdrsize == 56 || hdrsize == 108 || hdrsize == 124)
        || (compression != 0 && compression != 3)
        || ! (bpp == 1 || bpp == 4 || bpp == 8 || bpp == 16 || bpp == 24 || bpp == 32)
        || img_w_s <= 0 || img_h_s == 0 || img_w > 4096 || img_h > 4096
        || (bpp <= 8 && compression != 0))
    {
        printf("DEBUG: LCD_DrawWindowedImageFromFile: BMP Format not correct\n");
        fclose(fh);
        return;
    }
    memset(&rchan, 0, sizeof(rchan));
    memset(&gchan, 0, sizeof(gchan));
    memset(&bchan, 0, sizeof(bchan));
    memset(&achan, 0, sizeof(achan));
    if (bpp > 8) {
        u32 rm, gm, bm, am = 0;
        if (compression == 3) {
            rm = *((u32 *)(hdr + 0x36));
            gm = *((u32 *)(hdr + 0x3a));
            bm = *((u32 *)(hdr + 0x3e));
            if (hdrsize >= 56)
                am = *((u32 *)(hdr + 0x42));
        } else if (bpp == 16) {
            rm = 0x7c00; gm = 0x03e0; bm = 0x001f;
        } else { /* 24/32 BI_RGB: byte order B,G,R[,unused] */
            rm = 0x00ff0000; gm = 0x0000ff00; bm = 0x000000ff;
        }
        bmp_chan_init(&rchan, rm);
        bmp_chan_init(&gchan, gm);
        bmp_chan_init(&bchan, bm);
        bmp_chan_init(&achan, am);
        if (! bmp_chan_valid(&rchan, bpp) || ! bmp_chan_valid(&gchan, bpp) || ! bmp_chan_valid(&bchan, bpp)
            || (am && ! bmp_chan_valid(&achan, bpp)))
        {
            printf("DEBUG: LCD_DrawWindowedImageFromFile: BMP Format not correct\n");
            fclose(fh);
            return;
        }
    } else {
        u32 count = clrused ? clrused : (1u << bpp);
        u32 i;
        if (count > 256)
            count = 256;
        memset(bmp_palette, 0, sizeof(bmp_palette));
        fseek(fh, 14 + hdrsize, SEEK_SET);
        for (i = 0; i < count; i++) {
            u8 e[4];
            if (fread(e, 4, 1, fh) != 1)
                break;
            /* RGBQUAD entry: blue, green, red, reserved */
            bmp_palette[i] = (u16)(((e[2] >> 3) << 11) | ((e[1] >> 2) << 5) | (e[0] >> 3));
        }
    }
    if (w < 0)
        w = (s16)img_w;
    if (h < 0)
        h = (s16)img_h;
    if ((u32)x_off + (u32)(u16)w > img_w || (u32)y_off + (u32)(u16)h > img_h)
    {
        printf("DEBUG: LCD_DrawWindowedImageFromFile (%s): Dimensions asked for are out of bounds\n", file);
        printf("size: (%d x %d) bounds(%d x %d)\n", (u16)img_w, (u16)img_h, (u16)(w + x_off), (u16)(h + y_off));
        fclose(fh);
        return;
    }
    stride = ((img_w * bpp + 31) / 32) * 4;
    cur.fh = fh;
    LCD_DrawStart(x, y, x + w - 1, y + h - 1, top_down ? DRAW_NWSE : DRAW_SWNE);
    for (row = 0; row < (u32)(u16)h && ! failed; row++) {
        u32 file_row = top_down ? (y_off + row) : (img_h - (y_off + (u32)(u16)h) + row);
        u16 dst_y = top_down ? (y + row) : (y + h - 1 - row);
        u32 i;
        int cur_byte = 0;
        int second_half = 0;  /* 4bpp: next pixel is low nibble of cur_byte */
        int bits_left = 0;    /* 1bpp: bits remaining in cur_byte */
        fseek(fh, pixoff + file_row * stride + (x_off * bpp) / 8, SEEK_SET);
        cur.len = 0;
        cur.pos = 0;
        if (bpp == 4) {
            second_half = (x_off & 1) ? 1 : 0;
            if (second_half) {
                cur_byte = bmp_next_byte(&cur);
                if (cur_byte < 0)
                    failed = 1;
            }
        } else if (bpp == 1) {
            cur_byte = bmp_next_byte(&cur);
            if (cur_byte < 0) {
                failed = 1;
            } else {
                cur_byte <<= (x_off % 8);
                bits_left = 8 - (x_off % 8);
            }
        }
        for (i = 0; i < (u32)(u16)w && ! failed; i++) {
            u16 color = 0;
            int transparent = 0;
            int b1, b2, b3, b4;
            u32 v;
            switch (bpp) {
            case 32:
                b1 = bmp_next_byte(&cur);
                b2 = bmp_next_byte(&cur);
                b3 = bmp_next_byte(&cur);
                b4 = bmp_next_byte(&cur);
                if (b1 < 0 || b2 < 0 || b3 < 0 || b4 < 0) { failed = 1; break; }
                v = (u32)b1 | ((u32)b2 << 8) | ((u32)b3 << 16) | ((u32)b4 << 24);
                color = bmp_convert_direct(v, &rchan, &gchan, &bchan);
                if (achan.mask && ((v & achan.mask) >> achan.shift) == 0)
                    transparent = 1;
                break;
            case 24:
                b1 = bmp_next_byte(&cur);
                b2 = bmp_next_byte(&cur);
                b3 = bmp_next_byte(&cur);
                if (b1 < 0 || b2 < 0 || b3 < 0) { failed = 1; break; }
                v = (u32)b1 | ((u32)b2 << 8) | ((u32)b3 << 16);
                color = bmp_convert_direct(v, &rchan, &gchan, &bchan);
                if (achan.mask && ((v & achan.mask) >> achan.shift) == 0)
                    transparent = 1;
                break;
            case 16:
                b1 = bmp_next_byte(&cur);
                b2 = bmp_next_byte(&cur);
                if (b1 < 0 || b2 < 0) { failed = 1; break; }
                v = (u32)b1 | ((u32)b2 << 8);
                color = bmp_convert_direct(v, &rchan, &gchan, &bchan);
                if (achan.mask && ((v & achan.mask) >> achan.shift) == 0)
                    transparent = 1;
                break;
            case 8:
                b1 = bmp_next_byte(&cur);
                if (b1 < 0) { failed = 1; break; }
                color = bmp_palette[b1 & 0xff];
                break;
            case 4:
                if (! second_half) {
                    cur_byte = bmp_next_byte(&cur);
                    if (cur_byte < 0) { failed = 1; break; }
                    color = bmp_palette[(cur_byte >> 4) & 0x0f];
                    second_half = 1;
                } else {
                    color = bmp_palette[cur_byte & 0x0f];
                    second_half = 0;
                }
                break;
            default: /* 1bpp */
                color = bmp_palette[(cur_byte >> 7) & 1];
                cur_byte <<= 1;
                if (--bits_left == 0 && i + 1 < (u32)(u16)w) {
                    cur_byte = bmp_next_byte(&cur);
                    if (cur_byte < 0) { failed = 1; break; }
                    bits_left = 8;
                }
                break;
            }
            if (failed)
                break;
            if (LCD_DEPTH == 1)
                color = (color & 0x8410) == 0x8410 ? 0 : 0xffff;
#ifdef TRANSPARENT_COLOR
            LCD_DrawPixel(transparent ? TRANSPARENT_COLOR : color);
#else
            if (transparent) {
                need_resync = 1;
            } else if (need_resync) {
                LCD_DrawPixelXY(x + i, dst_y, color);
                need_resync = 0;
            } else {
                LCD_DrawPixel(color);
            }
#endif
        }
        CLOCK_ResetWatchdog();
    }
    LCD_DrawStop();
    fclose(fh);
}

void LCD_DrawWindowedImageFromFile(u16 x, u16 y, const char *file, s16 w, s16 h, u16 x_off, u16 y_off)
{
    int i, j;
    FILE *fh;
    unsigned transparent = 0;
    unsigned row_has_transparency = 0;
    (void)row_has_transparency;

    u8 buf[480 * 2];

    if (w == 0 || h == 0)
        return;

    fh = fopen(file, "rb");
    if(! fh) {
        printf("DEBUG: LCD_DrawWindowedImageFromFile: Image not found: %s\n", file);
        if (w > 0 && h > 0)
            LCD_FillRect(x, y, w, h, 0);
        return;
    }
    setbuf(fh, 0);
    u32 img_w, img_h, offset, compression;

    if(fread(buf, 0x46, 1, fh) != 1 || buf[0] != 'B' || buf[1] != 'M')
    {
        fclose(fh);
        printf("DEBUG: LCD_DrawWindowedImageFromFile: Buffer read issue?\n");
        return;
    }
    compression = *((u32 *)(buf + 0x1e));
    {
        /* Native fast path: 16bpp BI_BITFIELDS with 565 masks or 1555+alpha
         * masks is handled by the original code below. Everything else is
         * converted by the generic decoder. bmp_draw_generic() closes fh. */
        int native = *((u16 *)(buf + 0x1a)) == 1 && *((u16 *)(buf + 0x1c)) == 16 && compression == 3
            && (((*((u16 *)(buf + 0x36)) == 0xf800 && *((u16 *)(buf + 0x3a)) == 0x07e0 && *((u16 *)(buf + 0x3e)) == 0x001f))
             || (*((u16 *)(buf + 0x36)) == 0x7c00 && *((u16 *)(buf + 0x3a)) == 0x03e0 && *((u16 *)(buf + 0x3e)) == 0x001f && *((u16 *)(buf + 0x42)) == 0x8000));
        if (! native) {
            bmp_draw_generic(fh, x, y, file, w, h, x_off, y_off);
            return;
        }
    }
    if(*((u16 *)(buf + 0x1a)) != 1      /* 1 plane */
       || *((u16 *)(buf + 0x1c)) != 16  /* 16bpp */
       || (compression != 0 && compression != 3)  /* BI_RGB or BI_BITFIELDS */
      )
    {
        fclose(fh);
        printf("DEBUG: LCD_DrawWindowedImageFromFile: BMP Format not correct\n");
        return;
    }
    if(compression == 3)
    {
        if(*((u16 *)(buf + 0x36)) == 0x7c00 
           && *((u16 *)(buf + 0x3a)) == 0x03e0
           && *((u16 *)(buf + 0x3e)) == 0x001f
           && *((u16 *)(buf + 0x42)) == 0x8000)
        {
            transparent = 1;
        } else if(*((u16 *)(buf + 0x36)) != 0xf800 
           || *((u16 *)(buf + 0x3a)) != 0x07e0
           || *((u16 *)(buf + 0x3e)) != 0x001f)
        {
            fclose(fh);
            printf("DEBUG: LCD_DrawWindowedImageFromFile: BMP Format not correct second check\n");
            return;
        }
    }
    offset = *((u32 *)(buf + 0x0a));
    img_w = *((u32 *)(buf + 0x12));
    img_h = *((u32 *)(buf + 0x16));
    if(w < 0)
        w = img_w;
    if(h < 0)
        h = img_h;
    if((u16)w + x_off > img_w || (u16)h + y_off > img_h)
    {
        printf("DEBUG: LCD_DrawWindowedImageFromFile (%s): Dimensions asked for are out of bounds\n", file);
        printf("size: (%d x %d) bounds(%d x %d)\n", (u16)img_w, (u16)img_h, (u16)(w + x_off), (u16)(h + y_off));
        fclose(fh);
        return;
    }

    offset += (img_w * (img_h - (y_off + h)) + x_off) * 2;
    fseek(fh, offset, SEEK_SET);
    LCD_DrawStart(x, y, x + w - 1, y + h - 1, DRAW_SWNE);
    /* Bitmap start is at lower-left corner */
    for (j = 0; j < h; j++) {
        if (fread(buf, 2 * w, 1, fh) != 1)
            break;
        u16 *color = (u16 *)buf;
        if(transparent) {
#ifdef TRANSPARENT_COLOR
            //Display supports a transparent color
            for (i = 0; i < w; i++ ) {
                u32 c;
                if((*color & 0x8000)) {
                    //convert 1555 -> 565
                    c = ((*color & 0x7fe0) << 1) | (*color & 0x1f);
                } else {
                    c = TRANSPARENT_COLOR;
                }
                LCD_DrawPixel(c);
                color++;
            }
#else
            unsigned last_pixel_transparent = row_has_transparency;
            row_has_transparency = 0;
            for (i = 0; i < w; i++ ) {
                if((*color & 0x8000)) {
                    //convert 1555 -> 565
                    unsigned c = ((*color & 0x7fe0) << 1) | (*color & 0x1f);
                    if(last_pixel_transparent) {
                        LCD_DrawPixelXY(x + i, y + h - j - 1, c);
                        last_pixel_transparent = 0;
                    } else {
                        LCD_DrawPixel(c);
                    }
                } else {
                    //When we see a transparent pixel, the next real pixel
                    // will need to be drawn with XY coordinates
                    row_has_transparency = 1;
                    last_pixel_transparent = 1;
                }
                color++;
            }
#endif
        } else {
            for (i = 0; i < w; i++ ) {
                if (LCD_DEPTH == 1)
                    *color = (*color & 0x8410) == 0x8410 ?  0 : 0xffff;
                LCD_DrawPixel(*color++);
            }
        }
        if((u16)w < img_w) {
            fseek(fh, 2 * (img_w - w), SEEK_CUR);
        }
        // for images with odd width: skip 2 bytes to reach a 4-byte-position (skip padding bytes, see http://en.wikipedia.org/wiki/File:BMPfileFormat.png
        if ((img_w % 2) == 1) fseek(fh, 2, SEEK_CUR);
    }
    LCD_DrawStop();
    fclose(fh);
}
#endif

void LCD_DrawImageFromFile(u16 x, u16 y, const char *file)
{
    LCD_DrawWindowedImageFromFile(x, y, file, -1, -1, 0, 0);
}

void LCD_DrawRLE(const u8 *data, int len, u32 color)
{
    while(len) {
        u32 c = (*data & 0x80) ? color : 0;
        for(int i = 0; i < (*data & 0x7f); i++) {
            LCD_DrawPixel(c);
        }
        data++;
        len--;
    }
}

#ifndef LCD_DrawUSBLogo
extern u8 usb_logo[];
void LCD_DrawUSBLogo(int lcd_width, int lcd_height)
{
    int width = (usb_logo[0] << 8) |  usb_logo[1];
    int height= (usb_logo[2] << 8) |  usb_logo[3];
    int size  = (usb_logo[4] << 8) |  usb_logo[5];
    int x = (lcd_width - width) / 2;
    int y = (lcd_height - height) / 2;
    LCD_DrawStart(x, y, x + width-1, y + height, DRAW_NWSE);
    LCD_DrawRLE(usb_logo+6, size, 0xffff);
    LCD_DrawStop();
}
#endif
