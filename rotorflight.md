# Rotorflight CRSF 텔레메트리와 Devo8S 표시 항목

2026-12-16 조사 · Rotorflight 펌웨어 [master @ e8092cb](https://github.com/rotorflight/rotorflight-firmware/commit/e8092cb4358e20d83dd930f688cbafd70120c282) · Devo8S [master @ baf1501](https://github.com/saydals/devo8s/commit/baf150195257a616f08df5a912a70cc49a87ba51) · 320×240 영어 화면, 음성 미사용

**메인 로터 RPM과 배터리를 보려면 Rotorflight에서 `NATIVE` 모드와 `RPM`(108), `BATTERY`(2) 두 묶음을 선택한다.** Devo8S의 기본 `Telemetry monitor`에 `RPM1`과 `Volt`가 뜬다. 전류, 사용량, 잔량은 메인 화면에 별도로 배치한다. FC에서 센서를 더 선택해도 기본 모니터의 행은 늘어나지 않는다.

| 원하는 정보 | Rotorflight에서 선택 | 기본 모니터 | 메인 화면에 추가할 소스 |
|---|---|---|---|
| 메인 로터 회전수 | `RPM` | RPM1 | RPM1 |
| 배터리 전압·전류·사용량·잔량 | `BATTERY` | Volt | Volt, Curr, Capacity, Remain |
| FC 프로세서 온도 | `TEMP` | — | TEMP1 |
| 추정 고도·상승/하강 속도 | `ALTITUDE` | — | Altitude, Vario |
| 기체 자세 | `ATTITUDE` | — | Pitch, Roll, Yaw |
| 비행 모드 | `FLIGHT_MODE` | — | Flight Mode, 앞 4자 |
| GPS 위치·속도 등 | `GPS` | — | 수신되지만 선택 불가 |
| 테일 RPM, ESC 온도 | `RPM`, `TEMP`의 두 번째 값 | — | 두 번째 값은 읽지 않음 |
| 개별 셀, BEC, 거버너, 프로파일 | 전용 `CUSTOM` 데이터 | — | 현재 디코더 없음 |

## 1. 설정할 때 가장 중요한 두 가지

### 모드와 센서 목록을 함께 확인한다

조사한 [Rotorflight 기본 설정](https://github.com/rotorflight/rotorflight-firmware/blob/e8092cb4358e20d83dd930f688cbafd70120c282/src/main/pg/telemetry.c#L50-L78)은 `CUSTOM`이다. 출고 설정, 기종별 설정, 기존에 저장한 설정은 다를 수 있다. CLI에서 다음 조회로 현재 값을 확인할 수 있다.

```text
get crsf_telemetry_mode
get crsf_telemetry_link_rate
get crsf_telemetry_link_ratio
get telemetry_sensors
get telemetry_interval
```

- **NATIVE**는 표준 CRSF 프레임을 센서 묶음별로 전송한다. `RPM` 한 개를 고르면 메인과 테일이 함께 들어가고 `BATTERY` 한 개로 네 값이 들어간다.
- **CUSTOM**은 Rotorflight 전용 `0x88` 프레임에 여러 앱 ID와 값을 넣는다. Devo8S는 이 프레임을 측정값으로 해석하지 않는다. 링크 통계가 정상이어도 FC 값이 나오지 않을 수 있다.
- **모드만 변경하면 안 되는 이유**는 기본 17개 슬롯의 ID가 `3, 4, 5, 6, 15, 23, 43, 60, 90, 91, 93, 95, 96, 97, 99, 120, 121`이기 때문이다. 이 목록과 NATIVE 7개 ID의 교집합은 없다. 예를 들어 `HEADSPEED`(60) 대신 `RPM`(108)을, `BATTERY_VOLTAGE`(3) 대신 `BATTERY`(2)를 선택해야 한다.
- 같은 이름이라도 모드에 따라 전송 형식이 다르다. 예를 들어 `ALTITUDE`(58)를 CUSTOM에서 선택하면 앱 ID `0x10B2`에 담기고 NATIVE에서는 표준 `0x09`가 된다. 두 모드를 한꺼번에 송신하는 구성은 이 초기화 경로에 없다.

[모드 및 40개 슬롯 정의](https://github.com/rotorflight/rotorflight-firmware/blob/e8092cb4358e20d83dd930f688cbafd70120c282/src/main/pg/telemetry.h#L30-L55) · [CLI 설정 이름](https://github.com/rotorflight/rotorflight-firmware/blob/e8092cb4358e20d83dd930f688cbafd70120c282/src/main/cli/settings.c#L1286-L1291) · [센서 번호](https://github.com/rotorflight/rotorflight-firmware/blob/e8092cb4358e20d83dd930f688cbafd70120c282/src/main/telemetry/sensors.h#L38-L182) · [모드별 초기화](https://github.com/rotorflight/rotorflight-firmware/blob/e8092cb4358e20d83dd930f688cbafd70120c282/src/main/telemetry/crsf.c#L1352-L1416)

### Devo8S에서 표시할 화면을 고른다

1. CRSF를 사용하는 모델에서 `Telemetry monitor`를 연다. 오른쪽 열에서 `Volt` 아래의 `RPM1`을 확인한다.
2. `Model menu → Main page config`에서 `Big-box` 또는 `Small-box`를 추가하거나 편집하고 표의 소스를 고른다. 예를 들어 큰 상자에 `RPM1`과 `Volt`, 작은 상자에 `Curr`, `Capacity`, `Remain`, `TEMP1`을 배치한다. 메인 화면 값에는 단위가 생략되는 경우가 있다.
3. `Telemetry config`에서 알람을 설정한다. 표시할 수 있는 센서 중 일부만 알람 목록에 나온다. 아래 표의 알람 열은 **선택 가능한 임계값 범위**이며 센서의 측정 범위가 아니다.

[화면 메뉴](src/pages/320x240x16/pagelist.h) · [모니터 고정 배치](src/pages/320x240x16/telemtest_page.c#L54-L63) · [메인 소스 선택](src/pages/common/_main_config.c#L133-L163) · [알람 선택 필터](src/pages/common/_telemconfig_page.c#L35-L57)

## 2. NATIVE 7개 묶음과 표시 범위

Rotorflight의 [NATIVE 등록표](https://github.com/rotorflight/rotorflight-firmware/blob/e8092cb4358e20d83dd930f688cbafd70120c282/src/main/telemetry/crsf.c#L720-L729)와 [프레임 작성 코드](https://github.com/rotorflight/rotorflight-firmware/blob/e8092cb4358e20d83dd930f688cbafd70120c282/src/main/telemetry/crsf.c#L333-L535)를 Devo8S의 [수신 처리](src/protocol/crsf_uart.c#L338-L536), [이름·단위·알람 범위](src/telemetry/telem_crsf.c#L62-L225)와 대조했다. 아래 표의 ID는 FC 설정 번호이고 16진수는 전송 프레임 종류다. 소스 이름은 메인 화면 기준이며 괄호에는 짧은 이름을 적었다.

| 묶음 ID / 프레임 | Devo8S 소스 | 의미와 예시 | 기본 모니터 | 알람 설정 범위 |
|---|---|---|---|---|
| BATTERY 2 / `0x08` | Volt | 팩 전압, `22.2V` | 표시 | 0~50 V |
| ″ | Curr | 전류, `12.5A` | — | 0~100 A |
| ″ | Capacity (Cap) | 누적 사용량 1,500 mAh가 `1500a`로 표시 | — | 0~500,000 mAh |
| ″ | Remain | FC가 계산한 잔량, `68%` | — | 불가 |
| RPM 108 / `0x0C` | RPM1 | 메인 로터 1,800 rpm → `1800` | 표시 | 불가 |
| ″ | RPMsrc | 출처 ID `0` | — | 불가 |
| ″ | 없음 | 두 번째 24비트 값인 테일 RPM | — | 불가 |
| TEMP 109 / `0x0D` | TEMP1 | FC MCU 온도, `42C` | — | 불가 |
| ″ | Temp Src (TmpSrc) | 출처 ID `0` | — | 불가 |
| ″ | 없음 | 두 번째 16비트 값인 ESC 온도 | — | 불가 |
| ALTITUDE 58 / `0x09` | Altitude (Alt) | 추정 고도, `12.3m` | — | 0~100 m |
| ″ | Vario | 수직 속도, `-1.25s`는 −1.25 m/s | — | −100~100 m/s |
| ATTITUDE 64 / `0x1E` | Pitch | 피치, `0.30R` | — | 내부값 −7~7 |
| ″ | Roll | 롤, `-0.10R` | — | 내부값 −7~7 |
| ″ | Yaw | 요, `0R` | — | 내부값 −7~7 |
| FLIGHT_MODE 89 / `0x21` | Flight Mode (FMode) | `NORMAL*` → `NORM` | — | 불가 |
| GPS 72 / `0x02` | 일반 소스 없음 | 위도, 경도, 지상 속도, 진행 방향, 고도, 위성 수 수신 | — | 불가 |

**합계**는 기본 모니터에 FC 값 2개, 메인 화면 소스에 측정값·상태 12개와 출처 ID 2개다. 이 중 알람 선택은 8개이며 알람 슬롯은 [6개](src/telemetry.h#L8-L9)다. 링크 통계는 이 합계에서 제외했다.

### 수치 해석과 제한

- **RPM과 온도** — [Rotorflight 센서 값](https://github.com/rotorflight/rotorflight-firmware/blob/e8092cb4358e20d83dd930f688cbafd70120c282/src/main/telemetry/sensors.c#L249-L278)과 [회전수 함수](https://github.com/rotorflight/rotorflight-firmware/blob/e8092cb4358e20d83dd930f688cbafd70120c282/src/main/flight/motors.c#L141-L155)를 보면 첫 RPM은 `getHeadSpeed()`이다. 모터 eRPM이나 테일 RPM으로 환산할 필요가 없다. 첫 온도는 `getCoreTemperatureCelsius()`이며 Devo8S는 정수 °C로 표시한다. `RPMsrc`와 `TmpSrc`의 0은 Rotorflight가 넣은 고정 ID다. RPM·온도 자체가 0이라는 뜻이 아니다. TEMP 함수 위 주석의 `0x0C`는 [실제 열거형](https://github.com/rotorflight/rotorflight-firmware/blob/e8092cb4358e20d83dd930f688cbafd70120c282/src/main/rx/crsf_protocol.h#L37-L45)과 달라 `0x0D`로 판정했다.
- **배터리** — 팩 전압·전류는 0.1 V, 0.1 A 단위다. `Cap`은 사용한 전하량이며 전류는 `Curr`다. 수신 성공만으로 FC의 전류 센서나 용량 설정이 맞는지는 알 수 없다.
- **고도** — Rotorflight는 `0x09`에 0.1 m 단위 추정 고도와 cm/s 단위 수직 속도를 함께 쓴다. Devo8S는 길이 필드가 6인 이 형식을 처리한다. 별도 `VARIOMETER`(59)의 송신 함수와 `0x07` 수신 분기는 있지만 NATIVE 등록표에는 59가 없다. `ALTITUDE`를 고르면 된다.
- **자세** — 단위는 도가 아니라 라디안이다. Devo8S는 0.001 rad 단위로 저장하며 공통 [표시 함수](src/telemetry.c#L42-L72)가 자릿수를 줄인다. 알람 범위 ±7은 ±0.007 rad에 불과해 일반적인 경사각 경고에는 제한적이다. 화면 표시와 알람 내부 정밀도가 다르다.
- **비행 모드** — `DISABLED` → `DISA`, `FAILSAFE` → `FAIL`, `RESCUE` → `RESC`다. `GPS-WAIT`와 `GPS-RESCUE`는 모두 `GPS-`로 보인다. 뒤의 무장 표시 `*`도 잘린다. 이 네 글자만으로 무장 상태를 판정할 수 없다.
- **GPS** — [GPS 빌드 조건](https://github.com/rotorflight/rotorflight-firmware/blob/e8092cb4358e20d83dd930f688cbafd70120c282/src/main/telemetry/sensors.c#L529-L547)이 충족돼야 한다. GPS 프레임의 고도도 Rotorflight가 계산한 추정 고도다. Devo8S에는 변환과 문자열 함수가 있지만 [CRSF 선택 범위](src/telemetry.c#L315-L325)는 1~36이고 [공통 GPS 번호](src/telemetry.h#L206-L217)는 이 빌드에서 70부터다. 기본 모니터에도 GPS 행이 없다. `GPS`만 선택하면 `Altitude` 상자가 갱신되지 않는다.

## 3. 여러 센서를 선택했을 때의 전송 간격

[스케줄러](https://github.com/rotorflight/rotorflight-firmware/blob/e8092cb4358e20d83dd930f688cbafd70120c282/src/main/telemetry/telemetry.c#L240-L350)는 활성 센서 중 전송할 차례가 된 항목을 순환 탐색한다. 슬롯 목록의 앞에 놓는다고 최우선 전송되지는 않는다. 같은 센서를 두 번 넣어도 같은 구조체를 활성화하므로 별도 채널이 생기지 않는다. NATIVE의 [전송 함수](https://github.com/rotorflight/rotorflight-firmware/blob/e8092cb4358e20d83dd930f688cbafd70120c282/src/main/telemetry/crsf.c#L1196-L1239)는 한 번에 한 묶음을 보낸다.

- 각 센서의 기본 요청 간격은 100 ms다. `telemetry_interval`에서 해당 슬롯에 0이 아닌 값을 주면 NATIVE에서는 빠른 주기와 느린 주기를 모두 그 값으로 바꾼다. 0이면 표의 기본값을 사용한다.
- [링크 용량 계산](https://github.com/rotorflight/rotorflight-firmware/blob/e8092cb4358e20d83dd930f688cbafd70120c282/src/main/telemetry/crsf.c#L118-L190)은 `crsf_telemetry_link_rate / crsf_telemetry_link_ratio` 슬롯/초다. 기본값 250과 8이면 31.25 슬롯/초다. 프레임 하나는 주소와 CRC를 포함한 전체 바이트 수를 기준으로 `ceil(바이트 수 / 5) + 1` 슬롯을 소비한다.
- 아래 수치는 모든 항목을 한 번씩 보낼 때의 **전송량을 슬롯 공급률로 나눈 예시**다. 비행 모드는 `NORMAL*`과 문자열 종료 바이트를 가정했다. 무선 실측값이나 최대 지연 보장은 아니다.

| 조합 | 각 프레임의 바이트 수 | 총 슬롯 | 기본값에서 1회분 |
|---|---|---|---|
| BATTERY + RPM | 12, 11 | 4 + 4 = 8 | 0.256초 |
| 위 조합 + TEMP | 12, 11, 9 | 11 | 0.352초 |
| 위 조합 + ALTITUDE | 12, 11, 9, 8 | 14 | 0.448초 |
| 7개 전체 | 위 4개 + ATTITUDE 10, FLIGHT_MODE 12, GPS 19 | 14 + 3 + 4 + 5 = 26 | 0.832초 |

장치 정보, MSP, 화면 데이터 등도 같은 송신 기회를 쓴다. 실제 속도는 [전송 우선순위](https://github.com/rotorflight/rotorflight-firmware/blob/e8092cb4358e20d83dd930f688cbafd70120c282/src/main/telemetry/crsf.c#L1323-L1349), 기체 설정, 무선 링크와 패킷 누락에 따라 달라진다. Devo8S는 [항목별 마지막 수신 시각](src/telemetry.c#L99-L116)에서 2초가 지나면 해당 값을 오래된 값으로 처리한다. 마지막 숫자가 남아 있어도 빨간색이면 수신 중단 또는 알람을 확인한다. 같은 값이 계속 수신되면 갱신 시각도 다시 기록된다.

**선택 예시** — 우선 `BATTERY`와 `RPM`으로 시작하고 FC 온도가 필요하면 `TEMP`, 고도와 수직 속도가 필요하면 `ALTITUDE`를 더한다. Devo8S에서만 볼 목적이면 화면에 올릴 수 없는 `GPS`를 제외하는 편이 전송량을 줄인다. 다른 수신 장치나 기록 용도에서 GPS를 사용하는 경우에는 해당 용도도 고려한다.

## 4. FC 센서 선택과 독립적인 Devo8S 항목

기본 모니터의 CRSF 화면은 다음 **7개 고정 칸**이다. 앞의 두 열은 링크가 제공하는 통계이고 세 번째 열만 위의 FC 선택과 직접 연결된다.

| 왼쪽 | 가운데 | 오른쪽 |
|---|---|---|
| rxRSSI1 | txRSSI | Volt |
| rxRSSI2 | Power | RPM1 |
| rxQual | | |

- [링크 통계 0x14](src/protocol/crsf_uart.c#L376-L388)에는 이 밖에 `rx SNR`, `ANT`, `RFMode`, `txQual`, `tx SNR`도 있다. `Power`는 무선 송신 출력이며 ESC 전력과 다르다. 펌웨어는 mW 값을 대문자 `MW`로 표시한다.
- [확장 링크 0x1C·0x1D](src/protocol/crsf_uart.c#L406-L421)의 RSSI 비율, RF 출력 및 FPS는 해당 데이터를 보내는 장치가 있어야 한다. `0x10` VTX와 `0x0A` 대기속도도 [수신 분기](src/protocol/crsf_uart.c#L496-L519)는 있으나 조사한 Rotorflight NATIVE 7개에는 없다.
- Devo8S의 CRSF 소스 번호 36개는 **조종기에서 선택 가능한 전체 목록**이다. 선택된 모든 이름에 FC가 데이터를 보낸다는 의미는 아니다.

## 5. CUSTOM 항목과 대체 가능성

[전용 헤더](https://github.com/rotorflight/rotorflight-firmware/blob/e8092cb4358e20d83dd930f688cbafd70120c282/src/main/telemetry/crsf.c#L688-L703)는 프레임 종류 `0x88`, 수신·발신 주소, 프레임 순번에 이어 16비트 앱 ID와 인코딩된 값을 넣는다. Devo8S는 [UART 분기](src/protocol/crsf_uart.c#L564-L581) 후 [장치 설정 수신 필터](src/pages/common/_crsfdevice_page.c#L1073-L1079)에서 이 종류를 처리하지 않는다. **아래 CUSTOM 앱 ID를 직접 해석해 표시하는 항목은 0개**다.

| CUSTOM에서 찾던 정보 | NATIVE에서 가능한 대안 |
|---|---|
| HEADSPEED, TAILSPEED | RPM → RPM1로 메인만 가능 |
| ESC1_TEMP1, ESC_TEMP, MCU_TEMP | TEMP → TEMP1은 MCU만 가능. ESC 과열 감시에 대신 쓰면 안 된다. |
| BATTERY_VOLTAGE, CURRENT, CONSUMPTION, CHARGE_LEVEL | BATTERY → Volt, Curr, Capacity, Remain. 개별 셀은 미지원 |
| ESC1·2 상세값, BEC 전압·전류, ESC eRPM | 직접 대응 없음. 팩 전압과 BEC 전압은 다른 값이다. |
| ALTITUDE, VARIOMETER | ALTITUDE → Altitude와 Vario |
| ATTITUDE와 축별 각도 | ATTITUDE → Pitch, Roll, Yaw. 조종 입력값과 다르다. |
| FLIGHT_MODE, GOVERNOR_STATE, ARMING_FLAGS | FLIGHT_MODE로 모드 앞 4자만 가능. 거버너와 무장 플래그는 별도 표시 불가 |
| GPS 홈 거리·방향, 프로파일, 상태·부하·디버그 | 현재 화면에 직접 대응 없음 |

### CUSTOM 등록표 전체 대조

다음은 [전용 센서 테이블](https://github.com/rotorflight/rotorflight-firmware/blob/e8092cb4358e20d83dd930f688cbafd70120c282/src/main/telemetry/crsf.c#L731-L845)에서 추출한 목록이다. 번호는 [설정 슬롯용 센서 ID](https://github.com/rotorflight/rotorflight-firmware/blob/e8092cb4358e20d83dd930f688cbafd70120c282/src/main/telemetry/sensors.h#L38-L182)와 무선 프레임 안의 앱 ID를 구분했다. 기본 열의 ●는 조사한 펌웨어의 17개 기본 선택이다. 등록 여부와 [실제 활성 조건](https://github.com/rotorflight/rotorflight-firmware/blob/e8092cb4358e20d83dd930f688cbafd70120c282/src/main/telemetry/sensors.c#L417-L595)은 별개다. 예를 들어 GPS는 빌드 옵션이 필요하고, 셀 전압 배열·GPS PDOP/VDOP·LED 프로파일은 활성 검사에서 제외된다. NONE은 초기화용이다.

| 센서 ID | 센서 이름 | 앱 ID | 기본 |
|---:|---|---|:---:|
| 0 | `NONE` | `0x1000` |  |
| 1 | `HEARTBEAT` | `0x1001` |  |
| 3 | `BATTERY_VOLTAGE` | `0x1011` | ● |
| 4 | `BATTERY_CURRENT` | `0x1012` | ● |
| 5 | `BATTERY_CONSUMPTION` | `0x1013` | ● |
| 6 | `BATTERY_CHARGE_LEVEL` | `0x1014` | ● |
| 7 | `BATTERY_CELL_COUNT` | `0x1020` |  |
| 8 | `BATTERY_CELL_VOLTAGE` | `0x1021` |  |
| 9 | `BATTERY_CELL_VOLTAGES` | `0x102F` |  |
| 10 | `CONTROL` | `0x1030` |  |
| 11 | `PITCH_CONTROL` | `0x1031` |  |
| 12 | `ROLL_CONTROL` | `0x1032` |  |
| 13 | `YAW_CONTROL` | `0x1033` |  |
| 14 | `COLLECTIVE_CONTROL` | `0x1034` |  |
| 15 | `THROTTLE_CONTROL` | `0x1035` | ● |
| 17 | `ESC1_VOLTAGE` | `0x1041` |  |
| 18 | `ESC1_CURRENT` | `0x1042` |  |
| 19 | `ESC1_CAPACITY` | `0x1043` |  |
| 20 | `ESC1_ERPM` | `0x1044` |  |
| 21 | `ESC1_POWER` | `0x1045` |  |
| 22 | `ESC1_THROTTLE` | `0x1046` |  |
| 23 | `ESC1_TEMP1` | `0x1047` | ● |
| 24 | `ESC1_TEMP2` | `0x1048` |  |
| 25 | `ESC1_BEC_VOLTAGE` | `0x1049` |  |
| 26 | `ESC1_BEC_CURRENT` | `0x104A` |  |
| 27 | `ESC1_STATUS` | `0x104E` |  |
| 28 | `ESC1_MODEL` | `0x104F` |  |
| 30 | `ESC2_VOLTAGE` | `0x1051` |  |
| 31 | `ESC2_CURRENT` | `0x1052` |  |
| 32 | `ESC2_CAPACITY` | `0x1053` |  |
| 33 | `ESC2_ERPM` | `0x1054` |  |
| 36 | `ESC2_TEMP1` | `0x1057` |  |
| 41 | `ESC2_MODEL` | `0x105F` |  |
| 42 | `ESC_VOLTAGE` | `0x1080` |  |
| 43 | `BEC_VOLTAGE` | `0x1081` | ● |
| 44 | `BUS_VOLTAGE` | `0x1082` |  |
| 45 | `MCU_VOLTAGE` | `0x1083` |  |
| 46 | `ESC_CURRENT` | `0x1090` |  |
| 47 | `BEC_CURRENT` | `0x1091` |  |
| 48 | `BUS_CURRENT` | `0x1092` |  |
| 49 | `MCU_CURRENT` | `0x1093` |  |
| 50 | `ESC_TEMP` | `0x10A0` |  |
| 51 | `BEC_TEMP` | `0x10A1` |  |
| 52 | `MCU_TEMP` | `0x10A3` |  |
| 57 | `HEADING` | `0x10B1` |  |
| 58 | `ALTITUDE` | `0x10B2` |  |
| 59 | `VARIOMETER` | `0x10B3` |  |
| 60 | `HEADSPEED` | `0x10C0` | ● |
| 61 | `TAILSPEED` | `0x10C1` |  |
| 64 | `ATTITUDE` | `0x1100` |  |
| 65 | `ATTITUDE_PITCH` | `0x1101` |  |
| 66 | `ATTITUDE_ROLL` | `0x1102` |  |
| 67 | `ATTITUDE_YAW` | `0x1103` |  |
| 68 | `ACCEL` | `0x1110` |  |
| 69 | `ACCEL_X` | `0x1111` |  |
| 70 | `ACCEL_Y` | `0x1112` |  |
| 71 | `ACCEL_Z` | `0x1113` |  |
| 73 | `GPS_SATS` | `0x1121` |  |
| 74 | `GPS_PDOP` | `0x1122` |  |
| 75 | `GPS_HDOP` | `0x1123` |  |
| 76 | `GPS_VDOP` | `0x1124` |  |
| 77 | `GPS_COORD` | `0x1125` |  |
| 78 | `GPS_ALTITUDE` | `0x1126` |  |
| 79 | `GPS_HEADING` | `0x1127` |  |
| 80 | `GPS_GROUNDSPEED` | `0x1128` |  |
| 81 | `GPS_HOME_DISTANCE` | `0x1129` |  |
| 82 | `GPS_HOME_DIRECTION` | `0x112A` |  |
| 85 | `CPU_LOAD` | `0x1141` |  |
| 86 | `SYS_LOAD` | `0x1142` |  |
| 87 | `RT_LOAD` | `0x1143` |  |
| 88 | `MODEL_ID` | `0x1200` |  |
| 89 | `FLIGHT_MODE` | `0x1201` |  |
| 90 | `ARMING_FLAGS` | `0x1202` | ● |
| 91 | `ARMING_DISABLE_FLAGS` | `0x1203` | ● |
| 92 | `RESCUE_STATE` | `0x1204` |  |
| 93 | `GOVERNOR_STATE` | `0x1205` | ● |
| 95 | `PID_PROFILE` | `0x1211` | ● |
| 96 | `RATES_PROFILE` | `0x1212` | ● |
| 98 | `LED_PROFILE` | `0x1213` |  |
| 97 | `BATTERY_PROFILE` | `0x1214` | ● |
| 99 | `ADJFUNC` | `0x1220` | ● |
| 120 | `SYSTEM_STATUS` | `0x1230` | ● |
| 121 | `SYSTEM_CONFIG` | `0x1231` | ● |
| 100 | `DEBUG_0` | `0xDB00` |  |
| 101 | `DEBUG_1` | `0xDB01` |  |
| 102 | `DEBUG_2` | `0xDB02` |  |
| 103 | `DEBUG_3` | `0xDB03` |  |
| 104 | `DEBUG_4` | `0xDB04` |  |
| 105 | `DEBUG_5` | `0xDB05` |  |
| 106 | `DEBUG_6` | `0xDB06` |  |
| 107 | `DEBUG_7` | `0xDB07` |  |

## 6. 검증 방법과 한계

Devo8S의 [호스트 테스트](utils/test_crsf.c)를 기반으로 임시 검사 프로그램을 만들어 실제 UART 처리 함수에 CRC가 붙은 합성 프레임을 넣었다. 먼저 `0x88`에 HEADSPEED 1,800을 담아 어떤 센서도 갱신되지 않음을 확인했다. 그 뒤 NATIVE 7종을 연속 주입해 갱신 비트, 소스명, 표시 문자열, 임계값 범위를 조회했다. 같은 동작을 확인하려면 아래 바이트를 타입부터 입력하고, 주소·길이·CRC는 테스트의 `wire_frame()`으로 붙인다.

| 프레임 | 타입과 페이로드, 16진수 | 호스트 검사 결과 |
|---|---|---|
| CUSTOM | `88 EA C8 01 10 C0 07 08` | 갱신 없음 |
| BATTERY | `08 00 DE 00 7D 00 05 DC 44` | 22.2V, 12.5A, 1500a, 68% |
| RPM | `0C 00 00 07 08 00 23 28` | 메인 1800 표시, 테일 9000 제외 |
| TEMP | `0D 00 01 A4 02 8A` | MCU 42C 표시, ESC 65°C 제외 |
| ALTITUDE | `09 27 8B FF 83` | 12.3m, −1.25s |
| ATTITUDE | `1E 0B B8 FC 18 00 00` | 0.30R, −0.10R, 0R |
| FLIGHT_MODE | `21 4E 4F 52 4D 41 4C 2A 00` | NORM |
| GPS | `02 00 00 00 00 00 00 00 00 01 68 88 B8 04 4C 09` | 내부 변환 36.000km/h, 350°, 100.000m, 위성 9개. 화면 선택 불가 |

검사는 Devo8S 수신 코드와 출력 문자열을 대상으로 했다. FC 실물, 수신기, ELRS 모듈을 연결한 종단 간 시험과 LCD 실측은 하지 않았다. 센서 원본의 정확도, 수신기가 전달하는 프레임 종류, 실제 패킷 간격은 사용 중인 장비에서 별도로 확인해야 한다. 위 표의 임시 입력은 문서에만 기록했다. 저장소의 기존 테스트는 `sh utils/test_crsf.sh`로 실행할 수 있다.
