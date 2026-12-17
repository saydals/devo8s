# Devo8S CRSF Legacy 텔레메트리 — 모니터에 표시되지 않는 항목 조사와 최종 구현 문서

| 항목 | 내용 |
|---|---|
| 대상 저장소 | [saydals/devo8s](https://github.com/saydals/devo8s) `06fe45f` |
| FC 펌웨어 | [rotorflight/rotorflight-firmware](https://github.com/rotorflight/rotorflight-firmware) master `60dc516` |
| 범위 | Rotorflight → CRSF **Legacy(= CLI 이름 `NATIVE`)** → Devo8S. **CUSTOM(`0x88`) 제외** |
| 화면 | 320×240 (`src/pages/320x240x16`) |
| 검증 | 아래 §7의 코드를 저장소에 적용하고 `sh utils/test_crsf.sh` 실행 → **통과** (호스트 gcc, ASan/UBSan) |

> 용어: 사용자가 말하는 "CRSF Legacy"는 Rotorflight CLI의 `crsf_telemetry_mode = NATIVE`입니다. 표준 CRSF 프레임(`0x02, 0x08, 0x09, 0x0C, 0x0D, 0x1E, 0x21`)을 보내는 방식입니다. 전용 `0x88` 프레임을 쓰는 `CUSTOM`은 이 문서에서 다루지 않습니다.

---

## 1. 결론 (먼저 읽는 요약)

1. Rotorflight Legacy가 보내는 프레임은 **7종**이고 필드는 **22개**입니다. 이 중 Devo8S 기본 모니터에 이미 나오는 것은 **6개**(Volt, Curr, Alt, Vario, RPM1, TEMP1)입니다.
2. 사용자가 **버리기로 확정한 12개**(Cap, Remain, Pitch, Roll, Yaw, TmpSrc, ANT, GPS 위도, 경도, 진행방향, RPMsrc, ESC 온도)는 구현하지 않습니다. 이 중 11개는 FC 프레임 22개 필드 안에 있고, `ANT`만 수신기 링크 통계입니다.
3. 나머지 중 **구현할 항목은 6개**입니다.

| # | 항목 | 현재 상태 | 분류 | 조치 |
|---|---|---|---|---|
| 1 | **GPS 속도** (`GSpd`) | 디코딩함, 화면 칸 없음 | **① 모니터에 없음** | 레이아웃 1줄 + 축약 문자열 |
| 2 | **GPS 위성 수** (`Sats`) | 디코딩함, 화면 칸 없음 | **① 모니터에 없음** | 레이아웃 1줄 |
| 3 | **GPS 고도** (`GAlt`) | 디코딩함, 화면 칸 없음 | **① 모니터에 없음** | 레이아웃 1줄 + 축약 문자열 (※ 주의: §3.3) |
| 4 | **RF 모드** (`RFMode`) | 디코딩함, 칸 없음, 단위가 `%`로 잘못 표시 | **① 모니터에 없음** | 레이아웃 1줄 + 단위 수정 |
| 5 | **테일 RPM** (`RPM2`) | **디코딩하지 않음** (두 번째 24비트 값을 버림) | **② 디코딩 안 함** | 열거형 + 디코더 + 이름 + 레이아웃 |
| 6 | **Flight Mode 전체 문자열** | 앞 **4글자만** 저장, 길이·무장 표시 소실 | **② 디코딩 안 함(부분)** | 문자열 저장 + 모니터 하단 전체 표시 + 박스 7자 제한 |

4. 모니터 항목은 **링크 통계 9 + FC 값 7 + GPS 3 + Flight Mode 1 = 20칸**입니다. 전부 한 화면에 들어갑니다(`label[31]/value[31]` 용량 이내). **스크롤은 필요하지 않습니다.** (판단 근거 §5.3)
5. 수정 파일은 **소스 6개**이며 호스트 테스트 1개를 보강했습니다. 새 의존성은 없습니다.

---

## 2. 조사 방법

- Rotorflight: `src/main/telemetry/crsf.c`의 `crsfNativeTelemetrySensors[]`(7개 센서)와 각 `crsfFrame*()` 함수의 **바이트 단위 페이로드**를 읽었습니다.
- Devo8S: `src/protocol/crsf_uart.c`의 `processCrossfireTelemetryFrame()`(디코딩), `src/telemetry/telem_crsf.c`(이름·단위), `src/pages/320x240x16/telemtest_page.c`(모니터 레이아웃), `src/telemetry.c`(공통 문자열)를 대조했습니다.
- 분류 기준
  - **디코딩함**: `Telemetry.value[]` 또는 `Telemetry.gps.*`에 저장됨
  - **모니터 표시**: `crsf_layout[]`에 칸이 있음
  - **① 모니터에 없음** = 디코딩함 + 칸 없음 / **② 디코딩 안 함** = 저장 자체가 없음(또는 일부만 저장)

### Rotorflight Legacy 송신 목록

```c
// rotorflight-firmware/src/main/telemetry/crsf.c
static telemetrySensor_t crsfNativeTelemetrySensors[] = {
    TLM_SENSOR(FLIGHT_MODE, ...),  // 0x21
    TLM_SENSOR(BATTERY,     ...),  // 0x08
    TLM_SENSOR(ATTITUDE,    ...),  // 0x1E
    TLM_SENSOR(ALTITUDE,    ...),  // 0x09
    TLM_SENSOR(GPS,         ...),  // 0x02   (USE_GPS 빌드에서만)
    TLM_SENSOR(RPM,         ...),  // 0x0C
    TLM_SENSOR(TEMP,        ...),  // 0x0D
};
```

---

## 3. 전수 대조표

### 3.1 FC가 보내는 7개 프레임 (22개 필드)

| 프레임 | 필드 (바이트 오프셋, 프레임 전체 기준) | Devo8S 디코딩 | 모니터 표시(현재) | 최종 판정 |
|---|---|---|---|---|
| `0x08` BATTERY | 전압 `[3..4]` 0.1V | ✔ `Volt` | ✔ | 이미 표시 |
| | 전류 `[5..6]` 0.1A | ✔ `Curr` | ✔ | 이미 표시 |
| | 사용량 `[7..9]` mAh | ✔ `Cap` | ✘ | **버림(Cap)** |
| | 잔량 `[10]` % | ✔ `Remain` | ✘ | **버림(Remain)** |
| `0x09` ALTITUDE | 고도 `[3..4]` dm+10000 | ✔ `Alt` | ✔ | 이미 표시 |
| | 수직속도 `[5..6]` cm/s | ✔ `Vario` | ✔ | 이미 표시 |
| `0x0C` RPM | 소스 ID `[3]` | ✔ `RPMsrc` | ✘ | **버림(RPMsrc)** |
| | 메인 RPM `[4..6]` | ✔ `RPM1` | ✔ | 이미 표시 |
| | **테일 RPM `[7..9]`** | **✘ 버림** | ✘ | **② 구현 → `RPM2`** |
| `0x0D` TEMP | 소스 ID `[3]` | ✔ `TmpSrc` | ✘ | **버림(TmpSrc)** |
| | MCU 온도 `[4..5]` ×10 | ✔ `TEMP1` | ✔ | 이미 표시 |
| | ESC 온도 `[6..7]` | ✘ | ✘ | **버림(ESC 온도)** |
| `0x1E` ATTITUDE | Pitch/Roll/Yaw `[3..8]` | ✔ | ✘ | **버림(Pitch, Roll, Yaw)** |
| `0x21` FLIGHT_MODE | 문자열 `[3..]` NUL 종료 | **△ 앞 4바이트만** | △ 4자 | **② 구현 → 전체 문자열** |
| `0x02` GPS | 위도 `[3..6]`, 경도 `[7..10]` | ✔ | ✘ | **버림(GPS 위도, 경도)** |
| | 속도 `[11..12]` 0.1km/h | ✔ `Telemetry.gps.velocity` | ✘ | **① 구현 → `GSpd`** |
| | 진행방향 `[13..14]` | ✔ | ✘ | **버림(진행방향)** |
| | 고도 `[15..16]` m+1000 | ✔ `Telemetry.gps.altitude` | ✘ | **① 구현 → `GAlt`** |
| | 위성 수 `[17]` | ✔ `Telemetry.gps.satcount` | ✘ | **① 구현 → `Sats`** |

집계: 22개 필드 = 이미 표시 6 + 버림 11 + 구현 5(GPS 속도·고도·위성 수, 테일 RPM, Flight Mode 전체). 링크 통계에서 버림 `ANT` 1개(합계 12개)와 구현 `RFMode` 1개가 더해져 **구현은 총 6개**입니다.

> 확인 사항: `getCrossfireTelemetryValue()`는 첫 바이트의 최상위 비트가 1이면 부호 확장하고, **모든 바이트가 0xFF이면 "값 없음"으로 0을 돌려줍니다.** 새 디코더도 이 함수를 그대로 사용합니다.

### 3.2 링크 통계 `0x14` (수신기가 생성, FC와 무관하게 항상 도착)

| 필드 | 디코딩 | 모니터 표시(현재) | 판정 |
|---|---|---|---|
| rxRSSI1, rxRSSI2, rxQual, rxSNR | ✔ | ✔ | 이미 표시 |
| txRSSI, Power, txSNR, txQual | ✔ | ✔ | 이미 표시 |
| `ANT` (안테나) | ✔ | ✘ | **버림(ANT)** |
| **`RFMode`** | ✔ (그러나 단위가 `%`로 표시되는 버그) | ✘ | **① 구현** |

`RFMode`는 `src/telemetry/telem_crsf.c`에서 `ANT`, 품질(%) 항목과 같은 `case` 묶음에 있어 `4`가 `4%`로 표시됩니다. 번호이므로 단위 없이 표시하도록 분리합니다.

### 3.3 GPS 고도에 대한 주의

Rotorflight는 GPS 프레임의 고도에 **GPS 고도가 아니라 기압/가속도 융합 추정 고도**를 넣습니다.

```c
sbufWriteU16BE(dst, getEstimatedAltitudeCm() / 100 + 1000);   // crsfFrameGps()
sbufWriteU16BE(dst, getEstimatedAltitudeCm() / 10 + 10000);   // crsfFrameAltitudeSensor() (0x09)
```

즉 `GAlt`는 `Alt`와 같은 값(해상도만 1 m)입니다. 사용자 지침("버리지 않은 항목은 구현")에 따라 **구현은 하되** 정보가 겹친다는 점을 알려 둡니다. 칸을 줄이고 싶으면 §7.6의 레이아웃에서 `TELEM_GPS_ALT` 한 줄만 지우면 됩니다(다른 코드 수정 불필요).

### 3.4 구현 대상이 아닌 것 (참고)

| 항목 | 이유 |
|---|---|
| `0x0B` Heartbeat | 장치 주소만 담김. 표시할 값 없음 |
| `0x07` Vario, `0x10` VTX, `0x0A` Airspeed, `0x1C/0x1D` 확장 링크 | Devo8S에 디코더는 있으나 **Rotorflight Legacy가 보내지 않음** |
| `0x88` CUSTOM 전체 | 범위 제외 |

---

## 4. 두 가지 경우별 작업 정리

### 경우 ① — 단순히 모니터에 없음 (디코딩은 이미 됨)

| 항목 | 값 저장 위치 | 필요한 작업 |
|---|---|---|
| RFMode | `Telemetry.value[TELEM_CRSF_RF_MODE]` | 레이아웃에 1줄, 단위 `%` 제거 |
| GPS 속도 | `Telemetry.gps.velocity` (mm/s) | 레이아웃 + **축약 문자열**(기본 문자열은 `36.000km/h`로 10자라 칸에 안 들어감) |
| GPS 위성 수 | `Telemetry.gps.satcount` | 레이아웃 1줄 (기존 문자열 함수 그대로) |
| GPS 고도 | `Telemetry.gps.altitude` (mm) | 레이아웃 + **축약 문자열** |

GPS 값은 `TELEM_GPS_*` 번호(이 빌드에서 70번대)를 쓰므로 `crsf_layout[]`의 `source`에 그대로 넣을 수 있습니다. `TELEMETRY_IsUpdated()`, `_TELEMETRY_GetValue()`가 이미 이 번호를 처리합니다(`src/telemetry.c`).

### 경우 ② — Devo8S가 디코딩하지 않음

#### (a) 테일 RPM — `0x0C` 프레임

```
index : [0]   [1]  [2]   [3]    [4][5][6]     [7][8][9]     [10]
내용  : 주소  len  0x0C  srcID   메인 RPM      테일 RPM      CRC
크기  :                  1       S24 big-end   S24 big-end
```

- 현재 코드는 `[3]`(srcID)과 `[4..6]`만 읽습니다. `[7..9]`를 읽도록 추가하면 됩니다.
- 길이 검사 `index + len > telemetryRxBuffer[1] + 1`: `7 + 3 = 10 ≤ 9 + 1` 이므로 통과합니다. **값이 하나뿐인 RPM 프레임**(len=6)은 `7+3 > 7`로 자동 거부되어 `RPM2`가 갱신되지 않습니다(테스트로 확인).
- 새 열거형 `TELEM_CRSF_RPM_2`를 `TELEM_CRSF_LAST` **바로 앞**에 추가했으므로 기존 번호가 밀리지 않습니다(저장된 모델 파일 호환).
- `TELEMETRY_GetNumTelemSrc()`가 `TELEM_CRSF_LAST-1`을 반환하므로 메인 화면 박스 소스 목록에도 자동으로 나타납니다. 알람 목록에서는 `GetMaxValue==0`이라 RPM1처럼 제외됩니다.

#### (b) Flight Mode 전체 문자열 — `0x21` 프레임

```
index : [0]  [1]  [2]   [3] … [len]          [len+1]
내용  : 주소 len  0x21  "GPS-RESCUE*\0"      CRC
```

Rotorflight가 만드는 문자열은 `"<모드><무장표시>"`이며 무장 표시는 무장 시 `*`, 아니면 공백입니다.

| Rotorflight 모드 | 길이 | 현재(4자) | 문제 |
|---|---|---|---|
| NORMAL, ANGLE, HORIZON, RESCUE | 5~7 | `NORM`, `ANGL`, `HORI`, `RESC` | 무장 `*` 소실 |
| FAILSAFE | 8 | `FAIL` | |
| DISABLED | 8 | `DISA` | |
| GPS-WAIT / GPS-RESCUE | 8 / 10 | **둘 다 `GPS-`** | **서로 구별 불가** |

- 현재 코드는 `memcpy(&value, &buf[3], 4)`로 **프레임 길이를 보지 않고** 4바이트를 복사합니다(짧은 문자열이면 이전 프레임의 찌꺼기를 읽음).
- 수정: 페이로드 길이 `len-2` 안에서 NUL/비정상 문자 전까지 최대 15자를 `Telemetry.fmode[16]`에 저장합니다.
- **화면 갱신 감지**: 화면과 메인 박스는 `value[]`가 바뀌어야 다시 그립니다. 문자열 전체를 값으로 쓸 수 없으므로 `value[TELEM_CRSF_FLIGHT_MODE]`를 **문자열이 바뀔 때마다 1씩 증가하는 카운터**(`& 0x3fff`)로 바꿨습니다. `TELEMETRY_GetValue()`가 하위 15비트가 `0x7fff`인 값을 0으로 취급하기 때문에 이를 피하려는 마스크입니다. 프레임이 올 때마다 `set_telemetry()`는 호출되므로 "최근 수신" 판정(2초)은 그대로 동작합니다.
- **인터럽트 경합**: 디코딩은 `CLOCK_RunOnce` 콜백, 화면은 메인 루프입니다. 문자열을 먼저 쓰고 카운터를 나중에 올리므로, 화면이 중간 상태를 읽어도 카운터가 올라가는 순간 다시 그려 **최대 1프레임 내에 복구**됩니다.

---

## 5. 화면 설계

### 5.1 배치 원칙

- **유사 항목은 가깝게**: 열 A = 수신 링크, 열 B = 송신 링크 + GPS, 열 C = 기체(전원 → 고도 → 회전 → 온도).
- **긴 글자는 하단**: Flight Mode는 하단 전체 폭 한 줄(`y=200`, 값 폭 240).
- 하단 `y=222`는 비워 둡니다. 앞으로 긴 항목이 생기면 두 번째 줄로 쓰면 됩니다(`222+18=240`, 화면 안).

### 5.2 최종 모니터 (좌표는 320×240 기준)

```
 x=15        x=60   x=115       x=160    x=214      x=256
┌──────────────────────────────────────────────────────────────┐
│ (헤더)                                                         │ y<40
├──────────────────────────────────────────────────────────────┤
│ rxRSSI1: -55D │ txRSSI: -62D │ Volt:   22.2V                  │ y=40
│ rxRSSI2: -60D │ Power:  25MW │ Curr:   12.5A                  │ y=60
│ rxQual:  100% │ txSNR:    7D │ Alt:    12.30m                 │ y=80
│ rxSNR:     8D │ txQual:  98% │ Vario:  -1.25s                 │ y=100
│ RFMode:    4  │              │ RPM1:   1800                   │ y=120
│               │ GSpd:  36.0k │ RPM2:   9000     ← 테일 RPM     │ y=128/140
│               │ Sats:     9  │ TEMP1:   42C                   │ y=148/160
│               │ GAlt:   100m │                                │ y=168
│                                                                │
│ FMode: GPS-RESCUE*                                  ← 전체 문자열 │ y=200
│ (예비 한 줄)                                                    │ y=222
└──────────────────────────────────────────────────────────────┘
```

| 영역 | 항목 | 라벨 x / 폭 | 값 x / 폭 | y |
|---|---|---|---|---|
| 열 A | rxRSSI1 · rxRSSI2 · rxQual · rxSNR · **RFMode** | 15 / 40 | 60 / 40 (RFMode 50) | 40 · 60 · 80 · 100 · **120** |
| 열 B | txRSSI · Power · txSNR · txQual | 115 / 40 | 160 / **50** | 40 · 60 · 80 · 100 |
| 열 B 하단 | **GSpd · Sats · GAlt** | 115 / 40 | 160 / 50 | **128 · 148 · 168** |
| 열 C | Volt · Curr · Alt · Vario · RPM1 · **RPM2** · TEMP1 | **214** / 40 | **256 / 58** | 40 … 160 (20 간격) |
| 하단 | **FMode** | 15 / 50 | 70 / **240** | **200** |

- 열 C 값 폭을 40→58로 넓혔습니다. 기존 `Alt`/`Vario`/`RPM1`/`TEMP1`은 폭 40인데 `-12.34s`, `123.45m`는 7자라 15px 글꼴에서 잘릴 가능성이 있습니다.
- 열 B 값 폭을 40→50으로 넓혀 GPS 축약 문자열(`123.4k`)을 수용합니다. 열 B 값의 오른쪽 끝은 210, 열 C 라벨 시작은 214로 겹치지 않습니다(호스트 테스트의 겹침 검사로 확인).
- 배열 앞 8칸(링크 통계)의 **순서는 유지**했습니다. 기존 호스트 테스트가 인덱스 0~7을 링크 통계로 가정합니다.

### 5.3 스크롤이 필요한가?

- 총 **20칸**입니다. `struct telemtest_obj`는 `label[31]`, `value[31]`을 갖고 있어 용량이 충분합니다.
- 세로로 쓰는 범위는 `y=40 … 218`이며 240을 넘지 않습니다. **모든 항목이 한 화면에 들어가므로 스크롤은 넣지 않았습니다.**
- 스크롤은 "항목이 많다면" 조건부 요구였고 조건이 성립하지 않습니다. 이후 항목이 8칸 이상 늘면 `guiScrollable_t`(타이머 페이지가 사용)로 행 단위 스크롤을 쓰는 것이 맞습니다. 메인 화면 박스 소스 목록과 알람 목록은 **텍스트 선택 방식**이라 항목이 늘어도 위/아래 키로 순환하므로 별도 작업이 필요 없습니다.

### 5.4 글자 수 제한 규칙

| 표시 위치 | 규칙 | 구현 |
|---|---|---|
| **텔레메트리 모니터** (`TELEMETRY_GetMonitorStr`) | Flight Mode **전체**(최대 11자). 끝 공백만 제거 | `_crsf_fmode_str(str, 0)` |
| **메인 화면 박스** (`TELEMETRY_GetValueStr`) | **7자**로 제한. 무장 표시 `*`는 **항상 유지** | `_crsf_fmode_str(str, CRSF_FMODE_BOX_LEN)` |

제한 7자는 `NORMAL*`이 정확히 들어가는 길이입니다. 실제 변환 결과(테스트 통과):

| 수신 문자열 | 모니터 | 메인 박스(7자) |
|---|---|---|
| `NORMAL*` / `NORMAL ` | `NORMAL*` / `NORMAL` | `NORMAL*` / `NORMAL` |
| `ANGLE*` | `ANGLE*` | `ANGLE*` |
| `HORIZON*` / `HORIZON ` | `HORIZON*` / `HORIZON` | `HORIZO*` / `HORIZON` |
| `RESCUE*` | `RESCUE*` | `RESCUE*` |
| `FAILSAFE*` / `FAILSAFE ` | `FAILSAFE*` / `FAILSAFE` | `FAILSA*` / `FAILSAF` |
| `GPS-WAIT ` | `GPS-WAIT` | `GPS-WAI` |
| `GPS-RESCUE*` / `GPS-RESCUE ` | `GPS-RESCUE*` / `GPS-RESCUE` | `GPS-RE*` / `GPS-RES` |
| `DISABLED ` | `DISABLED` | `DISABLE` |

메인 박스는 기본 글꼴이 `18bold`(작은 박스)이므로 폭이 모자라면 `telemetry.h`의 `CRSF_FMODE_BOX_LEN`을 6 또는 5로 줄이면 됩니다(코드 수정은 이 한 줄). **`GPS-WAIT`과 `GPS-RESCUE`가 구분되려면 최소 5자**(`GPS-W` / `GPS-R`)가 필요합니다.

### 5.5 GPS 축약 문자열

기본 `TELEMETRY_GetValueStrByValue()`의 GPS 문자열은 `36.000km/h`, `100.000m`처럼 길어 모니터 칸에 맞지 않습니다. 모니터 전용 함수 `TELEMETRY_GetMonitorStr()`에서만 축약합니다. **메인 화면 등 기존 경로는 건드리지 않습니다.**

| 항목 | 단위 설정 | 형식 | 예 |
|---|---|---|---|
| GSpd | 미터법 | 0.1 km/h, 단위 `k` | `36.0k` |
| GSpd | 피트 설정 | 0.1 mph, 단위 `p` | `22.3p` |
| GAlt | 미터법 | 0.1 m | `12.3m` (100 m 이상은 `100m`) |
| GAlt | 피트 설정 | 0.1 ft, 단위 `'` | `328'` |
| Sats | — | 정수 | `9` |

> `_get_value_str()`은 값이 커지면(소수점 포함 4자리 이상) 소수 자리를 버립니다. 그래서 `100.0m`이 아니라 `100m`로 표시됩니다. 칸 폭을 줄여 주는 기존 동작입니다.

---

## 6. FC(Rotorflight) 설정

CLI에서 확인합니다.

```text
get crsf_telemetry_mode      # NATIVE 여야 함 (master 기본값은 CUSTOM)
get telemetry_sensors
```

| 보려는 항목 | 선택할 센서 ID |
|---|---|
| Volt, Curr | `BATTERY` 2 |
| Alt, Vario, GAlt | `ALTITUDE` 58 |
| GSpd, Sats | `GPS` 72 (`USE_GPS` 빌드, GPS 기능 활성 필요) |
| Flight Mode | `FLIGHT_MODE` 89 |
| RPM1, RPM2 | `RPM` 108 |
| TEMP1 | `TEMP` 109 |
| (불필요) | `ATTITUDE` 64 — Pitch/Roll/Yaw를 버렸으므로 **끄면 전송 대역을 아낄 수 있음** |

- GPS 프레임에는 위도·경도·진행방향이 함께 실려 오지만 Devo8S는 이 값들을 저장만 하고 표시하지 않습니다.
- Rotorflight는 센서를 순환하며 한 번에 한 프레임씩 보냅니다(기본 요청 간격 100 ms). 선택한 센서가 많을수록 한 바퀴가 길어지므로 모니터 값은 대략 1초 안팎의 주기로 갱신된다고 보면 됩니다(링크 속도에 따라 달라지는 추정치이며 실측하지 않았습니다).

---

## 7. 구현 코드 (실제로 적용·검증한 변경분)

저장소 `06fe45f`에 아래 변경을 적용하고 `sh utils/test_crsf.sh`를 실행해 **통과**를 확인했습니다. 각 블록은 `git diff -U2` 출력이며 `+`가 추가, `-`가 삭제입니다. `[NEW]`/`[CHG]` 주석은 코드에 그대로 들어 있습니다.

### 7.1 `src/telemetry.h` — 열거형, 버퍼, 함수 선언

```diff
diff --git a/src/telemetry.h b/src/telemetry.h
index 3970cc5..bf078bf 100644
--- a/src/telemetry.h
+++ b/src/telemetry.h
@@ -199,7 +199,12 @@ typedef enum {
     TELEM_CRSF_VTX_PITCTRL,
     TELEM_CRSF_VTX_PITSW,
+    TELEM_CRSF_RPM_2,           // [NEW] 0x0C 두 번째 값 = 테일 로터 RPM
     TELEM_CRSF_LAST
 } crossfire_telem_t;
 
+/* [NEW] Flight Mode 전체 문자열 보관 (Rotorflight 최대 "GPS-RESCUE*" = 11자) */
+#define CRSF_FMODE_BUF      16   // 15자 + NUL
+#define CRSF_FMODE_BOX_LEN  7    // 메인 화면 박스에 표시할 최대 글자 수
+
 
 #define MAX4(A,B,C,D) (((A)>(B))?((A)>(C))?((A)>(D))?(A):(D):((C)>(D))?(C):(D):((B)>(C))?((B)>(D))?(B):(D):((C)>(D))?(C):(D))
@@ -243,4 +248,5 @@ struct gps {
 struct Telemetry {
     struct gps gps;
+    char fmode[CRSF_FMODE_BUF];   // [NEW] CRSF 0x21 전체 문자열
     s32 value[TELEM_VALS];
     u16 capabilities;
@@ -385,4 +391,5 @@ s32 _TELEMETRY_GetValue(struct Telemetry *t, int idx);
 const char * TELEMETRY_GetValueStr(char *str, int idx);
 const char * TELEMETRY_GetValueStrByValue(char *str, int idx, s32 value);
+const char * TELEMETRY_GetMonitorStr(char *str, int idx);   // [NEW] 모니터 전용(FMode 전체, GPS 축약)
 const char * TELEMETRY_Name(char *str, int idx);
 const char * TELEMETRY_ShortName(char *str, int idx);
```

- `TELEM_CRSF_RPM_2`는 `TELEM_CRSF_LAST` 직전이라 기존 번호가 그대로입니다. 컴파일해서 확인한 값: `TELEM_CRSF_LAST=38`, `TELEM_VALS=70`(DSM 기준이라 변하지 않음), GPS 번호는 70~76(`GPS_ALT=72`, `GPS_SPEED=73`, `GPS_SATCOUNT=75`)이라 `u8 source`에 들어갑니다.
- `struct Telemetry`가 16바이트 커집니다. 모니터 페이지가 한 벌 복사본(`tp->telem`)을 갖고 있으므로 페이지 메모리도 16바이트 늘 수 있습니다. 실기 빌드 후 `get_mem_usage.pl` 등으로 RAM 여유를 확인하세요.

### 7.2 `src/protocol/crsf_uart.c` — 디코딩 (경우 ②의 핵심)

```diff
diff --git a/src/protocol/crsf_uart.c b/src/protocol/crsf_uart.c
index 571565a..2c07a2c 100644
--- a/src/protocol/crsf_uart.c
+++ b/src/protocol/crsf_uart.c
@@ -489,7 +489,22 @@ static void processCrossfireTelemetryFrame()
       break;
 
-    case TYPE_FLIGHT_MODE:  // string - save first four bytes for now
-      memcpy(&value, &telemetryRxBuffer[3], 4);
-      set_telemetry(TELEM_CRSF_FLIGHT_MODE, value);
+    case TYPE_FLIGHT_MODE:  // NUL 로 끝나는 문자열. 전체를 Telemetry.fmode 에 저장
+      {
+        char buf[CRSF_FMODE_BUF];
+        u8 n = (telemetryRxBuffer[1] >= 2) ? telemetryRxBuffer[1] - 2 : 0;  // payload = [3 .. len]
+        u8 k = 0;
+        while (k < n && k < CRSF_FMODE_BUF - 1) {
+          u8 c = telemetryRxBuffer[3 + k];
+          if (c < 0x20 || c > 0x7e) break;                // NUL 또는 비정상 문자에서 종료
+          buf[k++] = (char)c;
+        }
+        buf[k] = 0;
+        value = Telemetry.value[TELEM_CRSF_FLIGHT_MODE];  // 변경 카운터 (화면 갱신 감지용)
+        if (strcmp(buf, Telemetry.fmode) != 0) {
+          memcpy(Telemetry.fmode, buf, k + 1);            // 문자열 먼저, 카운터는 나중에
+          value = (value + 1) & 0x3fff;                   // 0x7fff 패턴 회피
+        }
+        set_telemetry(TELEM_CRSF_FLIGHT_MODE, value);
+      }
       break;
 
@@ -538,4 +553,6 @@ static void processCrossfireTelemetryFrame()
       if (getCrossfireTelemetryValue(4, &value, 3))
         set_telemetry(TELEM_CRSF_RPM_1, value);
+      if (getCrossfireTelemetryValue(7, &value, 3))      // [NEW] 두 번째 값 = 테일 RPM
+        set_telemetry(TELEM_CRSF_RPM_2, value);
       break;
 
```

### 7.3 `src/telemetry/telem_crsf.c` — 문자열·이름·단위

```diff
diff --git a/src/telemetry/telem_crsf.c b/src/telemetry/telem_crsf.c
index aaa46a8..37fe354 100644
--- a/src/telemetry/telem_crsf.c
+++ b/src/telemetry/telem_crsf.c
@@ -60,4 +60,24 @@ static char *vtx_pitmode[] = { "Off", "On" };
 static char *vtx_pmcontrol[] = { "Off", "On", "SW", "FS" };
 
+// [NEW] Flight Mode 문자열. maxlen==0 이면 전체, 아니면 maxlen 글자로 제한.
+// 끝의 공백은 버리고, 무장 표시 '*' 는 잘리지 않도록 항상 마지막에 유지한다.
+//   "NORMAL*"->"NORMAL*"  "HORIZON*"->"HORIZO*"  "GPS-RESCUE "->"GPS-RES"(maxlen 7)
+static void _crsf_fmode_str(char *str, u8 maxlen)
+{
+    const char *src = Telemetry.fmode;
+    int len = strlen(src);
+    char arm = 0;
+    while (len > 0 && src[len-1] == ' ') len--;
+    if (len > 0 && src[len-1] == '*') { arm = '*'; len--; }
+    while (len > 0 && src[len-1] == ' ') len--;
+    if (maxlen) {
+        int room = maxlen - (arm ? 1 : 0);
+        if (len > room) len = room;
+    }
+    memcpy(str, src, len);
+    if (arm) str[len++] = arm;
+    str[len] = 0;
+}
+
 const char * _crsf_str_by_value(char *str, u8 telem, s32 value)
 {
@@ -68,6 +88,6 @@ const char * _crsf_str_by_value(char *str, u8 telem, s32 value)
     case TELEM_CRSF_RX_RSSI1:
     case TELEM_CRSF_RX_RSSI2: _get_value_str(str, value, 0, 'D'); break;        // DB
-    case TELEM_CRSF_FLIGHT_MODE: memcpy(str, &value, 4); str[4]=0; break;       // ascii value
-    case TELEM_CRSF_RF_MODE:
+    case TELEM_CRSF_FLIGHT_MODE: (void)value; _crsf_fmode_str(str, CRSF_FMODE_BOX_LEN); break;  // [CHG] 전체 문자열 중 앞 N자
+    case TELEM_CRSF_RF_MODE: _get_value_str(str, value, 0, '\0'); break;        // [CHG] 모드 번호(%가 아님)
     case TELEM_CRSF_RX_ANTENNA:
     case TELEM_CRSF_RX_RSSI_PERC:
@@ -96,5 +116,6 @@ const char * _crsf_str_by_value(char *str, u8 telem, s32 value)
     case TELEM_CRSF_AIRSPEED: _get_value_str(str, value, 0, 'k'); break;        // km/h
     case TELEM_CRSF_RPM_SRC: _get_value_str(str, value, 0, '\0'); break;
-    case TELEM_CRSF_RPM_1: _get_value_str(str, value, 0, '\0'); break;          // rpm
+    case TELEM_CRSF_RPM_1:
+    case TELEM_CRSF_RPM_2: _get_value_str(str, value, 0, '\0'); break;          // rpm
     case TELEM_CRSF_TEMP_SRC: _get_value_str(str, value, 0, '\0'); break;
     case TELEM_CRSF_TEMP_1: _get_value_str(str, value, 0, 'C'); break;          // celsius
@@ -144,4 +165,5 @@ const char * _crsf_short_name(char *str, u8 telem)
     case TELEM_CRSF_RPM_SRC: strcpy(str, _tr("RPMsrc")); break;
     case TELEM_CRSF_RPM_1: strcpy(str, _tr("RPM1")); break;
+    case TELEM_CRSF_RPM_2: strcpy(str, _tr("RPM2")); break;
     case TELEM_CRSF_TEMP_SRC: strcpy(str, _tr("TmpSrc")); break;
     case TELEM_CRSF_TEMP_1: strcpy(str, _tr("TEMP1")); break;
@@ -170,4 +192,5 @@ const char * _crsf_name(char *str, u8 telem)
     case TELEM_CRSF_AIRSPEED: strcpy(str, _tr("Air Speed")); break;
     case TELEM_CRSF_TEMP_SRC: strcpy(str, _tr("Temp Src")); break;
+    case TELEM_CRSF_RPM_2: strcpy(str, _tr("Tail RPM")); break;
     case TELEM_CRSF_VTX_SRC: strcpy(str, _tr("Vtx Source")); break;
     case TELEM_CRSF_VTX_PITCTRL: strcpy(str, _tr("Pit Ctrl")); break;
```

### 7.4 `src/telemetry.c` — 모니터 전용 문자열, GPS 짧은 이름

```diff
diff --git a/src/telemetry.c b/src/telemetry.c
index 3e460e4..1b2b6c8 100644
--- a/src/telemetry.c
+++ b/src/telemetry.c
@@ -236,4 +236,37 @@ const char * TELEMETRY_GetValueStr(char *str, int idx)
 }
 
+// [NEW] Telemetry monitor 전용 문자열.
+//  - CRSF Flight Mode : 전체 문자열(최대 11자)
+//  - GPS 속도 : 0.1 단위 'k'(km/h) 또는 'p'(mph),  GPS 고도 : 0.1 단위 m 또는 ft
+//  - 그 밖의 항목 : 기존 TELEMETRY_GetValueStr 와 동일
+const char * TELEMETRY_GetMonitorStr(char *str, int idx)
+{
+    s32 value;
+    switch (idx) {
+    case TELEM_GPS_SPEED:                       // 내부 단위 mm/s
+        value = TELEMETRY_GetValue(idx);
+        if (Transmitter.telem & TELEMUNIT_FEET)
+            _get_value_str(str, (s32)((int64_t)value * 2237 / 100000), 1, 'p');
+        else
+            _get_value_str(str, (s32)((int64_t)value * 36 / 1000), 1, 'k');
+        return str;
+    case TELEM_GPS_ALT:                         // 내부 단위 mm
+        value = TELEMETRY_GetValue(idx);
+        if (Transmitter.telem & TELEMUNIT_FEET)
+            _get_value_str(str, (s32)((int64_t)value * 328 / 10000), 1, '\'');
+        else
+            _get_value_str(str, value / 100, 1, 'm');
+        return str;
+    default:
+#if HAS_EXTENDED_TELEMETRY
+        if (TELEMETRY_Type() == TELEM_CRSF && idx == TELEM_CRSF_FLIGHT_MODE) {
+            _crsf_fmode_str(str, 0);
+            return str;
+        }
+#endif
+        return TELEMETRY_GetValueStr(str, idx);
+    }
+}
+
 const char * TELEMETRY_Name(char *str, int idx)
 {
@@ -254,6 +287,6 @@ const char * TELEMETRY_ShortName(char *str, int idx)
         case TELEM_GPS_LONG:    strcpy(str, _tr("Longitude")); break;
         case TELEM_GPS_LAT:     strcpy(str, _tr("Latitude")); break;
-        case TELEM_GPS_ALT:     strcpy(str, _tr("Altitude")); break;
-        case TELEM_GPS_SPEED:   strcpy(str, _tr("Speed")); break;
+        case TELEM_GPS_ALT:     strcpy(str, _tr("GAlt")); break;    // [CHG] 모니터 폭에 맞춘 약어
+        case TELEM_GPS_SPEED:   strcpy(str, _tr("GSpd")); break;    // [CHG]
         case TELEM_GPS_TIME:    strcpy(str, _tr("Time")); break;
         case TELEM_GPS_SATCOUNT:strcpy(str, _tr("Sats")); break;
```

- `TELEMETRY_ShortName()`의 GPS 라벨을 `Speed`→`GSpd`, `Altitude`→`GAlt`로 바꿨습니다(라벨 폭 40px 대응). 이 이름은 GPS 번호가 메인 화면·알람 목록 범위(`1..TELEM_VALS-1`) 밖이라 **모니터 이외에서 쓰이지 않습니다.**
- 번역 파일(`internal-storage/language`)에 `GSpd`, `GAlt`, `RPM2`, `Tail RPM`이 없어도 `_tr()`은 원문을 그대로 반환합니다.

### 7.5 `src/pages/common/_telemtest_page.c` — 값 표시 함수 교체

```diff
diff --git a/src/pages/common/_telemtest_page.c b/src/pages/common/_telemtest_page.c
index 14787e4..e2eff88 100644
--- a/src/pages/common/_telemtest_page.c
+++ b/src/pages/common/_telemtest_page.c
@@ -33,5 +33,5 @@ static const char *telem_cb(guiObject_t *obj, const void *data)
     (void)obj;
     long val = (long)data;
-    return TELEMETRY_GetValueStr(tempstring, val);
+    return TELEMETRY_GetMonitorStr(tempstring, val);   // [CHG] FMode 전체 / GPS 축약
 }
 
```

### 7.6 `src/pages/320x240x16/telemtest_page.c` — 레이아웃

```diff
diff --git a/src/pages/320x240x16/telemtest_page.c b/src/pages/320x240x16/telemtest_page.c
index e04e81e..de0e234 100644
--- a/src/pages/320x240x16/telemtest_page.c
+++ b/src/pages/320x240x16/telemtest_page.c
@@ -56,25 +56,30 @@ const struct telem_layout frsky_layout[] = {
 };
 const struct telem_layout crsf_layout[] = {
-    // 링크 통계(수신기 측)
+    // ── 열 A : 링크 통계(수신기 측) ─ 배열 앞 8칸 순서는 호스트 테스트가 가정하므로 유지
     {{15, 40, 40, 18}, {60, 40, 40, 18}, TELEM_CRSF_RX_RSSI1},
     {{15, 60, 40, 18}, {60, 60, 40, 18}, TELEM_CRSF_RX_RSSI2},
     {{15, 80, 40, 18}, {60, 80, 40, 18}, TELEM_CRSF_RX_QUALITY},
     {{15, 100, 40, 18}, {60, 100, 40, 18}, TELEM_CRSF_RX_SNR},
-    // 링크 통계(송신기 측)
-    {{115, 40, 40, 18}, {160, 40, 40, 18}, TELEM_CRSF_TX_RSSI},
-    {{115, 60, 40, 18}, {160, 60, 40, 18}, TELEM_CRSF_TX_POWER},
-    {{115, 80, 40, 18}, {160, 80, 40, 18}, TELEM_CRSF_TX_SNR},
-    {{115, 100, 40, 18}, {160, 100, 40, 18}, TELEM_CRSF_TX_QUALITY},
-    // 배터리
-    {{210, 40, 40, 18}, {253, 40, 40, 18}, TELEM_CRSF_BATT_VOLTAGE},
-    {{210, 60, 43, 18}, {253, 60, 55, 18}, TELEM_CRSF_BATT_CURRENT},
-    // 비행 모드
-    {{210, 80, 43, 18}, {253, 80, 55, 18}, TELEM_CRSF_FLIGHT_MODE},
-    // 고도 / 변속도
-    {{210, 100, 40, 18}, {253, 100, 40, 18}, TELEM_CRSF_ALTITUDE},
-    {{210, 120, 40, 18}, {253, 120, 40, 18}, TELEM_CRSF_VERTSPD},
-    // 회전수 / 온도
-    {{210, 140, 40, 18}, {253, 140, 40, 18}, TELEM_CRSF_RPM_1},
-    {{210, 160, 40, 18}, {253, 160, 40, 18}, TELEM_CRSF_TEMP_1},
+    // ── 열 B : 링크 통계(송신기 측)
+    {{115, 40, 40, 18}, {160, 40, 50, 18}, TELEM_CRSF_TX_RSSI},
+    {{115, 60, 40, 18}, {160, 60, 50, 18}, TELEM_CRSF_TX_POWER},
+    {{115, 80, 40, 18}, {160, 80, 50, 18}, TELEM_CRSF_TX_SNR},
+    {{115, 100, 40, 18}, {160, 100, 50, 18}, TELEM_CRSF_TX_QUALITY},
+    // ── 열 C : 기체(FC) 값 - 배터리 → 고도 → 회전수 → 온도 순으로 인접 배치
+    {{214, 40, 40, 18}, {256, 40, 58, 18}, TELEM_CRSF_BATT_VOLTAGE},
+    {{214, 60, 40, 18}, {256, 60, 58, 18}, TELEM_CRSF_BATT_CURRENT},
+    {{214, 80, 40, 18}, {256, 80, 58, 18}, TELEM_CRSF_ALTITUDE},
+    {{214, 100, 40, 18}, {256, 100, 58, 18}, TELEM_CRSF_VERTSPD},
+    {{214, 120, 40, 18}, {256, 120, 58, 18}, TELEM_CRSF_RPM_1},
+    {{214, 140, 40, 18}, {256, 140, 58, 18}, TELEM_CRSF_RPM_2},      // [NEW] 테일 RPM
+    {{214, 160, 40, 18}, {256, 160, 58, 18}, TELEM_CRSF_TEMP_1},
+    // ── 열 A 하단 : RF 모드(링크 통계 0x14 의 6번째 값)
+    {{15, 120, 40, 18}, {60, 120, 50, 18}, TELEM_CRSF_RF_MODE},       // [NEW]
+    // ── 열 B 하단 : GPS (위도/경도/진행방향은 제외)
+    {{115, 128, 40, 18}, {160, 128, 50, 18}, TELEM_GPS_SPEED},        // [NEW]
+    {{115, 148, 40, 18}, {160, 148, 50, 18}, TELEM_GPS_SATCOUNT},     // [NEW]
+    {{115, 168, 40, 18}, {160, 168, 50, 18}, TELEM_GPS_ALT},          // [NEW]
+    // ── 하단 전체 폭 : 긴 문자열 항목(Flight Mode 전체)
+    {{15, 200, 50, 18}, {70, 200, 240, 18}, TELEM_CRSF_FLIGHT_MODE},  // [CHG] 열 C → 하단 이동
     {{0, 0, 0, 0}, {0, 0, 0, 0}, 0},
 };
```

`GAlt`를 빼려면 `TELEM_GPS_ALT` 줄 한 개만 지우면 됩니다.

### 7.7 `utils/test_crsf.c` — 호스트 테스트 보강

```diff
diff --git a/utils/test_crsf.c b/utils/test_crsf.c
index f3aa9f2..362cdfb 100644
--- a/utils/test_crsf.c
+++ b/utils/test_crsf.c
@@ -443,8 +443,94 @@ static void test_link_loss(void)
 }
 
+static void feed_fmode(const char *text)
+{
+    u8 f[32];
+    u8 n = (u8)strlen(text) + 1;                   // NUL 포함 (Rotorflight 동작)
+    f[0] = ADDR_RADIO; f[1] = n + 2; f[2] = TYPE_FLIGHT_MODE;
+    memcpy(&f[3], text, n);
+    memcpy(telemetryRxBuffer, f, 3 + n);
+    processCrossfireTelemetryFrame();
+}
+
+static void test_missing_items(void)
+{
+    char s[32];
+    memset(&Telemetry, 0, sizeof Telemetry);
+    TELEMETRY_SetType(TELEM_CRSF);
+
+    // 테일 RPM : 메인 1800 / 테일 9000
+    const u8 rpm[] = {ADDR_RADIO, 9, TYPE_RPM, 0, 0,7,8, 0,0x23,0x28};
+    memcpy(telemetryRxBuffer, rpm, sizeof rpm);
+    processCrossfireTelemetryFrame();
+    assert(TELEMETRY_IsUpdated(TELEM_CRSF_RPM_2));
+    assert(!strcmp(TELEMETRY_GetValueStr(s, TELEM_CRSF_RPM_2), "9000"));
+    assert(!strcmp(TELEMETRY_ShortName(s, TELEM_CRSF_RPM_2), "RPM2"));
+    // 값이 하나뿐인 RPM 프레임이면 RPM2 는 건드리지 않는다
+    Telemetry.value[TELEM_CRSF_RPM_2] = 123;
+    const u8 rpm1[] = {ADDR_RADIO, 6, TYPE_RPM, 0, 0,7,8};
+    memcpy(telemetryRxBuffer, rpm1, sizeof rpm1);
+    processCrossfireTelemetryFrame();
+    assert(Telemetry.value[TELEM_CRSF_RPM_2] == 123);
+
+    // Flight Mode 전체 문자열 + 메인 박스용 제한
+    feed_fmode("GPS-RESCUE*");
+    assert(!strcmp(Telemetry.fmode, "GPS-RESCUE*"));
+    assert(!strcmp(TELEMETRY_GetMonitorStr(s, TELEM_CRSF_FLIGHT_MODE), "GPS-RESCUE*"));
+    assert(!strcmp(TELEMETRY_GetValueStr(s, TELEM_CRSF_FLIGHT_MODE), "GPS-RE*"));
+    s32 v1 = Telemetry.value[TELEM_CRSF_FLIGHT_MODE];
+    feed_fmode("GPS-RESCUE*");                      // 같은 문자열 → 카운터 유지
+    assert(Telemetry.value[TELEM_CRSF_FLIGHT_MODE] == v1);
+    feed_fmode("GPS-WAIT ");                        // 앞 4자가 같아도 변화 감지
+    assert(Telemetry.value[TELEM_CRSF_FLIGHT_MODE] != v1);
+    assert(!strcmp(TELEMETRY_GetMonitorStr(s, TELEM_CRSF_FLIGHT_MODE), "GPS-WAIT"));
+    feed_fmode("NORMAL*");
+    assert(!strcmp(TELEMETRY_GetValueStr(s, TELEM_CRSF_FLIGHT_MODE), "NORMAL*"));
+    feed_fmode("NORMAL ");
+    assert(!strcmp(TELEMETRY_GetValueStr(s, TELEM_CRSF_FLIGHT_MODE), "NORMAL"));
+    feed_fmode("HORIZON*");
+    assert(!strcmp(TELEMETRY_GetValueStr(s, TELEM_CRSF_FLIGHT_MODE), "HORIZO*"));
+    // 프레임이 짧거나 NUL 이 없어도 버퍼를 넘지 않는다
+    u8 junk[40] = {ADDR_RADIO, 38, TYPE_FLIGHT_MODE};
+    memset(&junk[3], 'A', 37);
+    memcpy(telemetryRxBuffer, junk, sizeof junk);
+    processCrossfireTelemetryFrame();
+    assert(strlen(Telemetry.fmode) == CRSF_FMODE_BUF - 1);
+    const u8 empty[] = {ADDR_RADIO, 2, TYPE_FLIGHT_MODE};
+    memcpy(telemetryRxBuffer, empty, sizeof empty);
+    processCrossfireTelemetryFrame();
+    assert(Telemetry.fmode[0] == 0);
+
+    // RF Mode 는 % 단위가 아니라 번호
+    const u8 link[] = {ADDR_RADIO, 12, TYPE_LINK, 55, 60, 100, 8, 0, 4, 2, 62, 98, 7};
+    memcpy(telemetryRxBuffer, link, sizeof link);
+    processCrossfireTelemetryFrame();
+    assert(!strcmp(TELEMETRY_GetValueStr(s, TELEM_CRSF_RF_MODE), "4"));
+
+    // GPS 축약 문자열 : 36 km/h, 100 m, 위성 9
+    const u8 gps[] = {ADDR_RADIO, 17, TYPE_GPS, 0,0,0,0, 0,0,0,0,
+                      0x01,0x68, 0x88,0xb8, 0x04,0x4c, 9};
+    memcpy(telemetryRxBuffer, gps, sizeof gps);
+    processCrossfireTelemetryFrame();
+    Transmitter.telem = 0;
+    assert(!strcmp(TELEMETRY_GetMonitorStr(s, TELEM_GPS_SPEED), "36.0k"));
+    assert(!strcmp(TELEMETRY_GetMonitorStr(s, TELEM_GPS_ALT), "100m"));
+    assert(!strcmp(TELEMETRY_GetMonitorStr(s, TELEM_GPS_SATCOUNT), "9"));
+    assert(TELEMETRY_IsUpdated(TELEM_GPS_SPEED) && TELEMETRY_IsUpdated(TELEM_GPS_SATCOUNT));
+
+    // 모니터 : 20칸이 겹치지 않고 화면 안에 들어가는지(GUI_CreateLabelBox 훅이 검사)
+    telem_box_count = 0;
+    rpm_boxes = 0;
+    Telemetry.value[TELEM_CRSF_RPM_1] = 1800;
+    check_telem_boxes = 1;
+    PAGE_TelemtestInit(0);
+    check_telem_boxes = 0;
+    assert(telem_box_count == 40);                  // 라벨 20 + 값 20
+}
+
 int main(void)
 {
     test_calibration();
     test_sensor_units();
+    test_missing_items();
     test_link_loss();
     test_freshness();
```

실행:

```sh
sh utils/test_crsf.sh
# CRSF, telemetry and battery tests passed
```

이 테스트가 확인하는 것: 테일 RPM `9000` 디코딩, 값 1개짜리 RPM 프레임에서 `RPM2` 불변, Flight Mode 전체 문자열·7자 제한·무장 표시 유지·같은 문자열 재수신 시 카운터 불변·앞 4자가 같은 `GPS-RESCUE*` → `GPS-WAIT` 변화 감지, 비정상 길이 프레임(오버플로 없음), `RFMode`의 단위, GPS 축약 문자열, 모니터 20칸(라벨+값 40개)의 화면 이탈·겹침 없음.

---

## 8. 적용 후 확인 절차

1. `sh utils/test_crsf.sh` — 통과 확인.
2. 평소 빌드(`dmake` 계열)로 펌웨어 빌드 → RAM/Flash 증가량 확인.
3. FC를 `NATIVE`, 센서 `2, 58, 72, 89, 108, 109`로 설정.
4. Devo8S에서 모니터를 열어 확인
   - `RPM2`가 헤드 스피드와 별도로 갱신되는가 (테일 RPM = 메인 × 기어비)
   - 무장/해제 시 `FMode` 끝의 `*`가 켜지고 꺼지는가
   - `GPS-WAIT` → 위성 고정 → `NORMAL`로 바뀌는가 (GPS 사용 시)
   - `GSpd`, `Sats`가 지상에서 갱신되는가
   - `RFMode`에 `%`가 붙지 않는가
5. 메인 화면 설정에서 Big/Small-box 소스에 `Flight Mode`, `RPM2`가 나타나는지, 7자로 잘려 폭에 맞는지 확인.

## 9. 한계와 남은 위험

| 항목 | 내용 |
|---|---|
| **LCD 실측 미수행** | 좌표는 겹침·경계만 호스트에서 검증했습니다. 15px 글꼴의 실제 글자 폭은 실기에서 확인해야 합니다. 값이 잘리면 값 폭(`50`, `58`)을 조정하세요. |
| 메인 박스 폭 | 7자 제한은 추정값입니다. 폭이 모자라면 `CRSF_FMODE_BOX_LEN`만 바꿉니다. |
| `GAlt` 중복 | Rotorflight에서는 `Alt`와 같은 추정 고도입니다(§3.3). |
| GPS 값 마스킹 | 기존 `TELEMETRY_GetValue()`는 하위 15비트가 `0x7fff`인 값을 0으로 취급합니다. GPS 속도(mm/s)·고도(mm)가 우연히 해당 값이면 한 프레임 동안 0으로 보일 수 있습니다(기존 동작, 이번에 건드리지 않음). |
| Flight Mode 카운터 | `value[FMODE]`는 더 이상 ASCII가 아닙니다. 이 값을 직접 쓰는 다른 코드가 있다면 `Telemetry.fmode`를 쓰도록 바꿔야 합니다(저장소 검색 결과 없음). |
| 다른 해상도 | `128x64`, `66x26` 등 다른 화면은 CRSF 레이아웃이 없어 영향이 없습니다. `TELEMETRY_GetMonitorStr()`는 공용 함수라 그쪽에서도 컴파일됩니다. |
| 문자 집합 | Flight Mode는 `0x20~0x7E`만 받습니다. 그 밖의 바이트가 나오면 거기서 문자열을 끝냅니다. |
