# Devo8S CRSF Legacy 텔레메트리 7개 항목 (모니터 화면)

이 문서는 첨부 그림(모델 설정의 **Telemetry Sensors** 페이지)에 나타나는 **7개 레거시 텔레메트리 센서**를 Devo8S 송신기에서 어떻게 표시할 수 있는지 정리한 것입니다.

그림의 7개 토글(모두 켬):
1. Flight Mode
2. Battery
3. Attitude (hi-res)
4. Altitude
5. GPS
6. RPM
7. Temperature

이 7개는 Rotorflight Configurator의 **NATIVE** 텔레메트리 센서 카테고리와 1:1 대응합니다. Devo8S는 기본 모니터 화면에 이 중 GPS를 제외한 6개 센서를 종류별로 배열해 7개 칸에 표시하고, 나머지는 메인 화면 소스로 추가할 수 있습니다.

---

## 1. 7개 센서 ↔ Devo8S 소스 매핑

| # | 그림의 센서 | Rotorflight 센서 ID | CRSF 프레임 | Devo8S 소스명 | 표시 단위 | 기본 모니터 |
|---|---|---|---|---|---|---|
| 1 | Flight Mode | 89 (`FLIGHT_MODE`) | `0x21` | `Flight Mode` / `FMode` | 문자열 | FMode |
| 2 | Battery | 2 (`BATTERY`) | `0x08` | `Volt` / `Curr` / `Cap` / `Remain` | V / A / mAh / % | Volt, Curr |
| 3 | Attitude (hi-res) | 64 (`ATTITUDE`) | `0x1E` | `Pitch` / `Roll` / `Yaw` | 라디안(`R`) | — |
| 4 | Altitude | 58 (`ALTITUDE`) | `0x09` | `Altitude` / `Vario` | m / m/s | Altitude, Vario |
| 5 | GPS | 72 (`GPS`) | `0x02` | — (선택 불가) | — | — |
| 6 | RPM | 108 (`RPM`) | `0x0C` | `RPM1` / `RPMsrc` | rpm | RPM1 |
| 7 | Temperature | 109 (`TEMP`) | `0x0D` | `TEMP1` / `TmpSrc` | °C | TEMP1 |

### 기본 모니터(`Telemetry monitor`) 고정 7칸

Devo8S의 CRSF 모니터 화면(`src/pages/320x240x16/telemtest_page.c`의 `crsf_layout`)은 링크 통계와 FC 센서 데이터를 모두 고정 배치하며, 항목을 종류별로 재배열해 표시합니다. GPS는 기본 모니터에 표시하지 않습니다.

| 위치 | 소스 | 의미 | 종류 |
|---|---|---|---|
| 왼쪽 상단 | `rxRSSI1` | 수신기 1번 안테나 dBm | 링크 통계(RX) |
| 왼쪽 중간 | `rxRSSI2` | 수신기 2번 안테나 dBm | 링크 통계(RX) |
| 왼쪽 하단 | `rxQual` | 수신 품질 % (LQI) | 링크 통계(RX) |
| 왼쪽 아래 | `rxSNR` | 수신 신호 대 잡음비 dB | 링크 통계(RX) |
| 가운데 상단 | `txRSSI` | 조종기 송신 신호 dBm | 링크 통계(TX) |
| 가운데 중간 | `txPower` | 조종기 무선 출력 mW | 링크 통계(TX) |
| 가운데 하단 | `txSNR` | 송신 신호 대 잡음비 dB | 링크 통계(TX) |
| 가운데 아래 | `txQual` | 송신 품질 % | 링크 통계(TX) |
| 오른쪽 상단 | `Volt` | 배터리 팩 전압 V | 배터리 |
| 오른쪽 중간 위 | `Curr` | 배터리 전류 A | 배터리 |
| 오른쪽 중간 아래 | `FMode` | 비행 모드 문자열 | 비행 모드 |
| 오른쪽 하단 위 | `Alt` | 추정 고도 m | 고도 |
| 오른쪽 하단 아래 | `Vario` | 수직 속도 m/s | 고도 |
| 오른쪽 끝 상단 | `RPM1` | 메인 로터 회전수 rpm | 회전수 |
| 오른쪽 끝 하단 | `TEMP1` | FC MCU 온도 °C | 온도 |

> `Volt`, `Curr`, `Alt`, `Vario`, `RPM1`, `TEMP1`, `FMode`는 FC가 NATIVE로 전송해야 나타납니다. 링크 통계 8개(rxRSSI1/2, rxQual, rxSNR, txRSSI, txPower, txSNR, txQual)는 수신기가 자체 생성해 보내므로 항상 표시됩니다.

---

## 2. 센서별 상세 설명

### 1) Flight Mode
- 소스: `Flight Mode`(짧은 이름 `FMode`)
- 값: `NORMAL*` → `NORM`, `DISABLED` → `DISA`, `FAILSAFE` → `FAIL`, `RESCUE` → `RESC` 등 앞 4자
- 알람: 설정 불가
- 비고: 무장 표시 `*`는 잘려 나감. 4글자만으로 무장 상태를 판정할 수 없음.

### 2) Battery
- 소스: `Volt`(팩 전압), `Curr`(전류), `Cap`(누적 사용량), `Remain`(잔량)
- 단위: V / A / mAh / %
- 알람 범위: Volt 0~50 V, Curr 0~100 A, Cap 0~500,000 mAh, Remain 불가
- 비고: `Cap`은 사용한 전하량. 개별 셀 전압은 표시 불가.

### 3) Attitude (hi-res)
- 소스: `Pitch`, `Roll`, `Yaw`
- 단위: 라디안(`R`), 0.001 rad 단위로 저장
- 알람 범위: 내부값 ±7(±0.007 rad) — 일반적인 경사각 경고에는 제한적
- 비고: 조종 입력값(스틱)과 다른 기체 자세 값임.

### 4) Altitude
- 소스: `Altitude`(추정 고도), `Vario`(수직 속도)
- 단위: m / m/s
- 알람 범위: Altitude 0~100 m, Vario −100~100 m/s
- 비고: Rotorflight는 0.1 m 단위 추정 고도와 cm/s 수직 속도를 함께 보냄.

### 5) GPS
- 소스: 일반 소스 없음(화면에 직접 선택 불가)
- 값: 위도, 경도, 지상 속도, 진행 방향, 고도, 위성 수
- 알람: 불가
- 비고: GPS 빌드 조건이 충족돼야 함. Devo8S 기본 모니터에 GPS 행 없음. `GPS`만 선택해도 `Altitude` 상자는 갱신되지 않음.

### 6) RPM
- 소스: `RPM1`(메인 로터 회전수), `RPMsrc`(출처 ID)
- 단위: rpm
- 알람: 불가
- 비고: 첫 24비트 값은 `getHeadSpeed()`(메인 로터). 테일 RPM은 두 번째 값으로 읽지 않음. `RPMsrc`의 0은 Rotorflight 고정 ID이며 RPM이 0이라는 뜻이 아님.

### 7) Temperature
- 소스: `TEMP1`(FC MCU 온도), `TmpSrc`(출처 ID)
- 단위: °C(정수)
- 알람: 불가
- 비고: 첫 온도는 `getCoreTemperatureCelsius()`. ESC 온도 등 두 번째 16비트 값은 읽지 않음.

---

## 3. 단위·알람 범위(소스 코드 기준)

`src/telemetry/telem_crsf.c`의 `_crsf_str_by_value`, `_crsf_get_max_value`, `_crsf_get_min_value` 기준입니다.

| 소스 | 단위 문자 | 소수점 | 최대값 | 최소값 |
|---|---|---|---|---|
| `rxRSSI1` / `rxRSSI2` | dBm(`D`) | 0 | 100 | −100 |
| `rxQual` | %(`%`) | 0 | 150 | 0 |
| `txRSSI` | dBm(`D`) | 0 | 100 | −100 |
| `Power` | mW(`w`) | 0 | 1000 | 0 |
| `Volt` | V(`V`) | 1 | 500(=50.0 V) | 0 |
| `RPM1` | raw(`\0`) | 0 | — | — |
| `TEMP1` | °C(`C`) | 0 | — | — |
| `Pitch` / `Roll` / `Yaw` | 라디안(`R`) | 3 | 내부 ±7 | 내부 ±7 |
| `Altitude` | m(`m`) | 2 | — | — |
| `Vario` | m/s(`s`) | 2 | 100 | −100 |

---

## 4. Devo8S 설정 방법

1. **프로토콜 선택**: 모델 설정에서 프로토콜을 **CRSF**로 선택(데보8S는 USART1 `PA9`/`PA10` 사용).
2. **Telemetry monitor 확인**: 링크 통계(`rxRSSI1`, `rxRSSI2`, `rxQual`, `rxSNR`, `txRSSI`, `txPower`, `txSNR`, `txQual`)과 FC 센서(`Volt`, `Curr`, `FMode`, `Alt`, `Vario`, `RPM1`, `TEMP1`)이 종류별로 배열돼 표시되는지 확인.
3. **메인 화면 추가**: `Model menu → Main page config`에서 `Big-box`/`Small-box`를 추가하고 소스를 고릅(예: 큰 상자에 `Volt`와 `RPM1`, 작은 상자에 `Curr`, `Capacity`, `Remain`, `TEMP1`).
4. **Telemetry config**: 알람 임계값 설정(표시 가능한 센서 중 일부만 알람 목록에 나옴).
5. **FC(Rotorflight) 설정**: CLI에서 `crsf_telemetry_mode = NATIVE`, `telemetry_sensors`에 그림의 7개 센서(ID 2, 58, 64, 72, 89, 108, 109)를 포함. `Volt`와 `RPM1`을 보려면 `BATTERY`(2)와 `RPM`(108) 필수.

---

## 5. 제한사항

- 기본 모니터의 칸은 **고정**이며 행을 추가/제거할 수 없습니다. 링크 통계 8개와 FC 센서 7개가 종류별로 고정 표시됩니다.
- 수신기 신호가 2초 동안 끊기면 모든 항목이 붉은색(`TELEM_ERR_FONT`)으로 표시됩니다(`TELEM_ERROR_TIME` 2000ms, `src/protocol/crsf_uart.c`의 `crsf_signal_lost`, `src/pages/320x240x16/telemtest_page.c`의 `PAGE_TelemtestEvent`).
- `Power`는 조종기 무선 출력(mW)이고 ESC/배터리 전력이 아닙니다.
- `RPM1`은 메인 로터만. 테일 RPM은 표시되지 않습니다.
- `GPS`는 Devo8S 화면에 직접 선택할 수 없고 기본 모니터에도 행이 없습니다.
- `TEMP1`은 FC MCU 온도이며 ESC 과열 감시에 쓸 수 없습니다.
- 실제 송신기 동작과 LCD 실측은 별도 검증 필요.

---

## 6. 소스 참조

- `src/pages/320x240x16/telemtest_page.c` — 모니터 화면 고정 배치(`crsf_layout`, 줄 54-69)
- `src/telemetry/telem_crsf.c` — 이름·단위·알람 범위(줄 62-225)
- `src/protocol/crsf_uart.c` — CRSF 수신 처리 및 텔레메트리 매핑(줄 338-536)
- `src/telemetry.h` — `crossfire_telem_t` 열거형(줄 164-202)
- `src/telemetry.c` — 음성 알림 매핑(줄 491-503)

---

## 7. 이름 변경 (사용자 요구)

아래 항목은 사용자 요청으로 표시 이름을 통일했습니다. 내부 인덱스(숫자)는 변경되지 않으므로 기존 모델 설정 파일의 호환성은 유지됩니다.

| 항목 | 변경 전 | 변경 후 | 적용 위치 |
|------|---------|---------|-----------|
| Flight Mode (무장 대기) | `NORMAL` | `READY` | 모니터, 메인 화면 박스 |
| Flight Mode (무장) | `NORMAL*` | `ARMING` | 모니터, 메인 화면 박스 |
| RPM 1 (메인 로터) | `RPM1` / `RPM 1` | `Main` / `Main RPM` | 모니터, 소스 선택 목록, 알람 설정 |
| RPM 2 (테일 로터) | `RPM2` / `RPM 2` | `Tail` / `Tail RPM` | 모니터, 소스 선택 목록, 알람 설정 |

- `src/telemetry/telem_crsf.c`의 `_crsf_fmode_str()`에서 `NORMAL`→`READY`, `NORMAL*`→`ARMING` 매핑 추가(원본 문자열 `Telemetry.fmode`는 그대로 보존).
- `_crsf_short_name()` / `_crsf_name()`에서 `RPM1`→`Main`, `RPM2`→`Tail`로 교체. 모든 화면에서 동일한 단어로 표시됩니다.
