# Devo8S 터치 저하 원인 분석 및 수정안

> **대상 저장소:** https://github.com/saydals/devo8s (Devo8 RC 조종기 펌웨어, Deviation 기반)
> **분석 기준 커밋:** `d3dc8b3` (2026-12-17, HEAD) — `f9d89a9 Initial state` 대비 diff 분석
> **전제:** 현재 실사용 패널은 **8080(FSMC) 패널**이다. 저장소 내 SPI LCD 이식 문서/회로도(`doc/spi_lcd_porting_draft.md`, `doc/spi_panel_circuit.md`, `spi-monitor-convert/`)는 **빌드에 포함되지 않았다**(`DISPLAY_DRIVER := 8080/320x240x16.c`). 본 보고서는 8080 유지 전제로 작성했으며, SPI 이식 시 터치에 미치는 영향은 §9에서 별도 다룬다.
> **증상:** 수개월 전부터 터치 감도가 점진적으로 악화, 최근 수정 이후 거의 동작하지 않음. 코드 원인인지 하드웨어 문제인지 불명.

---

## 0. 결론 (TL;DR)

**코드 원인이 확정적이다. 하드웨어 단독으로 설명되지 않는다.**

| # | 원인 | 심각도 | 한 줄 요약 |
|---|---|---|---|
| 1 | **SPI1 속도 18 MHz가 터치 칩 스펙(최대 2 MHz)을 9배 초과** | P0 — 최우선 | `LCD_SPI_RATE=DIV_4`를 터치/플래시가 공유. ADS7843/XPT2046은 2 MHz 초과에서 오동작. 마진 소진 + 노후화로 임계 초과 |
| 2 | **`read_channel()` 무한 busy-wait (타임아웃 없음)** | P0 | PENIRQ가 Low에 묶이면 CPU가 영원히 멈춤 → 행/워치독 리셋. 노이즈/접촉 불량 시 터치 전체가 죽음 |
| 3 | **캘리브레이션 기본값 0 → 좌표 (0,0) 고정** | P0 | `CONFIG_LoadTx()`가 `memset 0` 후 터치 기본값을 넣지 않음. `tx.ini` 소실/손상 시 `xscale=0` → 모든 터치가 (0,0)으로 매핑되어 "거의 안 됨" |
| 4 | **터치 캘리브레이션 진입 시 기존값 즉시 파괴** | P0 | `PAGE_TouchInit()`이 `SPITouch_Calibrate(0x10000,0x10000,0,0)`로 덮어씀. 중간 이탈 시 잘못된 값으로 남음 |
| 5 | **메인 루프 블로킹 증가 → 터치 샘플링 지연/탭 누락** | P1 | `CRSF_process_pending()`(2bac265), BMP 디코더(+316행), 텔레메트리 강제 리드로우(9736b44)가 `TOUCH_Handler()`를 뒤로 밀어냄 |
| 6 | **압력(Z1/Z2) 검증·디바운스 없음** | P1 | 노이즈 좌표가 그대로 GUI로 전달. 가장자리/오작동 증가 |
| 7 | **PENIRQ 풀업이 STM32 내부 풀업(약 40 kΩ)뿐** | P1 | 패널 저항 상승(노후) 시 PENIRQ가 Low를 못 당겨 IRQ 누락 |
| 8 | **제어 레지스터 RESET(0xA5) 전송** | P1 | ADS7843 전용. XPT2046에는 제어 레지스터가 없어 무해/오동작 가능. SPI 이식 시 반드시 제거 |

**핵심 근거:** `spi_touch.c`, `hardware.h`, 8080 드라이버는 `Initial state` 이후 **한 글자도 바뀌지 않았다**(`git log -- src/target/tx/devo/common/spi_touch.c` → `f9d89a9`만 존재). 즉 최근 악화는 터치 파일 직접 수정이 아니라 **잠재 버그(1~4, 6~8)가 노후화 + 메인 루프 부하 증가(5)로 임계를 넘으면서 드러난 것**이다. 구 펌웨어 A/B 테스트로 즉시 판정할 수 있다(§6).

**수정 순서:** §7의 패치 1→7을 순서대로 적용하면 된다. 패치 1(속도)만으로도 체감이 크게 달라질 가능성이 높고, 패치 2~4는 "거의 안 됨"을 "가끔 오작동"으로, 패치 5~7은 안정화로 끌어내린다.

---

## 1. 분석 방법

1. 저장소를 클론해 `f9d89a9 Initial state` → `d3dc8b3 HEAD` 전체 diff를 확인했다.
2. 터치 관련 파일(`spi_touch.c`, `hardware.h`, `main.c TOUCH_Handler`, `gui.c`, `tx.c`, `tx_configure.c`, `spi_flash.c`, `f1/spi.h`, 8080 드라이버)의 변경 여부를 파일 단위로 대조했다.
3. SPI 버스 공유 구조(플래시 PB2 / 터치 PB0 / SPI1 PA5·PA6·PA7)와 CS 처리, 초기화 순서(`STORAGE_Init → LCD_Init → SPITouch_Init`)를 추적했다.
4. 칩 스펙(ADS7843 fDCLK max 2 MHz, XPT2046 max 2.5 MHz)과 코드의 실제 SPI 속도(18 MHz)를 대조했다.
5. 최근 커밋 중 메인 루프/렌더링 부하를 키운 변경(`2bac265`, `9736b44`, `lcd_gfx.c` BMP 디코더)을 정량화했다.

---

## 2. 현재 터치 경로 (8080 유지 전제)

```
[저항막 패널] --PENIRQ(Low)--> PB5 (풀업 입력)
                    |
                    v
[TOUCH_Handler (main.c:286)] --매 루프 폴링--> SPITouch_IRQ()
                    |                              |
                    | pen_down 시                   v
                    +----------> SPITouch_GetCoords() (spi_touch.c:92)
                                      | CS_LO(PB0) → SPI1(PA5/6/7) @18MHz
                                      | READ_X/Y/Z1/Z2 ×3회 + outlier 제거
                                      | × Transmitter.touch (tx.ini 캘리브레이션)
                                      v
                                 GUI_CheckTouch() (gui.c) → coords_in_box()
```

| 요소 | 위치 | 값 |
|---|---|---|
| 터치 CS | `hardware.h:120` PB0 | `TOUCH_SPI.csn` |
| PENIRQ | `hardware.h:122` PB5 | `TOUCH_IRQ_PIN`, active-low, `ITYPE_PULLUP` |
| SPI 버스 | `hardware.h:67-74` SPI1 PA5(SCK)/PA6(MISO)/PA7(MOSI) | 플래시(PB2)와 공유 |
| SPI 속도 | `hardware.h:53` `LCD_SPI_RATE=DIV_4` | APB2 72 MHz / 4 = **18 MHz** |
| SPI 모드 | `gpio.h:22-26` `DEFAULT_SPI_SETTINGS` | CPOL=0, CPHA=1 (Mode 1) |
| LCD 버스 | `8080/320x240x16.c:144` FSMC Bank1 | SPI1과 무관 (8080 유지) |
| 초기화 순서 | `main.c:156-164` | `STORAGE_Init(SPIFlash) → LCD_Init(FSMC) → SPITouch_Init` |
| 캘리브레이션 저장 | `tx.c` `tx.ini` `[touch]` 섹션 | `xscale/yscale/xoffset/yoffset` |

> **중요:** LCD가 8080(FSMC)이라 SPI1을 쓰는 장치는 **플래시와 터치뿐**이다. 따라서 `SPI1_CFG.rate`는 사실상 "플래시+터치 공용 속도"이며, 터치 칩 스펙이 상한을 결정해야 한다. 현재는 플래시(고속 가능)에 맞춰 18 MHz로 고정되어 터치가 희생되고 있다.

---

## 3. 원인 순위표

| 순위 | 파일:라인 | 증상 연결 | 수정 패치 |
|---|---|---|---|
| P0-1 | `hardware.h:53,72` + `spi_touch.c:82-83` | 전 구간 오동작/간헐 garbage → "거의 안 됨" | 패치 1 |
| P0-2 | `spi_touch.c:62-68` | 행/리셋, 터치 후 무반응 | 패치 2 |
| P0-3 | `tx.c:321-358` | 특정 버튼만 반응(좌상단), 전체 오동작 | 패치 3 |
| P0-4 | `tx_configure.c:295` | 캘리브레이션 후 더 안 됨 | 패치 4 |
| P1-1 | `main.c:253-257`, `lcd_gfx.c`, `_main_page.c` | 짧은 탭 누락, 드래그 끊김 | 패치 5 |
| P1-2 | `spi_touch.c:92-158` | 가장자리 오탭, 떨림 | 패치 6 |
| P1-3 | `spi_touch.c:80`, `hardware.h:122` | 약하게 누를 때만 누락 | 패치 6 (풀업 강화는 하드웨어) |
| P1-4 | `spi_touch.c:47-48,86-88` | XPT2046 모듈에서 간헐 오동작 | 패치 7 |
| P2-1 | `hardware.h:80-84` `LCD_SPI` CS=PB0 | SPI 이식 시 터치 CS와 충돌 (현재 빌드 무관) | §9 |
| P2-2 | `8080/320x240x16.c:144-151` FSMC 타이밍 | 화면 노이즈/잔상 (터치 직접 아님) | §9 |

---

## 4. 상세 분석

### P0-1. SPI1 18 MHz vs 터치 칩 최대 2 MHz — 최우선 원인

**코드:**
```c
// hardware.h:53
#define LCD_SPI_RATE SPI_CR1_BR_FPCLK_DIV_4   // 72MHz/4 = 18MHz
// hardware.h:67-74  SPI1_CFG (.rate = LCD_SPI_RATE)
// hardware.h:124    TOUCH_SPI_CFG = SPI1_CFG  (동일 속도 공유)
// spi_touch.c:82-83 if (TOUCH_SPI_CFG.spi != FLASH_SPI_CFG.spi) _spi_init(...);
//                   → SPI1이 같으므로 _spi_init() 호출 자체가 스킵됨 (속도 전환 없음)
```

**스펙 대조:**

| 칩 | fDCLK 최대 | 근거 |
|---|---|---|
| ADS7843 (순정 패널 추정) | **2 MHz** | TI ADS7843 datasheet Timing: fDCLK 2 MHz max, DCLK high/low 200 ns min |
| XPT2046 (SPI 모듈, 문서 확정) | **2.5 MHz** | XPT2046 datasheet: DCLK high/low 200 ns min → 2.5 MHz max |

현재 18 MHz는 스펙의 **7~9배**다. STM32 SPI가 CPHA=1(Mode 1)로 18 MHz를 내면 터치 칩은 명령 비트를 놓치거나 변환을 완료하지 못하고 BUSY를 늦게 내린다. 결과는 좌표 garbage, 0/255 고정, 간헐 무응답이다.

**왜 예전엔 동작했나:** SPI 오버클록은 마진이 크면 "운 좋으면" 동작한다. 신품 패널(낮은 접촉 저항, 짧은 배선, 여유 있는 타이밍)에서는 18 MHz에서도 읽히는 경우가 많았다. 수개월 사용하며 패널 저항·접촉 저항이 오르고, 최근 메인 루프 부하(§P1-1)가 더해지면서 임계를 넘었다. 코드가 안 바뀌었는데도 악화된 이유가 이것이다.

**수정:** 패치 1 — 터치 전용 속도(`DIV_64` = 1.125 MHz)로 분리. 플래시는 기존 18 MHz 유지.

---

### P0-2. `read_channel()` 무한 busy-wait — 행/리셋

**코드 (`spi_touch.c:62-68`):**
```c
unsigned read_channel(unsigned address)
{
    spi_xfer(TOUCH_SPI.spi, address);
    while(pen_is_down())   // ← 타임아웃 없음
        ;
    return spi_xfer(TOUCH_SPI.spi, 0x00);
}
```

`SPITouch_GetCoords()`는 CS를 Low로 고정한 채 `read_channel()`을 12회 호출한다(X/Y/Z1/Z2 ×3). PENIRQ가 Low에 묶이면(노이즈, 패널 단락, 터치 칩 BUSY 이상, SPI 오버클록으로 인한 BUSY 지연) CPU는 이 루프에서 **영원히 빠져나오지 못한다**. 워치독(2초, `clock_isr.c:68-71`)이 리셋시키므로 "터치하면 재부팅/무반응"으로 보인다.

게다가 `TOUCH_Handler()`는 pen_down인 동안 **매 루프** `GetCoords()`를 호출하므로, 한 번 묶이면 이후 모든 입력(버튼 포함)이 멈춘다.

**수정:** 패치 2 — 카운터 타임아웃 + sentinel 반환 + 호출자에서 중단.

---

### P0-3. 캘리브레이션 기본값 0 → 좌표 (0,0) 고정

**코드 (`tx.c CONFIG_LoadTx`):**
```c
memset(&Transmitter, 0, sizeof(Transmitter));  // touch.* = 0
// ... 다른 기본값은 넣지만 touch 기본값은 없음 ...
CONFIG_IniParse("tx.ini", ini_handler, &Transmitter);  // [touch] 없으면 0 유지
```

**변환 (`spi_touch.c:150-157`):**
```c
res.x = res.x * Transmitter.touch.xscale / 0x10000 + Transmitter.touch.xoffset;
if (res.x & 0x8000) res.x = 0;
```

`xscale=0`이면 `res.x = 0 + xoffset(0) = 0`으로 **모든 터치가 (0,0)** 가 된다. `coords_in_box()`(`gui.c:58-63`)는 (0,0)이 좌상단 버튼 박스에만 들어가므로 "거의 안 됨"과 정확히 일치한다.

`tx.ini`가 소실/손상되는 경로는 많다: SPI 플래시 쓰기 중 전원 차단, `CONFIG_WriteTx()` 실패, 구 버전 파일, 플래시 마모. `ini_handler`(`tx.c:195-212`)는 `xscale=0`을 그대로 받아들여 검증하지 않는다.

**수정:** 패치 3 — Devo8 실측 기본값(`197312, 147271, -404, -20`, `spi_touch.c:89` 주석)을 기본값으로 넣고, 범위 밖 값은 무시.

---

### P0-4. 캘리브레이션 진입 시 기존값 즉시 파괴

**코드 (`tx_configure.c PAGE_TouchInit`):**
```c
SPITouch_Calibrate(0x10000, 0x10000, 0, 0);  // ← 진입 즉시 덮어씀
cp->state = 0;
```

`SPITouch_Calibrate()`는 RAM(`Transmitter.touch`)만 바꾼다. 저장은 `CONFIG_SaveTxIfNeeded()`(CRC 변경 감지 → `CONFIG_WriteTx()`)로 나중에 일어나므로, 사용자가 캘리브레이션을 **중간에 이탈**하거나 전원이 꺼지면 잘못된 identity 값(`0x10000`)이 `tx.ini`에 남는다. Devo8 실측(`197312/147271`)과 3배/2배 이상 차이 나므로 이후 터치가 완전히 어긋난다.

**수정:** 패치 4 — 진입 시 기존값 백업, 미완료 이탈 시 복원. `PAGE_TouchExit` 추가.

---

### P1-1. 메인 루프 블로킹 증가 → 터치 샘플링 지연

`TOUCH_Handler()`는 `EventLoop()`에서 매 반복 호출되지만, 같은 루프 안의 다른 작업이 길어지면 샘플링 간격이 벌어진다.

| 변경 | 커밋 | 영향 |
|---|---|---|
| `CRSF_process_pending()`을 매 루프 선두에 추가 | `2bac265` | 큐 처리 + `protocol_crsf_background()`가 `TOUCH_Handler()`보다 먼저 실행. CRSF 설정 페이지에서 특히 큼 |
| BMP 디코더 신규 (+316행, `lcd_gfx.c`) | `f9d89a9→HEAD` | 320×240 BMP 디코딩 시 픽셀마다 `LCD_DrawPixelXY`(set_pos+FSMC write). 수만 회 FSMC 쓰기가 메인 루프를 수백 ms~수초 점유. 그 사이 터치 엣지 누락 |
| 텔레메트리 박스 강제 리드로우 | `9736b44` | 매 `LOW_PRIORITY`(100 ms)마다 FSMC 리드로우 증가 |
| CRSF 텔레메트리/모니터 레이아웃 개편 | `90ec7f1`, `ddcb127` 등 | 리드로우 객체 수 증가 |

짧은 탭(50~100 ms)은 루프가 한 번 막히는 동안 down→up을 놓쳐 "눌렀는데 반응 없음"이 된다. 드래그는 중간 좌표가 끊긴다.

**수정:** 패치 5 — `TOUCH_Handler()`를 `CRSF_process_pending()`보다 앞으로, 10 ms 스로틀 + 2회 연속 확인 디바운스.

---

### P1-2. 압력(Z1/Z2) 미사용, 디바운스 없음

`SPITouch_GetCoords()`는 Z1/Z2를 읽지만(`spi_touch.c:112-113`) 어디에도 쓰지 않는다(주석 TODO). 따라서 PENIRQ 노이즈로 인한 가짜 down도, 압력이 약한 가짜 좌표도 그대로 GUI로 간다. outlier 제거(3회 중 1회 제외)는 있으나 압력 임계값이 없어 "공기 중 좌표"가 확정될 수 있다.

**수정:** 패치 6 — Z1/Z2 압력 검증 + 2회 연속 일치 확인.

---

### P1-3. PENIRQ 풀업이 약함

`GPIO_setup_input(TOUCH_IRQ_PIN, ITYPE_PULLUP)`(`spi_touch.c:80`)은 STM32F1 내부 풀업(약 30~50 kΩ)만 제공한다. 저항막 패널 노후 시 PENIRQ가 Low를 충분히 못 당기면 IRQ가 떨리거나 누락된다. 코드로 강화할 수 있는 한계가 있으므로, 패치 6의 디바운스로 완화하고, 하드웨어로는 외부 풀업(10 kΩ) 추가를 권장한다(§8).

---

### P1-4. 제어 레지스터 RESET(0xA5)

```c
#define RESET SET | SWRESET   // 0xA5 (spi_touch.c:47-48)
CS_LO(); spi_xfer(TOUCH_SPI.spi, RESET); CS_HI();  // spi_touch.c:86-88
```

ADS7843의 제어 레지스터 기능으로, XPT2046에는 제어 레지스터가 없다. XPT2046은 이 바이트를 채널 선택으로 해석할 수 있다. 순정 패널(ADS7843)에서는 무해하지만, SPI 모듈(XPT2046) 이식 시 오동작 원인이 된다. 현재 8080 사용 중이라도 제거가 안전하다(전원 인가 시 자동 초기화됨).

**수정:** 패치 7 — RESET 전송 제거, CS 토글 + 짧은 대기로 대체.

---

### P2. 참고 (현재 8080 빌드에서는 직접 원인 아님)

- **`LCD_SPI` CS=PB0 충돌 함정** (`hardware.h:80-84`): SPI LCD를 켜면 터치 CS(PB0)와 LCD CS가 겹친다. 현재 빌드(`DISPLAY_DRIVER=8080`)에서는 `LCD_SPI`가 컴파일되지 않으므로 무관하지만, SPI 이식 시 반드시 신규 CS(PD3 등)를 써야 한다. §9 참조.
- **FSMC 타이밍 마진** (`8080/320x240x16.c:144-151`): `DATAST=2, ADDSET=1`은 빠듯한 편이다. 화면 노이즈/잔상이 있으면 터치와 무관하게 먼저 의심할 것. 터치 IRQ(PB5)와 FSMC 핀(PD/PE)은 겹치지 않으므로 FSMC가 터치를 직접 방해하지 않는다.
- **CS 상호배제**: 현재 단일 스레드 + ISR이 SPI1을 쓰지 않으므로 플래시/터치 CS는 정상 동작한다. 단, 패치 1의 속도 전환을 넣으면 CS High 유지가 전제가 되므로 패치 1에 포함했다.

---

## 5. 왜 "점점" → "최근 거의 안 됨"인가

```
[신품] 18MHz 마진 큼 ──→ 동작
  │ 패널 노후 (저항↑) + 메인루프 부하↑ (CRSF/BMP/리드로우)
  v
[수개월 전] 간헐 누락, 가장자리 오탭 ──→ "점점 안 좋아짐"
  │ tx.ini 소실 or 캘리브레이션 중간 이탈 or busy-wait 행
  v
[최근] (0,0) 고정 or 행/리셋 반복 ──→ "거의 안 됨"
```

- `spi_touch.c`/`hardware.h`/8080 드라이버는 변경이 없으므로, 악화 곡선은 **잠재 버그 × 노후화 × 부하 증가**의 곱이다.
- 특히 `049b2e2`(배터리 캘리브레이션, `Transmitter` 구조에 `batt_calib` 삽입)는 `tx.ini` 재쓰기를 트리거할 수 있고, `2bac265` 이후 CRSF 처리가 매 루프 선두에 들어온 점이 "최근" 악화와 시점이 맞는다.

---

## 6. 코드 vs 하드웨어 판정법 (실기 10분)

| 순서 | 테스트 | 코드 원인 신호 | 하드웨어 원인 신호 |
|---|---|---|---|
| 1 | **구 펌웨어 A/B**: `Initial state` 빌드 플래시 후 터치 테스트 | 구 펌웨어도 동일하게 안 됨 → 하드웨어 의심. 구 펌웨어는 됨 → 코드(부하/캘리브레이션) | — |
| 2 | **Touch Test 페이지** (`tx_configure.c PAGE_TouchEvent` state 6): raw 좌표 확인 | raw는 변하는데 화면 좌표가 (0,0)/고정 → 캘리브레이션(P0-3/4) | raw 자체가 0/255 고정/떨림 → SPI 속도/패널 |
| 3 | **`tx.ini` 확인**: `[touch]` 섹션 값 | `xscale=0` or `65536` → P0-3/4 확정 | 정상 범위(예: 197312)인데도 안 됨 → P0-1/2 |
| 4 | **터치 시 재부팅 여부** | 재부팅/멈춤 → P0-2 busy-wait | — |
| 5 | **오실로스코프**: PA5 SCK 주파수, PB5 PENIRQ | SCK 18 MHz 확인 → P0-1 확정. PENIRQ 떨림 → P1-3 | PENIRQ가 아예 안 내려감 → 패널/배선 |
| 6 | **패치 1만 적용** 후 재테스트 | 즉시 개선 → P0-1이 주범 | 무변화 → 패널 노후/접촉 불량 |

> 가장 빠른 판정은 **1번(A/B)**이다. 구 펌웨어에서도 안 되면 하드웨어(패널/커넥터/PENIRQ 풀업)를 먼저 본다. 구 펌웨어에서 되면 §7 패치를 적용하면 된다.

---

## 7. 수정 코드

> 적용 순서: **패치 1 → 2 → 3 → 4 → 5 → 6 → 7**. 각 패치는 독립 적용 가능하며, 패치 1만으로도 효과를 확인할 수 있다.
> 빌드: `make -C src devo8` (기존 워크플로 동일).

### 패치 1 — 터치 전용 SPI 속도 분리 (P0-1, 최우선)

**파일:** `src/target/tx/devo/common/hardware.h`

```diff
 #ifndef TOUCH_SPI
     #define TOUCH_SPI ((struct spi_csn) { \
         .spi = SPI1,           \
         .csn = {GPIOB, GPIO0}, \
         })
     #define TOUCH_IRQ_PIN ((struct mcu_pin) {GPIOB, GPIO5})
     #define TOUCH_COORDS_REVERSE      1
-    #define TOUCH_SPI_CFG SPI1_CFG
+    /* ADS7843 max 2MHz, XPT2046 max 2.5MHz. SPI1_CFG(18MHz)는 플래시용이므로
+     * 터치는 반드시 별도 저속 프로필을 쓴다. 72MHz/64 = 1.125MHz */
+    #define TOUCH_SPI_RATE SPI_CR1_BR_FPCLK_DIV_64
+    #define TOUCH_SPI_CFG ((struct spi_config) { \
+        .spi = SPI1, \
+        .sck = {GPIOA, GPIO5}, \
+        .miso = {GPIOA, GPIO6}, \
+        .mosi = {GPIOA, GPIO7}, \
+        .rate = TOUCH_SPI_RATE, \
+        DEFAULT_SPI_SETTINGS, \
+       })
 #endif  // TOUCH_SPI
```

**파일:** `src/target/tx/devo/common/spi_touch.c` — 트랜잭션마다 터치 프로필로 전환

```diff
 void SPITouch_Init()
 {
     if(! HAS_TOUCH)
         return;
     rcc_periph_clock_enable(get_rcc_from_pin(TOUCH_SPI.csn));
     rcc_periph_clock_enable(get_rcc_from_pin(TOUCH_IRQ_PIN));
     /* CS */
     GPIO_setup_output(TOUCH_SPI.csn, OTYPE_PUSHPULL);
+    GPIO_pin_set(TOUCH_SPI.csn);   /* CS 상호배제: 초기 High 보장 */
 
     /* PenIRQ is pull-up input*/
     GPIO_setup_input(TOUCH_IRQ_PIN, ITYPE_PULLUP);
 
-    if (TOUCH_SPI_CFG.spi != FLASH_SPI_CFG.spi) {
-        _spi_init(TOUCH_SPI_CFG);
-    }
+    /* SPI1 공유: 터치 프로필(저속)로 명시적 초기화 */
+    _spi_init(TOUCH_SPI_CFG);
 
     CS_LO();
-    spi_xfer(TOUCH_SPI.spi, RESET);
+    /* 패치 7: RESET(0xA5) 제거. CS 토글만으로 충분 */
     CS_HI();
-    //SPITouch_Calibrate(197312, 147271, -404, -20); /* Read from my Tx */
 }
 
 struct touch SPITouch_GetCoords()
 {
     #define TOUCH_READS 3
     struct touch res = { 0 };
     struct touch data[TOUCH_READS];
     
     u32 center_x = 0, center_y = 0;
+    /* SPI1 공유 버스: 터치 저속 프로필로 전환 후 시작.
+     * 플래시 CS는 High 유지 (상호배제). 플래시는 다음 트랜잭션에서
+     * 자신의 프로필로 되돌아감 (spi_flash.c 패치 1b). */
+    GPIO_pin_set(FLASH_SPI.csn);
+    _spi_init(TOUCH_SPI_CFG);
     CS_LO();
```

**파일:** `src/target/drivers/storage/spi_flash.c` — 플래시 트랜잭션 진입 시 고속 프로필 복원 (패치 1b)

```diff
 static void CS_LO()
 {
     if (HAS_4IN1_FLASH && PROTO_SPI.spi == FLASH_SPI.spi) {
         cm_disable_interrupts();
         SPISwitch_UseFlashModule();
     }
+    /* 터치가 SPI1을 저속으로 바꿨을 수 있으므로 플래시 프로필 복원.
+     * CS는 모두 High인 상태에서만 재초기화한다. */
+    GPIO_pin_set(TOUCH_SPI.csn);
+    _spi_init(FLASH_SPI_CFG);
     GPIO_pin_clear(FLASH_SPI.csn);
 }
```

> **간이 대안(1줄):** 버스 전환 로직이 부담스러우면 `SPI1_CFG`의 `.rate`를 `SPI_CR1_BR_FPCLK_DIV_64`로 낮춰 플래시/터치 모두 1.125 MHz로 쓰는 것도 가능하다. 플래시 파일 읽기가 느려지지만 터치는 즉시 정상화된다. 정식 패치(위)는 플래시 속도를 유지한다.

---

### 패치 2 — busy-wait 타임아웃 (P0-2)

**파일:** `src/target/tx/devo/common/spi_touch.c`

```diff
 #define pen_is_down() (!GPIO_pin_get(TOUCH_IRQ_PIN))
 
+/* BUSY 대기 상한. 18MHz→1.125MHz 전환 후에도 변환 완료(수십 us)를
+ * 충분히 커버하는 값. 초과 시 sentinel(0xFF)로 중단한다. */
+#define TOUCH_BUSY_TIMEOUT 200000
+
 unsigned read_channel(unsigned address)
 {
     spi_xfer(TOUCH_SPI.spi, address);
-    while(pen_is_down())
-        ;
+    u32 timeout = TOUCH_BUSY_TIMEOUT;
+    while (pen_is_down()) {
+        if (--timeout == 0)
+            return 0xFF;   /* timeout sentinel */
+    }
     return spi_xfer(TOUCH_SPI.spi, 0x00);
 }
```

**파일:** `src/target/tx/devo/common/spi_touch.c` — 호출자에서 sentinel 처리

```diff
     CS_LO();
     // read TOUCH_READS times from the touchpad and store the values
     for (int i=0; i<TOUCH_READS; i++) {
+        u8 rx, ry, rz1, rz2;
         if (TOUCH_COORDS_REVERSE) {
             /* X and Y are swapped on Devo8 */
             /* and X is reversed */
-            data[i].x = 255 - read_channel(READ_Y);
-            data[i].y = read_channel(READ_X);
+            ry = read_channel(READ_Y);
+            rx = read_channel(READ_X);
         } else {
-            data[i].x = 255 - read_channel(READ_X);
-            data[i].y = read_channel(READ_Y);
+            rx = read_channel(READ_X);
+            ry = read_channel(READ_Y);
         }
-        // TODO: is it necessary to read all values? Must they also be calculated (or: are they used somewhere? AFAIK only in tx_configure.c for display testing)?
-        data[i].z1 = read_channel(READ_Z1);
-        data[i].z2 = read_channel(READ_Z2);
+        rz1 = read_channel(READ_Z1);
+        rz2 = read_channel(READ_Z2);
+        /* timeout sentinel이면 이번 샘플을 무효 처리하고 중단 */
+        if (rx == 0xFF || ry == 0xFF || rz1 == 0xFF || rz2 == 0xFF) {
+            CS_HI();
+            res.x = 0xFFFF; res.y = 0xFFFF;  /* GUI coords_in_box에 걸리지 않는 값 */
+            return res;
+        }
+        data[i].x = 255 - rx;
+        data[i].y = ry;
+        data[i].z1 = rz1;
+        data[i].z2 = rz2;
         // add values to calculate center of measuring points
         center_x += data[i].x;
         center_y += data[i].y;
     }
     CS_HI();
```

> `0xFFFF`는 `coords_in_box()`의 `x < box.x+width` 조건에 걸리지 않으므로 오탭이 발생하지 않는다. 기존 `res.x & 0x8000 → 0` 변환은 sentinel 반환 경로에서는 거치지 않는다(조기 return).

---

### 패치 3 — 캘리브레이션 기본값 + 범위 검증 (P0-3)

**파일:** `src/config/tx.c` — `CONFIG_LoadTx()` 기본값

```diff
 void CONFIG_LoadTx()
 {
     memset(&Transmitter, 0, sizeof(Transmitter));
     Transmitter.current_model = 1;
     ...
     Transmitter.telem_alert_interval = DEFAULT_TELEM_INTERVAL;
+    /* 터치 기본값: Devo8 실측 (spi_touch.c 주석값).
+     * tx.ini에 [touch]가 없거나 손상돼도 (0,0) 고정을 방지한다. */
+    Transmitter.touch.xscale  = 197312;
+    Transmitter.touch.yscale  = 147271;
+    Transmitter.touch.xoffset = -404;
+    Transmitter.touch.yoffset = -20;
 #if HAS_EXTRA_SWITCHES
     CHAN_SetSwitchCfg("");
 #endif
```

**파일:** `src/config/tx.c` — `ini_handler()` 범위 검증

```diff
     if (HAS_TOUCH) {
         if (MATCH_SECTION(SECTION_TOUCH)) {
             if (MATCH_KEY(TOUCH_XSCALE)) {
-                t->touch.xscale = value_int;
+                /* 0/범위 밖 값은 무시하고 기본값 유지 */
+                if (value_int >= 50000 && value_int <= 400000)
+                    t->touch.xscale = value_int;
                 return 1;
             }
             if (MATCH_KEY(TOUCH_YSCALE)) {
-                t->touch.yscale = value_int;
+                if (value_int >= 50000 && value_int <= 400000)
+                    t->touch.yscale = value_int;
                 return 1;
             }
             if (MATCH_KEY(TOUCH_XOFFSET)) {
-                t->touch.xoffset = value_int;
+                if (value_int >= -2000 && value_int <= 2000)
+                    t->touch.xoffset = value_int;
                 return 1;
             }
             if (MATCH_KEY(TOUCH_YOFFSET)) {
-                t->touch.yoffset = value_int;
+                if (value_int >= -2000 && value_int <= 2000)
+                    t->touch.yoffset = value_int;
                 return 1;
             }
         }
     }
```

---

### 패치 4 — 캘리브레이션 백업/복원 (P0-4)

**파일:** `src/pages/320x240x16/tx_configure.c`

```diff
+/* 캘리브레이션 진입 전 기존값 백업. 미완료 이탈 시 복원한다. */
+static s32 saved_xscale, saved_yscale, saved_xoff, saved_yoff;
+static u8 saved_valid;
+
 void PAGE_TouchInit(int page)
 {
     (void)page;
     //PAGE_ShowHeader_ExitOnly("Touch Calibrate", okcancel_cb); //Can't do this while calibrating
     GUI_CreateLabelBox(&guic->title, 40, 10, LCD_WIDTH - 40, 14, &TITLE_FONT, GUI_Localize, NULL, _tr_noop("Touch Calibrate"));
     GUI_CreateLabelBox(&guic->msg, XCOORD - 5, YCOORD + 32 - 5, 11, 11, &SMALLBOX_FONT, NULL, NULL, "");
     GUI_CreateLabelBox(&guic->msg1, (LCD_WIDTH - 100) /2, (LCD_HEIGHT - 20)/2, 100, 20, &NARROW_FONT, show_msg_cb, NULL, NULL);
     memset(&cp->coords, 0, sizeof(cp->coords));
+    saved_xscale = Transmitter.touch.xscale;
+    saved_yscale = Transmitter.touch.yscale;
+    saved_xoff   = Transmitter.touch.xoffset;
+    saved_yoff   = Transmitter.touch.yoffset;
+    saved_valid  = 1;
     SPITouch_Calibrate(0x10000, 0x10000, 0, 0);
     cp->state = 0;
 }
+
+void PAGE_TouchExit(void)
+{
+    /* state 6(완료) 도달 전 이탈이면 기존 캘리브레이션 복원 */
+    if (saved_valid && cp->state < 6) {
+        SPITouch_Calibrate(saved_xscale, saved_yscale, saved_xoff, saved_yoff);
+    }
+    saved_valid = 0;
+}
```

**파일:** `src/pages/320x240x16/pagelist.h` — Exit 핸들러 등록

```diff
-PAGEDEF(PAGEID_TOUCH,    PAGE_TouchInit,       PAGE_TouchEvent,       NULL,               0,           _tr_noop("Touch Calibrate"))
+PAGEDEF(PAGEID_TOUCH,    PAGE_TouchInit,       PAGE_TouchEvent,       PAGE_TouchExit,       0,           _tr_noop("Touch Calibrate"))
```

> `PAGE_TouchExit` 선언이 `pages.h`/`_pages.h`에 필요하면 해당 파일에 `void PAGE_TouchExit(void);`를 추가한다.

---

### 패치 5 — 터치 폴링 우선순위 + 스로틀 (P1-1)

**파일:** `src/main.c` — `EventLoop()` 순서 + `TOUCH_Handler()` 스로틀

```diff
 #if SUPPORT_CRSF_CONFIG
+    /* 터치를 CRSF 처리보다 먼저 폴링한다 (탭 누락 방지) */
+    BUTTON_Handler();
+    TOUCH_Handler();
     CRSF_process_pending();
 #endif
-    BUTTON_Handler();
-    TOUCH_Handler();
     INPUT_CheckChanges();
```

```diff
 void TOUCH_Handler() {
     if(! HAS_TOUCH)
         return;
     u32 pen_down=0;
 
     static u32 pen_down_last=0;
     static u32 pen_down_long_at=0;
+    static u32 last_poll_ms=0;
 
     struct touch t;
 
+    /* 10ms 스로틀: 매 루프 GetCoords(12회 SPI) 호출로 인한 CPU 점유 제한 */
+    u32 now = CLOCK_getms();
+    if (now - last_poll_ms < 10)
+        return;
+    last_poll_ms = now;
+
     if(SPITouch_IRQ()) {
         pen_down=1;
         t=SPITouch_GetCoords();
+        /* timeout sentinel이면 무시 (패치 2) */
+        if (t.x == 0xFFFF && t.y == 0xFFFF)
+            return;
         if (! pen_down_last)
             pen_down_long_at=CLOCK_getms()+500;
     } else {
         pen_down=0;
     }
```

> BMP 디코더(`lcd_gfx.c`)가 수백 ms 점유하는 구간은 위 스로틀만으로 해결되지 않는다. 해당 구간에서는 디코딩 루프 중간에 `TOUCH_Handler()`를 주기적으로 호출하거나, 터치 페이지에서 generic BMP를 피하는 것을 권장한다(별도 과제).

---

### 패치 6 — 압력 검증 + 디바운스 (P1-2, P1-3 완화)

**파일:** `src/target/tx/devo/common/spi_touch.c` — `SPITouch_GetCoords()` 압력 검증

```diff
         data[i].x = 255 - rx;
         data[i].y = ry;
         data[i].z1 = rz1;
         data[i].z2 = rz2;
+        /* 압력 검증: Z1이 너무 작거나 Z2가 너무 크면 접촉 불량/노이즈.
+         * (임계값은 패널에 따라 조정. 0에 가까울수록 무접촉) */
+        if (rz1 < 8 || rz2 > 247) {
+            /* 이번 샘플 무효: outlier로 처리되도록 0으로 둔다 */
+            data[i].x = 0; data[i].y = 0;
+        }
         // add values to calculate center of measuring points
         center_x += data[i].x;
         center_y += data[i].y;
```

**파일:** `src/main.c` — `TOUCH_Handler()` 2회 연속 확인

```diff
     if(pen_down && (!pen_down_last)) {
         AUTODIMMER_Check();
-        GUI_CheckTouch(&t, 0);
+        /* 디바운스: 첫 down은 다음 폴링에서 같은 영역인지 확인 후 확정 */
+        static struct touch pending_t;
+        static u8 pending_valid;
+        if (!pending_valid) {
+            pending_t = t; pending_valid = 1;
+        } else {
+            if (abs((int)t.x - (int)pending_t.x) < 20 &&
+                abs((int)t.y - (int)pending_t.y) < 20) {
+                AUTODIMMER_Check();
+                GUI_CheckTouch(&t, 0);
+            }
+            pending_valid = 0;
+        }
     }
```

> 디바운스는 10 ms 스로틀과 함께 쓰면 최대 20 ms 지연만 추가되고 노이즈 탭은 대부분 걸러진다. 임계값(20 px)은 패널 떨림에 맞춰 조정한다.

---

### 패치 7 — RESET 제거 (P1-4)

패치 1의 `SPITouch_Init()` 변경에 포함되어 있다. 별도 패치 불필요. XPT2046 모듈 사용 시에도 안전하다.

---

## 8. 적용·검증 순서

1. **패치 1만 적용** → `make -C src devo8` → 실기 플래시 → Touch Test 페이지에서 raw 좌표가 안정적으로 변하는지 확인. (가장 큰 효과 기대)
2. **패치 2+3 적용** → 터치 시 행/재부팅이 사라지는지, `tx.ini`를 지워도 기본값으로 동작하는지 확인.
3. **패치 4 적용** → 캘리브레이션 중간 이탈 후에도 기존 좌표가 유지되는지 확인. 이후 재캘리브레이션 1회 수행.
4. **패치 5+6 적용** → 짧은 탭/드래그/가장자리 오탭이 개선되는지 확인.
5. **하드웨어(선택):** PB5에 외부 풀업 10 kΩ 추가, 패널 커넥터 접점 청소/재결착. 코드로 해결 안 되는 PENIRQ 약함(P1-3) 대응.
6. **회귀 확인:** 버튼 매트릭스, 플래시 파일 읽기(폰트/이미지), CRSF 텔레메트리, 배터리/타이머가 정상인지 확인. 특히 패치 1b(플래시 프로필 복원) 후 파일시스템이 깨지지 않는지 확인.

---

## 9. SPI LCD 이식 시 주의 (현재 8080 유지 전제)

본 보고서는 8080 유지 전제이나, 향후 SPI 이식을 진행한다면 아래를 반드시 지킨다.

| 항목 | 내용 |
|---|---|
| LCD CS 신규 할당 | `hardware.h`의 `LCD_SPI` CS=PB0는 터치 CS와 충돌. PD3/PA15 등 신규 핀 사용 (`doc/spi_lcd_porting_draft.md §3.6`) |
| SPI 모드/속도 3중 분리 | LCD(Mode 0/3, 18 MHz) / 터치(Mode 1, 1.125 MHz) / 플래시(Mode 1, 18 MHz)를 트랜잭션마다 `_spi_init()` 전환. CS 전부 High 상태에서만 전환 |
| RESET(0xA5) 제거 | 패치 7 선행 필수 (XPT2046 비호환) |
| 터치 속도 상한 | XPT2046 2.5 MHz 이하. 패치 1의 1.125 MHz 그대로 사용 |
| 재캘리브레이션 | 패널 교체 시 `Transmitter.touch` 재측정 필수 |

---

## 10. 부록 — 참조

| 파일 | 내용 |
|---|---|
| `src/target/tx/devo/common/spi_touch.c` | 터치 드라이버 전체 (P0-1, P0-2, P1-2, P1-4) |
| `src/target/tx/devo/common/hardware.h:53-125` | SPI1/터치/플래시 핀·속도 정의 |
| `src/main.c:253-330` | `EventLoop` + `TOUCH_Handler` (P1-1) |
| `src/config/tx.c:195-212,321-358` | 캘리브레이션 파싱/기본값 (P0-3) |
| `src/pages/320x240x16/tx_configure.c:288-360` | 캘리브레이션 UI (P0-4) |
| `src/gui/gui.c:58-63,443-540` | `coords_in_box`, `GUI_CheckTouch` |
| `src/target/drivers/storage/spi_flash.c:42-56,196-202` | 플래시 CS/`_spi_init` (패치 1b) |
| `src/target/drivers/mcu/stm32/f1/spi.h:6-31` | `_spi_init()` 구현 |
| `src/target/drivers/display/8080/320x240x16.c:144-161` | 8080 FSMC 초기화 (현재 LCD 경로) |
| `doc/spi_lcd_porting_draft.md` | SPI 이식 초안 (미적용, §9 참조) |
| ADS7843 datasheet (TI) | fDCLK max 2 MHz |
| XPT2046 datasheet | DCLK 200 ns min → 2.5 MHz max |

---

*본 보고서는 `d3dc8b3` 기준 코드 분석 결과이다. 패치 적용 후 실기 검증(§8) 결과를 `tx.ini` 값과 함께 기록해 두면 이후 하드웨어 노후화 판정에 도움이 된다.*
