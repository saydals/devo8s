# Devo8 / emu_devo8 노트

Deviation TX 펌웨어에서 `devo8`(실기기)와 `emu_devo8`(에뮬레이터)만 남긴 저장소의 정리 문서입니다.

## 1. 저장소 구성

| 경로 | 내용 |
|---|---|
| `src/target/tx/devo/devo8` | 실기기 타겟 (`Makefile.inc`, `target_defs.h`, `hardware.h`, 링커 스크립트) |
| `src/target/tx/devo/emu_devo8` | 에뮬레이터 타겟 (`devo8/target_defs.h`를 재사용) |
| `src/target/tx/devo/common` | devo 계열 공통 (포트/UART/DMA 정의, PPM 입력, SPI 프로토콜, USB 등) |
| `src/target/tx/other/test` | 단위 테스트(`make test`)용 타겟 |
| `src/pages/320x240x16`, `src/pages/common` | GUI 페이지 (화면은 320x240x16 하나만 사용) |
| `src/libopencm3` | STM32 라이브러리 서브모듈 (커밋 `d55bbaf`) |

정리 과정에서 다른 송신기 타겟, 다른 화면 크기(`text`, `128x64x1`, `480x272x16` 등), STM32 F2 코드, FatFs 등을 삭제했습니다.

## 2. 하드웨어 사양 (`target_defs.h`)

- MCU: STM32F1 (`STM32F10X_HD`, Cortex-M3)
- 화면: 320x240, 16bit 컬러, 8080 병렬 버스 (`display/8080/320x240x16.c`), LCD 컨트롤러 HX8347 또는 ILI9341, 터치 지원
- 기능 플래그: 표준/고급 GUI, 영구 타이머, 텔레메트리(확장 포함), 데이터로그, 확장 오디오, 음악 설정, 멀티모듈 지원, 진동 모터 선택 사양
- 없는 것: RTC, 비디오, 확장 스위치/버튼, 오디오 UART, 4in1 플래시
- 버튼은 4x5 매트릭스(행 PB6~9, 열 PE2~6)
- 아날로그 입력은 PC0~PC4(스틱 4개와 추가 채널 1개), 내부 온도 센서
- 스위치는 PC6~PC13 (DR 3개, GEAR, MIX 3단, FMOD 3단)

## 3. UART / 시리얼 및 CRSF 연결

| 종류 | 설정 | 비고 |
|---|---|---|
| USART1 (하드웨어) | TX `PA9`, RX `PA10`, `usart1_isr`, TX는 DMA1 채널4 | 트레이너 포트와 핀 공유. 기본 8N1 전이중. 프로토콜이 속도/형식/반이중을 변경 |
| Soft serial | `SSER_TIM`(tim6), EXTI15_10 | 타이머와 EXTI로 구현. 에뮬레이터에서는 빈 스텁 |
| UART5 (오디오) | TX `PC12`, RX `PD2` | `HAS_AUDIO_UART=0`이라 사용 안 함 |

- USART1을 쓰는 프로토콜: CRSF, S.BUS, SUMD, PXX, FrSky X, FlySky AFHDS2A 등
- 트레이너 PPM 입력 모드(`ppmin.c`) 또는 `pwm.c`는 같은 `PA9` 핀을 쓰므로 `UART_Stop()`으로 USART1을 끕니다.

### 멀티모듈(4in1) 사용 시 USART1 상태
- 멀티모듈(4in1 등)은 UART가 아니라 **SPI1**(`PA5` SCK, `PA6` MISO, `PA7` MOSI) 및 모듈별 CS/enable 핀(`spi_proto.c`, `HAS_MULTIMOD_SUPPORT=1`)으로 통신합니다.
- 따라서 멀티모듈만 장착한 상태에서는 **USART1(`PA9`/`PA10`)이 비어 있습니다.** (부팅 시 `main.c`에서 `UART_Initialize()`로 초기화만 해 두며, UART 프로토콜이나 PPM 입력을 쓰지 않으면 idle 상태입니다.)

### UART5를 CRSF용으로 쓸 수 없는 이유
- `AUDIO_UART_CFG`(TX `PC12`, RX `PD2`)는 9600bps 오디오 TX 전용이며 `HAS_AUDIO_UART=0`으로 꺼져 있습니다.
- STM32F1의 UART5에는 DMA가 없고(기존 USART1 TX는 DMA1 채널4 사용), `uart5_isr`도 구현되어 있지 않으며, `crsf_uart.c`가 `UART_CFG`(USART1)에 고정되어 있습니다.
- 무엇보다 `devo8/hardware.h`에서 **`PC12`가 이미 `INP_MIX` 3단 스위치 입력으로 사용 중**이므로 하드웨어 개조 없이는 UART5 TX로 쓸 수 없습니다.

### USART1에 CRSF 연결 및 설정 방법
비어 있는 USART1(트레이너 포트 핀 `PA9`/`PA10`)에 CRSF/ELRS 모듈을 바로 연결할 수 있습니다.

1. **하드웨어 배선 (3.3V TTL 레벨, 공통 GND 필요)**
   - **Half-Duplex (`Half (Ext)` 선택 시, 외부 단선 모듈)**: STM32의 단선 반이중(`USART_CR3_HDSEL`) 모드를 사용하므로 **`PA9`(USART1 TX)** 핀 하나에 모듈의 S.Port/CRSF 신호선을 연결합니다.
   - **Full-Duplex (`Full (Int)` 선택 시, TX/RX 분리 연결)**: **`PA9`(USART1 TX) → 모듈 RX**, **`PA10`(USART1 RX) → 모듈 TX**로 교차 연결합니다.
   - 전원(VCC)은 모듈 소비 전력에 맞춰 배터리/레귤레이터에서 별도 공급하는 것을 권장합니다.

2. **펌웨어 / 모델 설정**
   - 트레이너 **PPM 입력(`PPMin`)은 비활성화**해야 합니다(`crsf_uart.c`의 `initialize()`는 `PPMin_Mode()`가 켜져 있으면 초기화를 건너뜁니다).
   - 모델 설정에서 프로토콜을 **`CRSF`**로 선택합니다.
   - 프로토콜 옵션(`crsf_opts`):
     - **Bit Rate**: `400K` (400000), `1.87M` (1870000), `2.00M` (2000000), `2.25M` (2250000)
     - **Duplex**: `Half (Ext)` (단선 반이중, `PA9`) 또는 `Full (Int)` (전이중, `PA9`/`PA10`)
     - **ELRS Arm**: `CH5` 또는 `Virt1`~`Virt10`
     - **Show Hidden**: `No` / `Yes`
   - `devo8`은 `HAS_EXTENDED_TELEMETRY=1`이 켜져 있어 CRSF 텔레메트리 수신도 함께 동작합니다.

## 4. USB

- 펌웨어 업로드: **DFU** 방식. `utils/dfu.py`로 `.dfu`를 만들고(`DFU_ARGS := -c 8 -b 0x08004000`), 펌웨어는 0x08004000부터 시작합니다.
- 평상시 USB: 저장장치(MSC, `devo_msc.c`)와 HID(`devo_hid.c`).
- **USB CDC 시리얼은 사용할 수 없습니다.** `usb_cdc/usb_uart.c`는 STM32F4(OTG-FS, `GPIO_AF10`, `otg_fs_isr`)용이고 `UART_*` 함수를 중복 정의해서 devo8(F1)과 맞지 않아 삭제했습니다. `usb_cdc/CBUF.h`(링 버퍼)만 CRSF가 사용하므로 남겼습니다.

## 5. 빌드 방법

```sh
cd src
make devo8        # 펌웨어 -> devo8.bin / devo8.dfu / devo8.elf
make emu_devo8    # 에뮬레이터 (FLTK 필요)
make test         # 단위 테스트
```

### 필요 도구
- 펌웨어: `gcc-arm-none-eabi`, `libnewlib-arm-none-eabi`, `libopencm3`(서브모듈)
- 에뮬레이터: FLTK(`fltk-config`)
- 선택: `xgettext`(번역 문자열 길이 점검), `cpplint`(린트)

### 빌드 결과 (GCC 13.2 / 경고 0)
- ROM: 0x08004000 ~ 0x0803fae4 = 약 238.72kB
- RAM: 약 28.61kB, 스택 여유 약 19.39kB

### 최신 환경에서 필요했던 수정
1. **`libopencm3/Makefile`**: GNU Make 4.3에서 `space+=` 구문이 빈 값이 되어 `SRCLIBDIR`에 `\`가 붙어 빌드가 깨짐. `empty:=` 및 `space:= $(empty) $(empty)`로 수정. 서브모듈 안의 수정이라 서브모듈을 다시 받으면 다시 적용해야 함.
2. **`petit_fat.c`의 `pf_readdir`**: GCC 13의 `-Werror=dangling-pointer` 때문에 에러. 함수 끝에서 `dj->fn = 0;`으로 정리.
3. 펌웨어 빌드는 `-Werror`를 쓰므로 새 경고가 곧 에러가 됨.

## 6. 수정한 경고 (에뮬레이터 빌드)

| 파일 | 수정 |
|---|---|
| `gui/scrollbar.c` | devo10 전용 분기(`ARROW_UP == NULL`) 제거 |
| `gui/320x240x16/_textsel.c` | 매개변수 타입을 `enum TextSelectType`으로 변경 |
| `pages/common/_model_loadsave.c` | `abs`를 `labs`로, `(int)data`를 `(int)(intptr_t)data`로 변경 |
| `pages/320x240x16/tx_configure.c` | `BUTTON_WIDE` 등을 익명 enum에서 `#define`으로 이동 |
| `protocol/dsm2_cyrf6936.c` | `set_telemetry`의 첫 매개변수를 `int`로 변경 |
| `protocol/cflie_nrf24l01.c` | `frac2float`가 값을 반환하도록 하고 `memcpy` 사용 |

## 7. 참고 사항

- 프로토콜 소스(`protocol/`)와 언어 파일은 모두 유지했습니다(멀티모듈이라 다양한 프로토콜 사용).
- `stm32/*.h`의 F2 분기는 제거했지만 `#if defined(STM32F1)` 가드는 유지해야 합니다. 에뮬레이터 빌드는 이 매크로가 정의되지 않은 상태에서 이 헤더들을 포함합니다.
- 실제 송신기에서의 동작과 `make test` 실행은 확인하지 못했습니다.
