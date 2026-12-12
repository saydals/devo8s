# Devo8 SPI LCD 이식 초안 (8080 → SPI)

> 상태: **초안 / 조사 단계** — 이 문서는 코드 구현이 아니라 이식 계획서입니다.
> 대상 기종: Devo8 (STM32F10X_HD, Cortex-M3, `src/target/tx/devo/devo8/`)
> 현재 드라이버: `DISPLAY_DRIVER := 8080/320x240x16.c` (`src/target/tx/devo/devo8/Makefile.inc:3`)

---

## 1. 결론 (TL;DR)

**이식 가능.** 근거:

1. 현재 트리에 SPI LCD 드라이버 파일은 남아 있지 않지만,
   `src/target/tx/devo/common/hardware.h:79-96`의 `LCD_SPI` / `LCD_SPI_MODE` /
   `LCD_SPI_CFG`, `LCD_SPI_RATE` 정의가 이미 존재하는 과거 SPI 인프라 흔적이 남아 있다.
2. ILI9341 레지스터 초기화 시퀀스는 8080 드라이버에 그대로 있어 재사용할 수 있다
   (`src/target/drivers/display/8080/320x240x16_ili9341.h:162-270` `ili9341_init()`).
3. SPI1 전송 프리미티브(`spi_xfer`, `_spi_init`)가 이미 터치/플래시에서 사용 중이다.
4. 상위 GUI가 요구하는 LCD API는 `LCD_Init`, `LCD_DrawStart`, `LCD_DrawPixel`,
   `LCD_DrawPixelXY`, `LCD_DrawStop`, `LCD_Sleep`, `LCD_Contrast`
   (`src/target.h:67-90`)뿐이며, 드라이버만 교체하면 GUI/폰트/이미지 코드는 재사용된다.

주의: **단순 파일 교체만으로는 동작하지 않는다.** 아래 3가지가 반드시 필요하다.

- SPI 모드(CPOL/CPHA)를 ILI9341용으로 재설계 (현재 `DEFAULT_SPI_SETTINGS`와 다름)
- SPI1을 터치·플래시와 공유하므로 속도/모드 전환 및 CS 상호배제 로직
- DC(D/CX)·RST 핀을 새로 정의 (현재 `LCD_SPI`의 CS=PB0는 터치 CS와 충돌)

---

## 2. 현재 구조

### 2.1 빌드 연결 지점

| 위치 | 내용 |
|---|---|
| `src/target/tx/devo/devo8/Makefile.inc:3` | `DISPLAY_DRIVER := 8080/320x240x16.c` |
| `src/target/tx/devo/common/Makefile.inc:20` | `$(addprefix $(SDIR)/target/drivers/display/, $(DISPLAY_DRIVER))` 로 드라이버를 `SRC_C`에 추가 |
| `src/target/tx/devo/devo8/target_defs.h:9` | `HAS_LCD_TYPES (LCDTYPE_HX8347 \| LCDTYPE_ILI9341)` |
| `src/main.c:138-167` | `STORAGE_Init()` → `LCD_Init()` → `SPITouch_Init()` → `BACKLIGHT_Init()` 순서 |

이식은 ① 새 드라이버 파일 추가, ② `DISPLAY_DRIVER`를 `spi/320x240x16_...c`로 바꾸는 것,
③ 하드웨어 핀/속도 정의를 바꾸는 것으로 빌드 관점에서는 끝난다.
상위 코드(`src/screen/320x240x16/lcd_gfx.c`, `src/gui/*`)는 수정이 필요 없다.

### 2.2 현재 8080 드라이버가 의존하는 것

`src/target/drivers/display/8080/320x240x16.c`:

- `LCD_Init()`이 `_fsmc_init(16, 0x10000, FSMC_NOE\|FSMC_NWE\|FSMC_NE1, FSMC_BANK1, ...)`
  를 호출해 FSMC Bank1을 세팅 (144-151행).
- `LCD_REG` / `LCD_DATA` 매크로가 FSMC 주소(`FSMC_BANK1_BASE`, `+0x20000`)를 가리킴
  (`320x240x16.h:6-10`). RS/DC 구분은 A16 → **PD11**.
- `lcd_cmd(addr, data)`, `LCD_DATA = color` 같은 메모리라이트 방식.
- `lcd_detect()`가 HX8347 ID(0x47) 또는 ILI9341 ID(0x9341, 레지스터 0xD3)를 읽어 판별.
- `LCD_Contrast()`는 Devo8에서는 더미 (158-161행).

SPI 드라이버는 이 `LCD_REG`/`LCD_DATA` 접근을 `DC 핀 토글 + spi_xfer()`로 치환하면 된다.


---

## 3. 하드웨어 전제

### 3.1 MCU / 클록

- `STM32F10X_HD`, `-mcpu=cortex-m3` (`src/target/tx/devo/common/Makefile.inc:47`)
- 코드 주석 기준 APB2 = 72MHz (`hardware.h:61-62`),
  `LCD_SPI_RATE = SPI_CR1_BR_FPCLK_DIV_4` → **SPI 18MHz**,
  `OLED_SPI_RATE = DIV_8` → 9MHz.

### 3.2 SPI1 핀 (기존 정의, 그대로 사용 가능)

`src/target/tx/devo/common/hardware.h:66-74`의 `SPI1_CFG`:

| 신호 | 핀 |
|---|---|
| SCK | PA5 |
| MISO | PA6 |
| MOSI | PA7 |

이 핀들은 이미 터치(`spi_touch.c`)와 플래시(`spi_flash.c`)가 공유하고 있다.
LCD를 SPI1에 붙이면 **같은 버스를 3개 장치(플래시/터치/LCD)가 공유**한다.

### 3.3 기존 CS 핀 충돌 — 반드시 수정

`hardware.h:79-96`:

```c
#define LCD_SPI ((struct spi_csn) { .spi = SPI1, .csn = {GPIOB, GPIO0} })
#define LCD_SPI_MODE ((struct mcu_pin) {GPIOC, GPIO5})
```

- **PB0는 현재 터치 CS**이다 (`TOUCH_SPI`, `hardware.h:118-121`;
  `spi_touch.c:50-56` 주석에도 PB0=Touch CS로 표기).
  이 정의를 그대로 쓰면 터치와 LCD가 같은 CS를 공유해 오동작한다.
- **PC5는 현재 아무 데도 쓰이지 않는 자유 핀**으로 보인다
  (`LCD_SPI_MODE` 외 참조 없음). DC 핀 후보로 적합하다.

### 3.4 SPI LCD에 필요한 핀 (제안 — 실물 회로 확인 필요)

| SPI LCD 핀 | STM32 후보 | 근거/비고 |
|---|---|---|
| SCK | PA5 (SPI1_SCK) | 기존 SPI1 |
| MOSI (SDA/SDI) | PA7 (SPI1_MOSI) | 기존 SPI1 |
| MISO (SDO) | PA6 | ID 읽기용. 쓰기 전용으로 만들면 생략 가능 |
| CS (CSX) | **신규 할당 필요** (PB0 재사용 불가) | 아래 §4 참조 |
| DC (DCX/RS) | PC5 (`LCD_SPI_MODE` 재활용) | 현재 미사용 |
| RST (RESX) | **신규 할당 필요** | 현재 8080 경로에서는 `LCD_RESET_PIN` 미정의(`320x240x16.c:70-77`의 `#ifdef` 블록이 비활성). ILI9341 모듈은 보통 하드 리셋을 기대하므로 배선 확인 필요 |
| BL (백라이트) | PB1 (TIM3_CH4) | 기존 `BACKLIGHT_TIM`, 변경 불필요 |

**자유 핀 후보 주의:** 현재 FSMC가 차지하던 핀(PD0,PD1,PD4,PD5,PD7~PD15,
PE7~PE15 등 8080 데이터/제어선)은 SPI 전환 후 전부 해제되므로 사실상 다수 핀이
자유로워진다. 다만 실기 기판에서는 그 핀들이 패널 커넥터로만 가고 다른 신호와
겹치지 않으므로, **배선(점퍼/납땜)으로 LCD 모듈의 CS/DC/RST를 어디에 연결할지가
실제 제약**이다. 코드만으로 확정할 수 없으니 실물 확인이 선행되어야 한다.

### 3.5 백라이트

`BACKLIGHT_TIM` = TIM3_CH4 / PB1 (`hardware.h:136-141`), 드라이버는
`src/target/drivers/backlight/backlight.c` + `lcd.h`. LCD 버스 방식과 무관하므로
그대로 재사용된다.

### 3.6 목표 모듈 스펙 대조 (ILI9341 SPI 모듈, 터치 포함 버전)

제공된 모듈 사양서 기준:

| 항목 | 사양 | 코드/기판 대조 |
|---|---|---|
| 드라이버 칩 | ILI9341 | `320x240x16_ili9341.h` 초기화 시퀀스 재사용 가능 |
| 해상도 | 320×240 | 기존 `SCREENSIZE=320x240x16`과 동일 |
| 색상 | 16비트 RGB565, 65K | 기존 프레임버퍼 포맷과 동일 |
| LCD 인터페이스 핀 | VCC/GND/CS/RESET/DC/SDI(SCK)/LED/SDO | 이 문서 §3.4의 필요 핀과 일치 |
| 터치 인터페이스 핀 | T_CLK/T_CS/T_DIN/T_DO/T_IRQ | 터치 컨트롤러는 **XPT2046 탑재 확인됨** (사용자 확인). 기존 `spi_touch.c`의 ADS7843 명령 체계와 호환 (아래 참조) |
| 전원 | VCC 3.3~5V, IO 3.3V TTL, 약 90mA | 로직 레벨은 STM32F1(GPIO 3.3V)과 일치. 5V 인가 시에도 IO는 3.3V가 들어오므로 주의 |

#### LCD 핀 → STM32 배선안

| 모듈 핀 | STM32 | 비고 |
|---|---|---|
| VCC | 3.3V 레일 | 90mA 소모. 기존 패널 백라이트 전류와 별도 확인 |
| GND | GND | |
| CS | **신규 GPIO** (후보: PD3 또는 PA15) | PB0는 터치 CS와 충돌하므로 사용 불가 |
| RESET | **신규 GPIO** (후보: 상기 외 1핀) | 저전압 리셋 필수. 하드 리셋 시퀀스 추가 |
| DC/RS | PC5 (`LCD_SPI_MODE`) | 현재 미사용 핀으로 재활용 가능 |
| SDI (MOSI) | PA7 | SPI1 |
| SCK | PA5 | SPI1 |
| LED | PB1 (TIM3_CH4) 또는 3.3V 상시 점등 | 기존 백라이트 PWM 재사용 시 밝기 조절 유지 가능 |
| SDO (MISO) | PA6 | ID 읽기/검증용. 미연결 시 ID 판별 생략 |

#### 터치 핀 → STM32 배선안

| 모듈 핀 | STM32 | 비고 |
|---|---|---|
| T_CLK | PA5 (기존 SPI1_SCK 공유) | LCD SCK와 동일 버스 |
| T_DIN | PA7 (기존 SPI1_MOSI 공유) | |
| T_DO | PA6 (기존 SPI1_MISO 공유) | LCD SDO와 동일 버스 |
| T_CS | PB0 (기존 TOUCH_SPI.csn) | **기존 정의 그대로 재사용 가능** |
| T_IRQ | PB5 (기존 TOUCH_IRQ_PIN) | **기존 정의 그대로 재사용 가능**, active-low |

핵심: 이 모듈은 LCD와 터치 버스가 내부적으로 분리된 형태(T_CLK 별도)이지만,
STM32 측에서는 물리적으로 같은 SPI1 핀(PA5/PA6/PA7)에 점퍼로 연결해 공유하면 된다.
CS만 PB0(터치)/신규핀(LCD)으로 분리하므로 기존 터치 코드는 핀 변경 없이 동작한다.

#### 터치 컨트롤러 호환성 — XPT2046 확정

모듈에 **XPT2046**이 탑재된 것이 확인되었다. XPT2046은 TI ADS7846(및
ADS7843 계열)의 핀호환·명령호환 클론이므로 기존 `spi_touch.c` 드라이버를
그대로 재사용할 수 있다. 대조:

| 항목 | 기존 `spi_touch.c` | XPT2046 |
|---|---|---|
| 명령 형식 | `1 A2 A1 A0 MODE SER PD1 PD0` (`spi_touch.c:21-48`) | 동일 |
| READ_X | `0xD4` (11010100) | 동일 |
| READ_Y | `0x94` (10010100) | 동일 |
| READ_Z1 | `0xB4` (10110100) | 동일 |
| READ_Z2 | `0xC4` (11000100) | 동일 |
| PENIRQ | active-low, 풀업 입력 (`spi_touch.c:60`) | 동일 (T_IRQ) |

수정해야 할 점 **한 가지**: `SPITouch_Init()`가 보내는 제어 레지스터
리셋 명령 `RESET = 0xA5`(10100101, `spi_touch.c:47-48,86-88`)는
ADS7843의 제어 레지스터 기능을 이용한 것으로, **XPT2046에는 제어
레지스터가 없다**. XPT2046은 이 바이트를 채널 선택으로 해석할 수 있어
의도하지 않은 변환이 발생하거나 무시될 수 있다. 이식 시:

- `SPITouch_Init()`의 RESET 전송을 제거하거나, 채널 0b010(AUX)과
  혼동되지 않는 무해한 바이트로 교체
- 초기화는 CS 토글 + 짧은 대기만으로 충분 (전원 인가 시 자동 초기화)

그 외 차이:

- XPT2046 최대 SPI 클록은 통상 2MHz 수준으로, ADS7843(최대 5MHz)보다 낮다.
  현재 SPI1 속도는 `LCD_SPI_RATE = DIV_4` = 18MHz
  (`hardware.h:53,72`)로, **터치 전송 시 속도를 낮춰야 한다.**
  SPI1을 LCD와 공유하는 경우 장치별 속도 프로필 분리(§4.2 방안 A)가
  이 때문에 필수이며, 터치 프로필은 2MHz 이하를 권장한다.

#### CS/RESET 신규 핀 후보

코드에서 다른 용도가 확인되지 않은 핀:

- **PD3**: FSMC 데이터 핀군(PD0/PD1/PD4/PD5/PD7~PD15) 중 유일하게
  8080 드라이버도, Devo8 하드웨어 정의도 사용하지 않는 핀.
  `DisableJTAG()` 조건도 받지 않으므로 JTAG 설정과 무관하다.
- **PA15 (JTDI)**: `USE_JTAG=0`(기본값)이면 `DisableJTAG()`가 실행되어
  SWD/JTAG 핀(PA15/PA13/PA14)이 GPIO로 해제된다
  (`power.c:28-31`, `f1/jtag.h:6-16`). 단, 디버그 연결이 필요하면 이 핀들은 예약해야 한다.

실제 할당은 기판 배선 가능성(인접 트레이, 비아 위치)으로 최종 결정한다.
코드상으로는 PD3 + PA15 조합이 가장 무충돌이다.

#### LED(백라이트) 주의

- 모듈 LED 핀은 **고전압(HIGH)에서 점등**. 기존 코드의 백라이트 PWM
  (PB1/TIM3_CH4) High 구간과 극성이 맞으므로 재사용 가능하다.
- 다만 이 모듈의 LED 구동 전류는 모듈 내부 저항으로 결정되며,
  STM32 핀에서 직접 구동하면 전류 초과 가능성이 있다.
  벤치 단계에서는 LED를 3.3V 상시 점등으로 두고,
  밝기 제어가 필요하면 트랜지스터 버퍼를 추가하는 것을 권장한다.

#### 기계 치수 주의

- 모듈 PCB: 50.0 × 86.0 mm, 유효표시영역 43.2 × 57.6 mm (2.8인치)
- Devo8 순정 패널의 실장 공간/커넥터 위치와 다를 수 있으므로,
  케이스 가공 및 마운팅 위치를 사전에 확인해야 한다. (코드 외 리스크)
### 3.7 여유 핀 활용 방안 (SPI 전환 시 해제되는 핀)

SPI 패널로 교체하면 기존 8080(FSMC) 버스가 쓰던 핀 22개가 해제된다.
여기에 원래부터 유휴인 핀을 더하면 재활용 가능한 핀이 꽤 생긴다.

#### 해제되는 핀 목록

| 포트 | 핀 | 개수 | 비고 |
|---|---|---|---|
| PD | PD0, PD1, PD4, PD5, PD7~PD15 | 13 | LCD 데이터, RD/WR/CS/RS |
| PE | PE7~PE15 | 9 | LCD 데이터 D4~D12 |

단, 다음은 **계속 사용 중**이므로 후보에서 제외한다.

- PD2 — 진동 모터 (`HAPTIC_PIN`, common/hardware.h:172-174)
- PE2~PE6 — 버튼 매트릭스 열 (`BUTTON_MATRIX_COL_PU`,
  devo8/hardware.h:14)

#### 원래부터 유휴인 핀 (FSMC 외)

| 핀 | 상태 | 비고 |
|---|---|---|
| PC5 | 코드에서 참조 없음 | LCD DC로 배정 예정(§3.4). ADC12_IN15라 아날로그 입력으로도 사용 가능 |
| PD3 | FSMC 데이터 핀군 중 유일하게 미사용 | §3.6에서 LCD CS/RST 후보로 검토 중 |
| PA15 (JTDI) | `USE_JTAG=0` 시 `DisableJTAG()`로 GPIO 해제 | PA13(SWDIO)/PA14(SWCLK)는 디버그·프로그래밍용으로 남겨두는 것을 권장 |

#### 가능한 역할

- **즉시 사용**: LCD CS·RST 신규 할당(§3.6), 상태/RF/스토리지 LED
  (현재 `LED_STATUS_PIN` 등이 `NULL_PIN` — common/hardware.h:203-212)
- **확장 입력**: 코드에 `addon_switch` 드라이버가 있고
  `HAS_EXTRA_SWITCHES=0`(devo8/target_defs.h:20)인 상태이므로,
  해제 핀을 풀업 입력으로 쓰면 추가 스위치(2단/3단)나 버튼을 붙일 수 있다.
  단, STM32F1은 같은 번호의 핀끼리 EXTI 라인을 공유하므로
  (예: PD5와 PB5=터치 IRQ는 EXTI5 공유) 인터럽트 입력으로 쓸 때는 충돌에 주의한다.
- **추가 아날로그 입력 1채널**: 유휴 핀 중 ADC12_IN15인 PC5만 아날로그 가능.
  단, PC5를 LCD DC로 쓰면 이 용도는 포기해야 한다.
  (PD/PE 핀에는 ADC 채널이 없음)
- **SD 카드 CS**: 모듈의 SD 슬롯을 쓰려면 해제 핀 하나를 SD CS로 할당하면 된다.
  단, 인식 자체는 가능해도 파일시스템(DevoFS) 연동은 별도 작업이다.
- **백라이트 PWM 버퍼 구동**: 모듈 LED를 STM32 핀이 직접 구동할 수 없는 경우
  (§3.6 LED 주의 참조), 해제 핀으로 트랜지스터 버퍼를 구동해 기존
  백라이트 밝기 조절 기능을 유지할 수 있다.

#### 현실 제약

해제 핀은 대부분 LCD 커넥터로만 연결되어 있으므로, 실제로 쓰려면
새 모듈 배선에서 점퍼를 댈 수 있어야 한다. 커넥터에 닿지 않는 핀은
QFP 칩 핀에 직접 납땜해야 해 현실성이 낮으므로, 실용 후보는
커넥터 자리의 PE7~PE15·PD7~PD15·PD3 정도다.


---

## 4. 이식 설계

### 4.1 새 드라이버 파일

추천 위치/형태:

```
src/target/drivers/display/spi/320x240x16.c
src/target/drivers/display/spi/320x240x16.h        (필요 시)
src/target/drivers/display/spi/320x240x16_ili9341.h (초기화 시퀀스 이관)
```

`DISPLAY_DRIVER`를 `spi/320x240x16.c`로 변경한다.

책임 분담:

| 기존 8080 파일 | SPI 버전 |
|---|---|
| `LCD_REG = cmd; LCD_DATA = data;` | `DC=0; CS=0; spi_xfer(cmd); DC=1; spi_xfer(data); CS=1;` |
| `LCD_DATA = color(16bit)` | 상위 바이트 → 하위 바이트 순으로 `spi_xfer()` 2회 |
| `ili9341_init()` 레지스터 시퀀스 | **그대로 복사**, `LCD_REG/DATA` 접근만 위 치환으로 변환 |
| `lcd_detect()` ID 읽기 | SPI 읽기(0xD3)는 DC 토글 + 더미 바이트 필요. MISO를 연결하지 않으면 판별 불가 → **판별 없이 ILI9341 고정으로 시작하는 것을 권장** (HX8347 동시지원은 2차 목표) |

`lcd_cmd()` 헬퍼를 두 방식으로 추상화하면 이관이 쉽다:

```c
static void lcd_cmd(u8 cmd)          { DC_LO(); CS_LO(); spi_xfer(SPI1, cmd); }
static void lcd_data(u8 data)        { DC_HI(); spi_xfer(SPI1, data); }
static void lcd_data16(u16 data)     { DC_HI(); spi_xfer_hi(data); spi_xfer_lo(data); }
static void lcd_cmd_end()            { CS_HI(); }
```

### 4.2 SPI 모드 — 가장 먼저 정해야 할 것

현재 SPI1 설정(`DEFAULT_SPI_SETTINGS`, `target/drivers/mcu/stm32/gpio.h:22-26`)은:

- `CPOL = CLK_TO_0_WHEN_IDLE` (CPOL=0)
- `CPHA = CLK_TRANSITION_1` (CPHA=1) → **SPI Mode 1**

ILI9341 SPI 인터페이스는 통상 **Mode 0 (CPOL=0, CPHA=0)** 또는 Mode 3을 요구한다.
(정확한 모드는 사용하는 모듈/ILI9341 리비전 데이터시트로 확인 필요.)

문제는 SPI1을 공유하는 터치(ADS7843 계열)와 플래시가 현재 Mode 1 설정으로
동작 중이라는 점이다. SPI1은 한 번에 하나의 모드만 가질 수 있으므로:

- **방안 A (버스 전환)**: LCD 전송 전후에 `_spi_init()`로 모드/속도를 재설정.
  `_spi_init()`는 `target/drivers/mcu/stm32/f1/spi.h:6-31`에 이미 있어 호출이 가능하다.
  단, 재설정마다 CS 핀들(플래시 PB2/터치 PB0/LCD CS)을 모두 High로 유지해야 한다.
- **방안 B (전용 SPI)**: LCD를 SPI2/SPI3에 붙이는 안.
  그러나 SPI2는 프로토콜 모듈(CYRF 등)이 사용 중이고
  (`PROTO_SPI`, `hardware.h:98-115`), SPI3 핀 배선도 기판 확인이 필요하다.
  현실성은 낮다.

→ **방안 A를 1차 목표로 한다.** 전환 빈도는 GUI 리프레시 단위이므로 오버헤드는
무시할 수준일 것으로 보인다. 단, 터치 폴링(`SPITouch_GetCoords`)과의 인터리브
조건은 실측으로 확인해야 한다.

속도도 마찬가지로 LCD용 18MHz(`DIV_4`)와 터치/플래시용 기존 속도를 분리해
장치별 프로필로 관리해야 한다. 현재 `SPI1_CFG`의 `.rate`는 `LCD_SPI_RATE`이며
플래시도 이를 참조한다 (`FLASH_SPI_CFG SPI1_CFG`).

### 4.3 읽기(ID 판별) 처리

- 8080의 `lcd_detect()`는 HX8347(0x47)/ILI9341(0x9341)/ST7796(0x7796)을 자동 판별한다.
- SPI에서는 읽기에 MISO 배선 + DC 전환 + turnaround 더미가 필요해 코드가 복잡해진다.
- **1차 이식에서는 ILI9341 전용으로 고정**하고 `HAS_LCD_TYPES`를
  `LCDTYPE_ILI9341`만 남기는 것을 권장한다. HX8347 SPI 모듈을 쓸 경우에만
  판별 로직을 별도 과제로 추가한다.

### 4.4 터치 캘리브레이션

터치는 패널과 기계적으로 묶여 있으므로, 패널을 교체하면
`Transmitter.touch`의 xscale/yscale/xoffset/yoffset 보정이 어긋날 수 있다.
기존 `SPITouch_Calibrate()`(`spi_touch.c:165-170`) / GUI 캘리브레이션 흐름을
재실행해 재산출해야 한다. 버스 공유 방식 변경 자체가 터치 좌표를 바꾸지는 않는다.


---

## 5. 성능 추산 (SPI vs 8080)

- 해상도 320×240, RGB565: 프레임 전체 = 320×240×2 = **153,600 바이트**
- SPI 18MHz에서의 순수 전송 시간: 153600 × 8 / 18e6 ≈ **68 ms/프레임**
  (약 15 fps가 상한, 오버헤드 제외)
- FSMC 8080은 16비트 병렬 버스라 프레임 전송이 수 ms 수준이다.

실제 GUI는 dirty 영역만 다시 그리므로 체감은 이보다 낫지만, **전체 화면 전환
(페이지 교체, 이미지 로드) 시 눈에 띄는 지연**이 생길 수 있다.
`LCD_DrawPixel()`를 픽셀 단위로 호출하는 현재 API
(`lcd_gfx.c`의 `while(bytes--) LCD_DrawPixel(color)`)는 SPI에서 픽셀마다
CS/DC 오버헤드가 붙지 않도록, DrawStart 구간 안에서 **CS를 계속 Low로 유지하고
바이트만 연속 전송**하는 구현이 필수다.

최적화 여지가 있으면 DMA 전송으로 확장할 수 있으나, 1차 이식에서는
폴링 방식(`spi_xfer` 루프)으로 시작하는 것을 권장한다.

---

## 6. 작업 순서 (체크리스트)

- [ ] **실물 전제 확인**: 목표 ILI9341 모듈 핀out 확정.
      SPI 모드(0/3)를 데이터시트로 확인.
- [ ] **벤치 테스트 (보드 장착 전)**: 별도 전원/점퍼로 모듈만 연결해
      ILI9341 초기화, ID(0xD3) 읽기, 터치 X/Y 응답 확인.
- [ ] `src/target/tx/devo/common/hardware.h`에서 LCD 전용 CS/DC/RST 핀을
      (PB0 재사용 금지) 새로 정의. PC5(DC)는 재활용 가능.
- [ ] SPI 드라이버 파일(`spi/320x240x16.c`) 작성: `_spi_init` 모드 전환 헬퍼,
      `lcd_cmd/data/data16`, ILI9341 초기화 시퀀스 이관,
      `LCD_DrawStart/Pixel/PixelXY/Stop/Sleep`, `LCD_Contrast`(더미 유지).
- [ ] `DISPLAY_DRIVER`를 `spi/320x240x16.c`로 변경, `HAS_LCD_TYPES` 정리.
- [ ] 빌드 확인: `make -C src devo8` (기존 워크플로와 동일).
- [ ] 실기 검증:
  - [ ] 부팅 시 ILI9341 ID/초기화 확인 (가능하면 시리얼 로그)
  - [ ] 기본 화면, 페이지 전환, 이미지(BMP) 표시
  - [ ] 터치 입력 및 재캘리브레이션
  - [ ] 플래시 읽기/쓰기(설정 저장) — SPI1 공유 모드 전환 시 깨지지 않는지
  - [ ] 프로토콜 모듈 동작 (SPI2는 별도라 영향 없음)
  - [ ] 프레임 지연 체감 측정 (페이지 전환 시간)

---

## 7. 리스크

| 리스크 | 내용 | 대응 |
|---|---|---|
| SPI 모드 충돌 | 터치/플래시와 모드가 달라 버스 전환 시 오동작 가능 | 장치별 `_spi_init` 재설정 + 전체 CS High 유지 |
| CS 핀 충돌 | 기존 정의의 PB0 = 터치 CS | LCD CS를 다른 핀으로 신규 할당 (후보 PD3/PA15) |
| 터치 칩 불명 | ~~모듈 터치 컨트롤러 품번 불명~~ → **XPT2046 확정** | 기존 드라이버 명령 호환. 단, 제어 레지스터 리셋(0xA5) 제거 및 터치 전송 속도 2MHz 이하로 제한 필요 |
| LED 전류 | 모듈 LED를 STM32 핀으로 직접 구동 시 전류 초과 가능 | 초기에는 3.3V 상시 점등, 필요 시 트랜지스터 버퍼 추가 |
| 기계 치수 | 모듈 PCB 50×86mm, 순정 패널과 실장 공간 상이 가능 | 케이스 가공/마운팅 사전 확인 |
| 픽셀 단위 API 오버헤드 | `LCD_DrawPixel` 호출마다 CS 토글하면 매우 느려짐 | Draw 구간 내 CS 유지, 연속 전송 |
| 전체 화면 성능 | SPI 18MHz ≈ 68ms/프레임 하한 | dirty 영역 redraw는 기존 구조 의존. 필요 시 DMA 확장 |
| HX8347 동시지원 포기 | 1차 이식에서는 ILI9341 고정 | 모듈 선정 시 ILI9341 SPI 모듈로 확정 |
| 실물 배선 | 코드로는 핀 번호만 알 수 있고 커넥터 배선은 별도 | 실물 보드 확인 선행 |

---

## 8. 참조 파일

| 파일 | 관련 내용 |
|---|---|
| `src/target/tx/devo/devo8/Makefile.inc:3` | `DISPLAY_DRIVER` |
| `src/target/tx/devo/devo8/target_defs.h:9,15` | `HAS_LCD_TYPES`, `HAS_TOUCH` |
| `src/target/tx/devo/common/hardware.h:53-96,117-142` | `SPI1_CFG`, `LCD_SPI`, `TOUCH_SPI`, `BACKLIGHT_TIM` |
| `src/target/tx/devo/common/spi_touch.c:50-91` | 터치 SPI 핀/프로토콜 |
| `src/target/drivers/storage/spi_flash.c:196-220` | 플래시 `_spi_init` 사용례 |
| `src/target/drivers/mcu/stm32/f1/spi.h:6-31` | `_spi_init()` 구현 |
| `src/target/drivers/mcu/stm32/gpio.h:9-26` | `spi_config`, `DEFAULT_SPI_SETTINGS` |
| `src/target/drivers/display/8080/320x240x16.c:142-161` | 현재 `LCD_Init` |
| `src/target/drivers/display/8080/320x240x16_ili9341.h:162-270` | ILI9341 초기화 시퀀스 (재사용) |
| `src/target.h:67-90` | 드라이버가 구현해야 할 LCD API |
| `src/main.c:138-167` | 초기화 순서 |
