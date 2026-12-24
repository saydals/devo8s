# Devo8S 이미지 최적화 포맷 가이드

Devo8S(320×240 16비트 LCD)가 내부 플래시/파일시스템에 저장된 BMP 이미지를 읽을 때, **가장 연산 부담이 적은 포맷**은 **8비트 인덱드 팔레트 BMP(비압축)**입니다. 이 문서는 해당 포맷의 규격, 선택 근거, 그리고 새 이미지 추가 방법을 기록합니다.

---

## 1. 지원 포맷 요약

| 항목 | 규격 | 비고 |
|------|------|------|
| 확장자 | `.bmp` | `src/target.h`의 `IMG_EXT` |
| 비트 심도 | 1 / 4 / 8 비트 (팔레트) | 8비트가 연산량 최소 |
| 압축 | BI_RGB (0, 비압축) | RLE(BI_RLE8) 등 압축 형태는 비권장 |
| DIB 헤더 | BITMAPINFOHEADER (40 바이트) | OS/2 CORE 헤더는 지원 안 함 |
| 방향 | 하향(bottom-up) | 상향(top-down)도 디코더가 처리하나 하향 권장 |
| 팔레트 | 256 항목 × 4 바이트 (BGRX) | 항목마다 이미 RGB565 값이 저장됨 |
| 최대 가로 | 384 픽셀 | 디코더 버퍼 제한(`lcd_gfx.c`) |
| 최대 세로 | 240 픽셀 | LCD 화면 높이 |
| 출력 색상 | RGB565 (5-6-5) | LCD 내부 표현 형식 |

### 권장 포맷 (최적)
**8비트 인덱드 팔레트 + 비압축 BMP**

디코더(`src/screen/320x240x16/lcd_gfx.c`, `bmp_draw_generic()`)가 픽셀당 1바이트 인덱스를 팔레트 테이블에서 한 번 룩업해 RGB565 값을 얻으므로, 채널별 마스킹·시프트 연산이 필요 없는 가장 가벼운 경로입니다.

---

## 2. 왜 이 포맷인가 (선택 근거)

Devo8S 디코더는 BMP를 읽을 때 아래 세 단계로 변환합니다.

| 포맷 | 디코더 처리 | 연산량 |
|------|-----------|--------|
| 16/24/32비트 다이렉트 | 픽셀마다 R·G·B 채널 마스킹·시프트 → 5-6-5 스케일링 | **가장 많음** |
| 4비트 팔레트 | 1바이트에서 2픽셀 분리(니블 추출) → 팔레트 룩업 | 중간 |
| 1비트 팔레트 | 1바이트에서 8픽셀 분리(비트 추출) → 팔레트 룩업 | 중간 |
| **8비트 팔레트 (비압축)** | **1바이트 인덱스 → 팔레트 룩업 (RGB565 직접 사용)** | **최소** |

팔레트 테이블에 이미 최종 RGB565 값이 들어있으므로, 디코더는 색상 변환 연산 없이 메모리 참조 한 번으로 픽셀 색상을 결정합니다. 비압축 형식이므로 런길이 인코딩 디코딩 연산도 없습니다.

---

## 3. 새 이미지 추가 방법

### 전제 조건
- 변환 도구: ImageMagick `convert` (또는 동등한 이미지 처리 도구)
- 대상 디렉토리: `internal-storage/media/` 또는 `internal-storage/modelico/`

### 변환 명령 (단일 파일)

**중요**: 원본(16/24비트)에서 **한 번에** 변환하세요. 이미 8비트로 변환된 파일을 다시 변환하면 이중 양자화로 화질이 나빠집니다.

```bash
# 원본 이미지 → 8비트 팔레트 비압축 BMP (한 번에)
convert 입력파일.png -colors 256 -dither FloydSteinberg -type palette -compress none 출력파일.bmp
```

옵션 설명:
- `-colors 256`: 팔레트 색상 수를 256개로 제한 (8비트 인덱드)
- `-type palette`: 팔레트 모드 강제
- `-compress none`: 압축 미사용 (BI_RGB)

### 옵션별 사이즈 처리

| 용도 | 명령 옵션 | 설명 |
|------|-----------|------|
| 원본 크기 유지 | `-resize 원본Wx원본H` (생략 가능) | 입력 사이즈 그대로. 320×240 LCD 초과 시 경고 필요 |
| 모델 아이콘 (96×96) | `-resize 96x96` | 모델 선택 화면 아이콘 규격. 종횡비 유지 후 여백 채움 |

모델 아이콘 예시:

```bash
convert 원본.png -resize 96x96 -gravity center -extent 96x96 \
  -colors 256 -dither FloydSteinberg -type palette -compress none internal-storage/modelico/아이콘이름.bmp
```

### 디더링 옵션 (색상 품질 조절)

16비트(65536색)에서 8비트(256색)로 줄일 때 색상 손실을 완화하려면 디더링을 적용합니다.

| 디더링 방식 | 명령 옵션 | 특징 | 추천 용도 |
|------------|-----------|------|-----------|
| Floyd-Steinberg | `-dither FloydSteinberg` | 오차 확산, 계단 현상 완화 | 일반 이미지, 배경, 그라데이션 |
| Riemersma | `-dither Riemersma` | 오차 확산, parfois 더 부드러움 | 사진, 부드러운 그라데이션 |
| Ordered | `-dither Ordered` | 고정 패턴, 연산 최소 | UI 아이콘, 단순 도형 |
| 없음 | `+dither` | 색상 손실 그대로, 가장 깔끔한 평면색 | 플랫 UI, 로고, 아이콘 |

**기본값**: `FloydSteinberg` (ImageMagick `-colors` 기본 동작)

이미지 유형에 따라 다르게 적용하세요:

```bash
# 배경/사진 (그라데이션 많음) → Floyd-Steinberg 또는 Riemersma
convert 배경.png -colors 256 -dither Riemersma -type palette -compress none 배경.bmp

# UI 아이콘/로고 (평면색 많음) → 디더링 없음
convert 아이콘.png -colors 256 +dither -type palette -compress none 아이콘.bmp
```

변환 후 화면에서 직접 확인하고, 여전히 거칠다면 다른 디더링 방식을 시도하거나 해당 이미지만 16비트 다이렉트 BMP로 유지하는 것도 방법입니다.

### 변환 후 검증 항목

변환된 BMP가 다음 조건을 모두 만족하는지 확인합니다.

1. 비트 심도가 1, 4, 또는 8인지
2. 압축 방식이 0 (BI_RGB, 비압축)인지
3. 가로가 384 픽셀 이하인지
4. 팔레트 항목이 256개 이하인지

간단 검증 스크립트 예시 (Python):

```python
import struct, os

def check_bmp(path):
    with open(path, 'rb') as f:
        h = f.read(54)
    if h[0:2] != b'BM':
        return False, "Not BMP"
    bitcount = struct.unpack('<H', h[28:30])[0]
    compression = struct.unpack('<I', h[30:34])[0]
    width = struct.unpack('<i', h[18:22])[0]
    if bitcount not in (1, 4, 8):
        return False, f"bitcount {bitcount}"
    if compression != 0:
        return False, f"compression {compression}"
    if width > 384:
        return False, f"width {width} > 384"
    return True, "OK"
```

---

## 4. 기존 이미지 일괄 변환 예시

`internal-storage/` 내 모든 BMP를 한 번에 최적화:

```bash
for f in internal-storage/media/*.bmp internal-storage/modelico/*.bmp internal-storage/modelico/*.BMP; do
  [ -f "$f" ] || continue
  convert "$f" -colors 256 -type palette -compress none "$f.tmp"
  mv "$f.tmp" "$f"
done
```

변환 전/후 용량 비교 예시:
- `backgrnd.bmp`: 230,454 → 9,662 바이트
- `modelico/*.bmp`: 18,504 → 10,378 바이트 (개별)

---

## 5. 사용되지 않는 이미지 처리

화면에서 참조되지 않거나 디코더 제약(가로 384px 초과 등)으로 표시할 수 없는 이미지는 삭제 대상으로 검토합니다.

예: `media/modelmnu.bmp`는 512×62로 디코더 버퍼 제한을 초과하고, 펌웨어 어떤 코드에서도 참조되지 않으므로 삭제했습니다.

---

## 6. 참고: 소스 코드 참조 위치

| 파일 | 역할 |
|------|------|
| `src/target.h:50-54` | `IMG_EXT` 정의 (`.bmp`) |
| `src/screen/320x240x16/lcd_gfx.c:511-770` | BMP 디코더 (`bmp_draw_generic`) |
| `src/screen/320x240x16/lcd_gfx.c:399-443` | `LCD_DrawWindowedImageFromFile` |
| `src/pages/320x240x16/pages.h:47-49` | `MODELMENU_FILE`, `SPLASH_FILE` 등 이미지 경로 매크로 |

---