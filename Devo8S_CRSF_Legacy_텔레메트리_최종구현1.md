# Devo8S CRSF Legacy 텔레메트리 — 최종 구현 문서

- **작성일**: 2026-12-17
- **분석 커밋**
  - 조종기 펌웨어: [saydals/devo8s](https://github.com/saydals/devo8s) master `06fe45f`
  - FC 펌웨어: [rotorflight/rotorflight-firmware](https://github.com/rotorflight/rotorflight-firmware) master `60dc516`
  - 대상 보드: Devo8 (`HAS_EXTENDED_TELEMETRY=1`, `SUPPORT_CRSF_CONFIG=1`, 화면 320×240)
- **범위**: Rotorflight **NATIVE(CRSF Legacy)** 7개 묶음 프레임(`0x02`, `0x08`, `0x09`, `0x0C`, `0x0D`, `0x1E`, `0x21`) + 수신기/모듈이 만드는 링크 통계(`0x14`). **CUSTOM(`0x88`)·MSP·DisplayPort는 제외** (선행 조사 문서 `Devo8S_CRSF_Legacy_미표시_텔레메트리_조사.md`와 동일 기준).
- **이 문서의 성격**: 조사 결과에 대한 **구현 여부 최종 결정**을 반영한 구현 명세. 코드 수정은 이 문서의 지시를 따른다.

---

## 0. 최종 결정 요약

선행 조사가 밝힌 "받아지지만 표시되지 않는" 항목 19개(미표시 17 + 표시 손실 2)를 아래와 같이 확정한다.

| 분류 | 개수 | 항목 |
|---|---:|---|
| **제외 — 구현하지 않음** | 12 | Cap(사용량), Remain(잔량), Pitch, Roll, Yaw, TmpSrc, ANT, GPS 위도, GPS 경도, GPS 진행방향, RPMsrc, ESC 온도 |
| **구현** | 6 | **Flight Mode(전체 문자열)**, RFMode, 테일 로터 RPM(RPM2), GPS 지상속도, GPS 고도, GPS 위성수 |
| 기존 표시 유지 | 15 | rxRSSI1/2, rxQual, rxSNR, txRSSI, txPower, txSNR, txQual, Volt, Curr, FMode(개선), Alt, Vario, RPM1, TEMP1 |

구현 결과 모니터(`Telemetry monitor`)는 **기존 15칸 → 20칸**(하단 FMode 전용 행 포함)이 된다. GUI 객체 한도는 `label[31]/value[31]`(`src/pages/320x240x16/guiobj.h` 207-211행)이므로 여유가 있다.

| 항목 | 구현 방식 | 수정 파일 |
|---|---|---|
| Flight Mode | 전체 문자열 저장 + 모니터 하단 전체 표시 + 메인 박스 6글자 제한 | telemetry.h, crsf_uart.c, telem_crsf.c, telemtest_page.c |
| RFMode | 모니터 행 추가만 (파싱·알람은 이미 완비) | telemtest_page.c |
| 테일 RPM | 열거형 추가 + 파서 2번째 값 해석 + 이름/알람 + 모니터 행 | telemetry.h, crsf_uart.c, telem_crsf.c, telemtest_page.c |
| GPS 속도/고도/위성수 | 모니터 행 추가만 (파싱·문자열 변환은 이미 완비) | telemtest_page.c |
| (선택) RPM2 음성 알람 | 음성 단위 매핑 1줄 | telemetry.c |

---

## 1. 제외 항목 — 구현하지 않는 것 (12개)

아래 항목은 **어떤 코드도 추가하지 않는다.** 열거형·파싱도 그대로 둔다(제거하면 저장된 model.ini의 소스 인덱스가 밀려 호환성이 깨진다).

| # | 항목 (짧은 이름) | 인덱스 | 프레임 | 제외 후 상태 |
|--:|---|---:|---|---|
| 1 | Capacity (`Cap`) | 13 | `0x08` 배터리 | 파싱·저장 유지. 모니터 행 없음. 메인 박스 소스로는 계속 선택 가능 |
| 2 | Remaining (`Remain`) | 21 | `0x08` 배터리 | 〃 |
| 3 | Attitude Pitch (`Pitch`) | 14 | `0x1E` 자세 | 〃 |
| 4 | Attitude Roll (`Roll`) | 15 | `0x1E` 자세 | 〃 |
| 5 | Attitude Yaw (`Yaw`) | 16 | `0x1E` 자세 | 〃 |
| 6 | RPM 출처 ID (`RPMsrc`) | 30 | `0x0C` RPM | 〃 |
| 7 | TEMP 출처 ID (`TmpSrc`) | 32 | `0x0D` TEMP | 〃 |
| 8 | 수신 안테나 (`ANT`) | 5 | `0x14` 링크 | 〃 |
| 9 | GPS 위도 (`Latitude`) | 70 | `0x02` GPS | 저장만 유지. 표시 경로 추가 없음 |
| 10 | GPS 경도 (`Longitude`) | 71 | `0x02` GPS | 〃 |
| 11 | GPS 진행방향 (`Heading`) | 76 | `0x02` GPS | 〃 |
| 12 | ESC 온도 | — | `0x0D` 두 번째 16비트 | **계속 읽지 않고 버림** (파서 수정 없음) |

부수적으로 무효화되는 것:

- **자세 도(°) 변환 개선**(선행 조사의 방법 F): Pitch/Roll/Yaw 자체를 표시하지 않기로 했으므로 단위 개선도 함께 무효화다. 기존 라디안 저장과 `_crsf_str_by_value`의 `R` 표시는 그대로 둔다.
- Cap/Remain/Pitch/Roll/Yaw/RPMsrc/TmpSrc/ANT는 여전히 `Telemetry.value[]`에 들어오고 소스 선택 범위(1~36)에 있으므로, 사용자가 메인 화면 박스에 **직접 배치하는 것은 기존 기능 그대로 가능**하다. 이는 "구현하지 않음"의 의미가 "금지"가 아니라 "펌웨어가 새로 표시 경로를 만들지 않음"이다.
- ESC 온도(`0x0D` 두 번째 값)는 파서가 여전히 첫 번째 16비트(MCU 온도)만 읽으므로 수신 후 버려지는 현상이 그대로 남는다. TEMP1은 계속 **FC MCU 온도**이며 ESC 과열 감시에 쓸 수 없다(선행 조사와 동일 결론).

---

## 2. 구현 1 — Flight Mode(FMode) 전체 문자열

### 2-1. 현재 문제

`src/protocol/crsf_uart.c` 491-494행이 문자열의 **앞 4바이트만** s32 하나에 우겨 넣는다.

```c
    case TYPE_FLIGHT_MODE:  // string - save first four bytes for now
      memcpy(&value, &telemetryRxBuffer[3], 4);
      set_telemetry(TELEM_CRSF_FLIGHT_MODE, value);
      break;
```

표시는 `src/telemetry/telem_crsf.c` 70행 `memcpy(str, &value, 4); str[4]=0;` — 결과가 항상 4글자. Rotorflight master의 실제 송신 값(`src/main/telemetry/crsf.c` 468-499행 `crsfFlightModeInfo()`)은 다음과 같다.

| FC 상태 | 문자열 | 4글자 표시(현재) |
|---|---|---|
| 무장 불가(arming disabled) | `DISABLED` + `' '` | `DISA` |
| GPS 대기(무장 전) | `GPS-WAIT` + `' '` | `GPS-` |
| 실패 세이프 | `FAILSAFE` + `'*'/' '` | `FAIL` |
| GPS 구조 | `GPS-RESCUE` + `'*'/' '` | `GPS-` |
| 구조 | `RESCUE` + `'*'/' '` | `RESC` |
| 호라이즌 | `HORIZON` + `'*'/' '` | `HORI` |
| 앵글 | `ANGLE` + `'*'/' '` | `ANGL` |
| 노멀 | `NORMAL` + `'*'/' '` | `NORM` |
| 초기값 | `-` | `-` |

무장 마크 `*`(armed)와 무장 해제 마크 `' '`가 문자열 끝에 붙으며, 최장 `GPS-RESCUE*` = **10글자 + NUL**이다.

### 2-2. 결정 사항

1. **수신된 글자를 모두 저장·표시한다.** 문자열 전용 버퍼를 추가한다.
2. 글자수가 많으므로 모니터에서는 **화면 하단 전용 행**에 전체 문자열을 표시한다.
3. 메인 화면 박스(Small/Big-box)는 폭이 좁아 긴 문자열을 넣을 수 없으므로 **6글자로 제한**한다. (제한 근거는 2-5)

### 2-3. 데이터 구조 — `src/telemetry.h`

`struct Telemetry`(242-248행)에 문자열 버퍼를 추가한다. `value[]` 배열과 별개 필드이므로 인덱스 체계에 영향이 없다.

```c
struct Telemetry {
    struct gps gps;
    char flight_mode[16];      // CRSF 0x21 전체 문자열 (최장 "GPS-RESCUE*" 10자 + NUL 여유)
    s32 value[TELEM_VALS];
    u16 capabilities;
    volatile u32 updated[TELEM_UPDATE_SIZE];
};
```

- RAM 사용: 전역 `Telemetry` +16B, 모니터 사본 `tp->telem`(`pagemem`) +16B. Devo8 빌드의 RAM 여유는 약 19kB(`devo8.md` 5절)이므로 문제없다.
- 이 구조체는 다른 프로토콜(Devo/DSM/FrSky)과 공유되지만 새 필드는 CRSF 파서만 쓰므로 부작용이 없다.

### 2-4. 수신 파싱 — `src/protocol/crsf_uart.c` 491-494행 교체

```c
    case TYPE_FLIGHT_MODE:
    {
        s32 count = (s32)telemetryRxBuffer[1] - 3;   // len - type(1) - NUL(1) - CRC(1) = 글자 수
        if (count > 15)
            count = 15;
        if (count > 0) {
            memcpy(Telemetry.flight_mode, &telemetryRxBuffer[3], count);
            Telemetry.flight_mode[count] = 0;
        }
        memcpy(&value, &telemetryRxBuffer[3], 4);   // 변경 감지용 s32 (아래 설명)
        if (count > 3)
            value = (value & 0x00ffffff) | ((u32)(u8)Telemetry.flight_mode[count-1] << 24);
        set_telemetry(TELEM_CRSF_FLIGHT_MODE, value);
    }
    break;
```

설계 노트:

- **전체 문자열**은 `Telemetry.flight_mode[]`에, **변경 감지용 s32**는 기존 `value[TELEM_CRSF_FLIGHT_MODE]`에 유지한다. 모니터(`PAGE_TelemtestEvent`, telemtest_page.c 146-158행)와 메인 화면 박스(`_main_page.c` 188-197행)는 모두 "s32 값이 변했는가"로 다시 그릴지 판단하므로 이 값이 필요하다.
- s32는 **앞 3글자 + 마지막 글자**를 담는다. `NORMAL*` ↔ `NORMAL␣`(무장 전환)은 앞 4글자가 같아 감지가 안 되지만, 마지막 글자(`*`/`␣`)가 달라 다시 그린다. `GPS-WAIT` ↔ `GPS-RESCUE*`도 마지막 글자로 구분된다.
- 같은 `initialize()`(crsf_uart.c 734행)의 `#if HAS_EXTENDED_TELEMETRY` 블록에 버퍼 초기화 1줄을 추가한다:

```c
    CBUF_Init(receive_buf);
    telemetryRxBufferCount = 0;
    Telemetry.flight_mode[0] = 0;   // ← 추가: 모델 전환/재초기화 시 이전 비행모드 잔상 제거
    crsf_link_seen = 0;
```

### 2-5. 메인 화면 박스 — 6글자 제한 — `src/telemetry/telem_crsf.c` 70행 교체

메인 화면 박스의 값은 `show_box_cb()`(`src/pages/common/_main_page.c` 65-89행) → `TELEMETRY_GetValueStr()` → `_crsf_str_by_value()`로 나온다. 여기서 잘라준다.

```c
/* _crsf_str_by_value() 안, 기존 70행을 교체 */
    case TELEM_CRSF_FLIGHT_MODE:
        strncpy(str, Telemetry.flight_mode, 6);   // 메인 화면 박스: 6글자 제한
        str[6] = 0;
        break;
    /* 기존: memcpy(str, &value, 4); str[4]=0; */
```

**6글자 근거** (BOX_W=113px, `main_page.c` 34행):

- 라벨 박스는 문자열을 **클리핑하지 않는다**(`GUI_DrawLabelHelper`, `src/gui/320x240x16/_label.c` 16-60행 — 폭 계산 후 위치에 그릴 뿐 잘라주지 않음). 그러므로 코드에서 미리 잘라야 박스 밖으로 글자가 흘러넘치지 않는다.
- Big-box 폰트 `23bold`(`internal-storage/media/config.ini` `[font-bigbox]`)의 대문자 폭은 BDF 기준 15~19px + 자간 1px(CHAR_SPACING, `lcd_string.c` 47행). 최악의 실제 문자열 6글자 `NORMAL`(N17+O19+R16+M19+A16+L12+자간5) ≈ **104px ≤ 113px**. 7글자 `NORMAL*`(≈117px)는 초과한다.
- Small-box 폰트 `18bold`는 여기보다 좁아 6글자에 더 여유가 있다. 두 박스가 같은 `show_box_cb`를 쓰므로 **제한은 넉넉한 쪽(Big-box) 기준 6자**가 안전하다.

| FC 문자열 | 메인 박스 표시(6글자) | 비고 |
|---|---|---|
| `DISABLED␣` | `DISABL` | |
| `GPS-WAIT␣` | `GPS-RE` | GPS-WAIT/RESCUE는 박스에서 구분 안 됨 → 모니터 하단으로 확인 |
| `FAILSAFE*` | `FAILSA` | |
| `GPS-RESCUE*` | `GPS-RE` | 〃 |
| `RESCUE*` | `RESCUE` | 전체 표시 |
| `HORIZON*` | `HORIZO` | |
| `ANGLE*` | `ANGLE` | 전체 표시 |
| `NORMAL*` / `NORMAL␣` | `NORMAL` | **무장 `*`는 잘린다** → 무장 여부는 모니터 하단에서 확인 |

> 참고: 무장 마크까지 박스에 보이게 하려면 7글자가 필요한데 113px를 초과한다. 무장 상태 화면 표시가 중요하면 모니터 하단 행(2-6)을 쓰거나, 박스 전용 표기(예: 5글자 뒤 `*` 추가)를 별도로 설계해야 한다. 이 문서에서는 단순 원칙(앞 6글자)으로 확정한다.

### 2-6. 모니터 하단 전체 표시 — `src/pages/320x240x16/telemtest_page.c`

모니터의 값 콜백 `telem_cb`는 `TELEMETRY_GetValueStr()`(= 6글자 잘린 문자열)을 쓴다. **전체 문자열만을 위한 전용 콜백**을 추가하고, FMode 행에만 걸어준다.

`#include "../common/_telemtest_page.c"` 아래에 추가:

```c
static const char *fmode_cb(guiObject_t *obj, const void *data)
{
    (void)obj; (void)data;
    strcpy(tempstring, Telemetry.flight_mode);   // 전체 문자열
    return tempstring;
}
```

`show_page()`의 값 상자 생성부(108-109행)를 분기한다:

```c
        GUI_CreateLabelBox(&gui->value[i], ptr->value.x + TELEM_OFFSET_X, ptr->value.y + TELEM_OFFSET_Y,
                           ptr->value.width, ptr->value.height, &TELEM_ERR_FONT,
                           ptr->source == TELEM_CRSF_FLIGHT_MODE ? fmode_cb : telem_cb,
                           NULL, (void *)(long)ptr->source);
```

- `TELEM_CRSF_FLIGHT_MODE`(17)을 레이아웃에 쓰는 프로토콜은 CRSF뿐이므로 별도의 타입 검사는 필요 없다.
- 갱신 감지·2초 경과 붉은색 전환(`TELEMETRY_IsUpdated`)은 `PAGE_TelemtestEvent`가 소스 인덱스 기준으로 처리하므로 수정이 필요 없다.
- FMode 행의 좌표는 3절 완성 레이아웃에서 **화면 최하단(y=200), 값 상자 폭 240px**로 잡는다. `GPS-RESCUE*`(10글자, 모니터 값 폰트 기준 약 85~110px)가 넉넉히 들어온다.

---

## 3. 구현 2 — RF Mode

- **이미 모든 것이 갖춰져 있다**: `TYPE_LINK` 파싱(crsf_uart.c 382-403행)에서 `value[TELEM_CRSF_RF_MODE]`(인덱스 6) 저장, `_crsf_short_name`의 `RFMode`, `_crsf_get_max_value`의 10(→ 알람 소스 선택 가능). 부족한 것은 **모니터 칸**뿐이다.
- 3절 레이아웃에서 링크 통계 왼쪽 열(y=120)에 행을 추가한다.
- 값은 모듈이 정의한 raw 모드 번호다(예: TBS 150Hz/50Hz/…, ELRS 펌웨어별 상이). **장치별로 의미가 달라 텍스트 매핑은 하지 않고** 숫자 그대로 표시한다 — 이는 기존 `_crsf_str_by_value`의 `RFMode` 케이스(raw)와 일관된 정책이다.

---

## 4. 구현 3 — 테일 로터 RPM (RPM_2)

### 4-1. Rotorflight 송신 형식

`src/main/telemetry/crsf.c` 414-420행(`crsfFrameRPM`):

```
0x0C 프레임: [Source ID 1바이트(=0)] [메인 로터 RPM 24비트] [테일 로터 RPM 24비트]
```

메인 = `telemetrySensorValue(TELEM_HEADSPEED)`(= `getHeadSpeed()`), 테일 = `TELEM_TAILSPEED`. 현재 Devo8S 파서는 첫 24비트(`RPM1`)만 읽고 테일 값을 버린다(주석 "ignore source id and display only first value"). ESC 온도(두 번째 16비트)와 달리 **테일 RPM은 구현 대상**이다.

### 4-2. 열거형 — `src/telemetry.h` 194-202행

**반드시 맨 뒤**(`TELEM_CRSF_VTX_PITSW`와 `TELEM_CRSF_LAST` 사이)에 추가한다.

```c
typedef enum {
    /* ... 기존 1~36 유지 (중간에 끼우지 말 것) ... */
    TELEM_CRSF_VTX_PITSW,
    TELEM_CRSF_RPM_2,      // ← 추가: 테일 로터 RPM (0x0C 두 번째 24비트)
    TELEM_CRSF_LAST
} crossfire_telem_t;
```

- 새 인덱스는 37, `TELEM_CRSF_LAST` = 38. `TELEM_VALS`는 여전히 `TELEM_DSM_LAST`(70)가 최대이므로 GPS 공용 번호(70~76)와 `NUM_TELEM`(76)이 그대로다.
- 기존에 저장된 model.ini의 알람/박스 소스 인덱스는 뒤가 아니라 중간이 안 밀리므로 **전부 무효화되지 않는다**. 새 항목은 소스 목록 맨 끝에 붙는다.

### 4-3. 파서 — `src/protocol/crsf_uart.c` 535-540행

```c
    case TYPE_RPM:  // first value = main rotor, second value = tail rotor
      if (getCrossfireTelemetryValue(3, &value, 1))
        set_telemetry(TELEM_CRSF_RPM_SRC, value);
      if (getCrossfireTelemetryValue(4, &value, 3))
        set_telemetry(TELEM_CRSF_RPM_1, value);
      if (getCrossfireTelemetryValue(7, &value, 3))      // ← 추가: 두 번째 24비트 = 테일 RPM
        set_telemetry(TELEM_CRSF_RPM_2, value);
      break;
```

- `getCrossfireTelemetryValue()`(288-300행)는 `index + len > 프레임길이+1`이면 0을 반환하므로, 두 번째 값이 없는 짧은 RPM 프레임(다른 장치)은 **자동으로 건너뛴다**. Rotorflight의 RPM 프레임은 길이 9로 두 값이 항상 함께 온다.
- 단위는 rpm, 정수 raw 값 — `RPM_1`과 동일한 취급이다.

### 4-4. 이름·단위·알람 — `src/telemetry/telem_crsf.c`

```c
/* _crsf_str_by_value() */
    case TELEM_CRSF_RPM_2: _get_value_str(str, value, 0, '\0'); break;   // rpm (RPM_1과 동일)

/* _crsf_short_name() */
    case TELEM_CRSF_RPM_2: strcpy(str, _tr("RPM2")); break;

/* _crsf_name() */
    case TELEM_CRSF_RPM_2: strcpy(str, _tr("RPM 2")); break;   // 화면 표기는 "RPM2" 사용

/* _crsf_get_max_value() — 알람 임계값 설정이 가능해진다 */
    case TELEM_CRSF_RPM_2: return 100000; break;   // rpm 상한 (임계 선택용)
```

- `_crsf_get_max_value`에 값을 주면 `Telemetry config`의 소스 선택 루프(`_telemconfig_page.c` 36-59행, max=0 항목 건너뛰기)에 잡히고, 임계값 선택(`limit_cb`)은 min=0/max=100000에 맞춰 스텝이 자동 조정된다(이미 RPM_1이 같은 경로를 쓴다).
- `TELEM_CRSF_RPM_1`의 max는 지금 0이라 알람을 못 건다. **별개의 선택 개선**으로 `TELEM_CRSF_RPM_1: return 100000`도 함께 넣을 수 있다(값 범위만 넓히는 것이므로 기존 설정에 영향 없음).

### 4-5. (선택) 음성 알람 단위 — `src/telemetry.c` 489-507행 CRSF 스위치

```c
                case TELEM_CRSF_RPM_2: MUSIC_PlayValue(telem_music, telem_value, VOICE_UNIT_RPM, 0); break;
```

`RPM_1`(503행)과 같은 패턴. RPM_2에 알람을 걸고 음성 안내를 켰을 때만 동작한다.

---

## 5. 구현 4 — GPS 지상속도 / 고도 / 위성수

- **수신·변환·이름 전부 이미 구현돼 있다.** `case TYPE_GPS`(crsf_uart.c 350-380행)가 위도/경도/지상속도/진행방향/고도/위성수를 전부 변환해 저장하고, `TELEMETRY_GetValueStrByValue()`(telemetry.c 159-260행)와 `TELEMETRY_ShortName()`(251-272행)의 GPS 케이스, `TELEMETRY_SetUpdated`가 모두 GPS 인덱스(70~76)를 처리한다. 모니터 콜백 체인(`telem_cb`/`label_cb`/`PAGE_TelemtestEvent`)도 소스 인덱스만 넘기면 끝난다.
- 따라서 **모니터 칸만 추가한다.**(3절) 배치는 지상속도/고도는 폭이 필요하므로 하단부 넓은 자리에, 위성수는 왼쪽 열에 둔다.
- GPS 고도는 Rotorflight의 **추정 고도**로 기존 `Alt`(`0x09`)와 사실상 같은 값이다(선행 조사 2-3 확인). Alt 행과 값이 중복되지만 "남는 항목은 구현" 원칙에 따라 표시하고, 불필요하면 이 행만 레이아웃에서 빼면 된다. GPS 묶음(`GPS` 72)을 켤 때만 갱신된다는 점이 Alt와 다르다.
- 단위는 조종기 설정(`Transmitter.telem`의 `TELEMUNIT_FEET`)에 따라 `km/h→mph`, `m→ft` 자동 변환이 이미 붙어 있다.
- **GPS를 메인 화면 박스 소스로 넣지 않는다.** `TELEMETRY_GetNumTelemSrc()`(telemetry.c 316-325행)의 CRSF 범위(1~36)를 유지한다. 이 경계(`get_boxval()`/`show_box_cb()`의 `NUM_TELEM`=69 기준, `_main_page.c` 60행)를 무너뜨리면 기존 model.ini의 저장 소스가 채널 값으로 오해석된다(선행 조사 방법 C의 경고). 모니터 행은 이런 부작용 없이 인덱스를 직접 쓴다.
- GPS 위도/경도/진행방향은 제외 확정(1절 #9~11)이므로 레이아웃에 넣지 않는다.

---

## 6. 완성 모니터 레이아웃 (20칸)

`src/pages/320x240x16/telemtest_page.c`의 `crsf_layout`(57-80행)을 아래 전체 코드로 교체한다. 화면 320×240, 페이지 헤더 약 30px, 행 높이 18px·피치 20px 기준.

| y | 왼쪽(x15) | 가운데(x115) | 오른쪽(x210) |
|---:|---|---|---|
| 40 | rxRSSI1 | txRSSI | Volt |
| 60 | rxRSSI2 | txPower | Curr |
| 80 | rxQual | txSNR | Alt |
| 100 | rxSNR | txQual | Vario |
| 120 | **RFMode**(신규) | **RPM2**(신규, 테일) | RPM1 |
| 140 | **Sats**(신규) | — | TEMP1 |
| 160 | **Speed**(신규, 값 폭 140) | — | — |
| 180 | **Altitude**(신규, GPS) | — | — |
| 200 | **FMode**(신규, 전체 문자열, 값 폭 240) | — | — |

```c
const struct telem_layout crsf_layout[] = {
    // 링크 통계(수신기 측)
    {{15, 40, 40, 18}, {60, 40, 40, 18}, TELEM_CRSF_RX_RSSI1},
    {{15, 60, 40, 18}, {60, 60, 40, 18}, TELEM_CRSF_RX_RSSI2},
    {{15, 80, 40, 18}, {60, 80, 40, 18}, TELEM_CRSF_RX_QUALITY},
    {{15, 100, 40, 18}, {60, 100, 40, 18}, TELEM_CRSF_RX_SNR},
    {{15, 120, 45, 18}, {60, 120, 40, 18}, TELEM_CRSF_RF_MODE},        // 신규: RF 모드 번호
    // 링크 통계(송신기 측)
    {{115, 40, 40, 18}, {160, 40, 40, 18}, TELEM_CRSF_TX_RSSI},
    {{115, 60, 40, 18}, {160, 60, 40, 18}, TELEM_CRSF_TX_POWER},
    {{115, 80, 40, 18}, {160, 80, 40, 18}, TELEM_CRSF_TX_SNR},
    {{115, 100, 40, 18}, {160, 100, 40, 18}, TELEM_CRSF_TX_QUALITY},
    // GPS
    {{15, 140, 40, 18}, {60, 140, 40, 18}, TELEM_GPS_SATCOUNT},          // 신규: 위성수
    {{15, 160, 45, 18}, {65, 160, 140, 18}, TELEM_GPS_SPEED},            // 신규: 지상속도
    {{15, 180, 65, 18}, {85, 180, 120, 18}, TELEM_GPS_ALT},              // 신규: GPS 고도
    // 배터리
    {{210, 40, 40, 18}, {253, 40, 40, 18}, TELEM_CRSF_BATT_VOLTAGE},
    {{210, 60, 43, 18}, {253, 60, 55, 18}, TELEM_CRSF_BATT_CURRENT},
    // 고도 / 변속도
    {{210, 80, 40, 18}, {253, 80, 40, 18}, TELEM_CRSF_ALTITUDE},
    {{210, 100, 40, 18}, {253, 100, 40, 18}, TELEM_CRSF_VERTSPD},
    // 회전수: 메인(오른쪽) / 테일(가운데) — 같은 행에 배치
    {{210, 120, 40, 18}, {253, 120, 40, 18}, TELEM_CRSF_RPM_1},
    {{115, 120, 40, 18}, {160, 120, 45, 18}, TELEM_CRSF_RPM_2},          // 신규: 테일 RPM
    // 온도 (FC MCU)
    {{210, 140, 40, 18}, {253, 140, 40, 18}, TELEM_CRSF_TEMP_1},
    // 비행 모드 — 전체 문자열, 모니터 최하단
    {{15, 200, 45, 18}, {65, 200, 240, 18}, TELEM_CRSF_FLIGHT_MODE},
    {{0, 0, 0, 0}, {0, 0, 0, 0}, 0},
};
```

레이아웃 자체 검증(중요):

- **칸 수 20 ≤ 31**(`guiobj.h` `label[31]/value[31]`). `show_page()`의 인덱스 루프가 그대로 동작한다.
- 모든 상자 x+w ≤ 320, y+h ≤ 218 ≤ 240. 상자 간 겹침 없음(동일 y 행 내 좌우 분리, 행 피치 20 > 높이 18). — `utils/test_crsf.c`의 모의 `GUI_CreateLabelBox`(251-258행)가 `PAGE_TelemtestInit(0)` 호출 시 **상자 겹침과 화면 범위 초과를 자동 검사**하므로, 교체 후 `sh utils/test_crsf.sh`가 통과하면 좌표는 기계적으로 확인된 것이다.
- FMode 행은 `show_page()`에서 2-6의 분기로 `fmode_cb`가 걸린다. 라벨은 기존 `label_cb` → `FMode:`.
- GPS 고도 라벨 `Altitude:`는 15normal 기준 약 60px로 라벨 폭 65 안에 들어온다. 좌표는 실화면에서 미세 조정해도 되며, 조정 후 테스트를 다시 통과시킨다.

---

## 7. 알람·음성 정책 정리

| 소스 | 알람 임계값 설정 | 음성 단위 | 비고 |
|---|---|---|---|
| FMode | 불가 (max=0, 기존 유지) | — | 문자열이라 수치 알람 대상 아님 |
| RFMode | 가능 (max=10, 기존) | raw 숫자 | 모듈 의존 값이라 실용성 낮음 — 선택 사항 |
| RPM2(테일) | **가능 (max=100000, 신규)** | VOICE_UNIT_RPM (4-5, 선택) | 테일 RPM 이상 감시에 사용 |
| GPS 속도/고도/위성수 | 불가 (소스 범위 1~36 유지 → 알람 선택 목록에 미등장) | — | 모니터 표시 전용 |

알람이 걸리면 모니터·메인 박스 양쪽에서 기존 규칙(2초 무갱신·임계 초과 시 `TELEM_ERR_FONT` 붉은색 점멸, `PAGE_TelemtestEvent` 134-160행)을 그대로 따른다. 새로 추가한 GPS/FMode 하단 행도 2초 무갱신 시 붉은색으로 바뀐다.

---

## 8. Rotorflight(FC) 측 설정 체크리스트

Devo8S만 고쳐서는 값이 오지 않는다. Configurator의 **Telemetry Sensors** 또는 CLI에서:

1. `crsf_telemetry_mode = NATIVE` (기본값 CUSTOM — `0x88`은 이 구현의 범위 밖).
2. NATIVE 카테고리에서 필요한 묶음 선택: `BATTERY`(2), `ALTITUDE`(58), `ATTITUDE`(64), `GPS`(72), `FLIGHT_MODE`(89), `RPM`(108), `TEMP`(109).
   - **테일 RPM 표시에는 `RPM`(108) 묶음이 필수**다. 묶음 하나에 메인+테일이 함께 실려 온다.
   - **GPS 속도/고도/위성수에는 `GPS`(72) 묶음이 필수**이고, Rotorflight 빌드에 `USE_GPS`가 포함돼 있고 GPS 기능이 켜져 있어야 한다(선행 조사 2-3·rotorflight.md 참조). GPS 미장착 기체면 이 묶음을 빼는 편이 전송량 절약이다.
3. 테일 RPM이 0으로 보일 수 있는 정상 상태: ESC 텔레메트리(또는 테일 RPM 소스)가 비활성이면 `getTailSpeed()`가 0을 실어 보낸다. 센서 구성을 먼저 확인한다.
4. 전송 주기: 묶음당 기본 100ms, 7개 전체 선택 시 1주기 최대 약 0.8초(rotorflight.md 3절) — Devo8S의 2초 시효 안쪽이라 모니터가 붉게 변하지 않는다.
5. 링크 통계(rxRSSI1/2, rxQual, rxSNR, txRSSI, txPower, txSNR, txQual, **RFMode**)과 FMode를 제외한 FC 값은 위 묶음 선택에 따라서만 온다. RFMode는 수신기/모듈이 만들므로 FC 설정과 무관하게 항상 갱신된다.

---

## 9. 검증

### 9-1. 호스트 회귀 테스트 확장 — `utils/test_crsf.c`

기존 `test_sensor_units()` 패턴(`processCrossfireTelemetryFrame()`에 합성 프레임 직접 주입)대로 아래를 추가한다. 주소·길이·CRC는 기존 `wire_frame()`(162행)이 붙여준다.

| 목적 | 타입+페이로드(16진수) | 기대 결과 |
|---|---|---|
| 테일 RPM (기존 프레임 재사용, 290행) | `0C 00 00 07 08 00 23 28` | `RPM1`="1800", **신규** `RPM2`="9000", `TELEMETRY_IsUpdated(TELEM_CRSF_RPM_2)` 참 |
| FMode 전체 문자열 | `21 4E 4F 52 4D 41 4C 2A 00` (`NORMAL*`) | `Telemetry.flight_mode` == `"NORMAL*"`, `TELEMETRY_GetValueStr(TELEM_CRSF_FLIGHT_MODE)` == `"NORMAL"`(6글자), s32 마지막 바이트 == `'*'` |
| FMode 무장 전환 | `21 4E 4F 52 4D 41 4C 20 00` (`NORMAL␣`) | s32 값이 위와 달라야 함(갱신 감지), `flight_mode` == `"NORMAL␣"` |
| GPS (기존 308행 프레임) | `02 …` | 속도 `36.000km/h`, 고도 `100.000m`, 위성수 9 — 모니터 행 추가 후 `PAGE_TelemtestInit(0)`의 겹침 검사 통과 |
| 짧은 RPM 프레임(비-Rotorflight) | `0C 00 00 07 08` (len=6) | `RPM_2` 미갱신 — `getCrossfireTelemetryValue` 길이 검사 |

권장 assert 예(테스트 코드):

```c
    assert(!strcmp(TELEMETRY_GetValueStr(tempstring, TELEM_CRSF_RPM_2), "9000"));
    assert(!strcmp(Telemetry.flight_mode, "NORMAL*"));
    assert(!strcmp(TELEMETRY_GetValueStr(tempstring, TELEM_CRSF_FLIGHT_MODE), "NORMAL"));
```

실행: `sh utils/test_crsf.sh` (PC에서 gcc로 빌드·실행, 실기 불필요).

### 9-2. 펌웨어 빌드

```sh
cd src
make devo8     # ROM/RAM 증가 확인 (이 문서의 변경은 RAM +32B, ROM 수십 바이트 수준 예상)
make test
```

### 9-3. 실기 확인 목록

1. ELRS 수신기 + 모듈 + Rotorflight FC 연결, 모니터 진입.
2. FMode 하단 행: 무장/무장 해제 전환 시 `NORMAL*` ↔ `NORMAL␣` 전체 문자열이 바뀌어 그려지는지, 끝의 `*`가 보이는지.
3. 메인 화면 Big-box/Small-box에 `FMode` 소스 배치 → 6글자로 표시되는지, 박스 밖으로 흘러넘치지 않는지(23bold 기준).
4. RPM2 행: 스핀업 시 테일 RPM이 메인 RPM의 약 5배(기어비) 수준으로 따라오는지.
5. RFMode 행: 모듈 RF 모드 변경(예: ELRS 50Hz↔150Hz) 시 숫자가 바뀌는지.
6. GPS 행: GPS 미선택 시 붉은색(무갱신), `GPS`(72) 켜면 갱신.
7. 2초 이상 수신 중단 시 전 항목 붉은색 복귀(`crsf_signal_lost`).
8. 기존 model.ini를 그대로 읽어들여 기존 박스·알람 설정이 깨지지 않는지(열거형 맨 뒤 추가의 확인).

---

## 10. 변경 파일 요약

| 파일 | 위치 | 변경 |
|---|---|---|
| `src/telemetry.h` | 194-202행 열거형, 242-248행 구조체 | `TELEM_CRSF_RPM_2` 맨 뒤 추가 / `flight_mode[16]` 필드 추가 |
| `src/protocol/crsf_uart.c` | 491-494행, 535-540행, 734행 `initialize()` | FMode 전체 저장+s32 트릭 / RPM 두 번째 24비트 파싱 / 버퍼 초기화 |
| `src/telemetry/telem_crsf.c` | 70행(교체), `_crsf_short_name`/`_crsf_name`/`_crsf_get_max_value` | FMode 6글자 제한 표시 / `RPM2`·`RPM 2` 이름 / max 100000 |
| `src/pages/320x240x16/telemtest_page.c` | 57-80행 레이아웃(교체), `fmode_cb` 추가, `show_page()` 분기 | 20칸 레이아웃 + FMode 하단 전체 문자열 |
| `src/telemetry.c` (선택) | 489-507행 CRSF 음성 스위치 | `RPM_2` → `VOICE_UNIT_RPM` |
| `utils/test_crsf.c` | `test_sensor_units()` 등 | 9-1의 확장 assert |

구현 후 저장소 문서 정리(별건): `crsflegacy.md`(15칸 기준)와 `telemetry.md`(7칸 시절 기록)는 본 구현 후 20칸 기준으로 갱신한다.

---

## 11. 참고 — 제외 항목의 현재 동작 (요약)

- Cap/Remain/Pitch/Roll/Yaw/RPMsrc/TmpSrc/ANT(8개): 계속 파싱·저장되며 메인 화면 박스 소스(1~36 범위)로 수동 배치는 가능. 모니터에는 올라가지 않는다. 알람은 max≠0 항목만(Cap, Pitch/Roll/Yaw, ANT).
- GPS 위도/경도/진행방향(3개): 계속 저장되지만 화면 경로가 없다. 소스 선택 범위 확장은 model.ini 호환성을 깨므로 하지 않는다(선행 조사 방법 C 참조).
- ESC 온도: `0x0D` 두 번째 16비트는 계속 읽히지 않고 버려진다. TEMP1은 FC MCU 온도다.
- 자세 도(°) 단위 개선: Pitch/Roll/Yaw 제외와 함께 무효화. 저장(mrad)·표시(`R`)·알람 범위(±7)는 현행 유지.

---

## 부록 A. 소스 위치 인덱스 (이 문서에서 참조한 코드)

| 역할 | 파일 | 위치 |
|---|---|---|
| CRSF 수신·프레임 분기 | `src/protocol/crsf_uart.c` | `processCrossfireTelemetryFrame()` 342-550행 |
| `set_telemetry`/값 읽기 도우미 | 〃 | 275-280행 / `getCrossfireTelemetryValue` 288-300행 |
| CRSF 초기화 | 〃 | `initialize()` 734행 |
| CRSF 항목 열거형 | `src/telemetry.h` | `crossfire_telem_t` 164-202행, GPS 공용 209-217행, `struct Telemetry` 242-248행 |
| 이름·단위·알람 범위 | `src/telemetry/telem_crsf.c` | 62-227행 |
| GPS 문자열 변환·이름 | `src/telemetry.c` | 159-260행 |
| 소스 선택 범위 | 〃 | `TELEMETRY_GetNumTelemSrc()` 316-325행 |
| 모니터 고정 배치·이벤트 | `src/pages/320x240x16/telemtest_page.c` | `crsf_layout` 57-80행, `PAGE_TelemtestEvent` 134-160행 |
| 모니터 공용 콜백 | `src/pages/common/_telemtest_page.c` | 31-45행 |
| 모니터 GUI 객체 한도 | `src/pages/320x240x16/guiobj.h` | 207-211행 |
| 메인 박스 값·갱신 판정 | `src/pages/common/_main_page.c` | `get_boxval` 50-63행, `show_box_cb` 65-89행, 박스 갱신 166-204행 |
| 박스 크기 | `src/pages/320x240x16/main_page.c` | `BOX_W` 34행(113px) |
| 라벨 그리기(클리핑 없음) | `src/gui/320x240x16/_label.c` | 16-60행 |
| 알람 소스/임계값 선택 | `src/pages/common/_telemconfig_page.c` | 36-59행, `limit_cb` 80-114행 |
| 음성 알람 단위 매핑 | `src/telemetry.c` | 489-507행 |
| 회귀 테스트(프레임 주입·레이아웃 겹침 검사) | `utils/test_crsf.c` | `wire_frame` 162행, 모의 `GUI_CreateLabelBox` 245-266행 |
| Rotorflight NATIVE 등록표 | rotorflight `src/main/telemetry/crsf.c` | 719-729행 |
| Rotorflight RPM/TEMP/FMode 프레임 생성 | 〃 | 414-420행 / 428-434행 / 468-499·527-536행 |
