# Rotorflight CRSF NATIVE GPS 텔레메트리 전송 구조 분석 보고서

본 문서는 Rotorflight 펌웨어가 CRSF NATIVE 모드에서 GPS 속도(GSpd)와 고도(Galt)를 어떻게 인코딩해 전송하는지 분석한 보고서입니다. Devo8S 송신기에서 수신한 GPS 값이 비정상(K 단위, 고도 0 고정, 숫자 불일치)하는 원인을 Rotorflight 측 전송 코드와 대조해 진단하기 위해 작성됩니다.

분석 대상 저장소: `/home/betaflight/rotorflight`
분석 파일: `src/main/telemetry/crsf.c`, `src/main/io/gps.c`, `src/main/io/gps.h`, `src/main/flight/position.c`, `src/main/telemetry/sensors.c`

---

## 1. CRSF NATIVE GPS 프레임 (0x02) 전체 구조

`src/main/telemetry/crsf.c:343-352`의 `crsfFrameGps()` 함수:

```c
static void crsfFrameGps(sbuf_t *dst)
{
    sbufWriteU8(dst, CRSF_FRAMETYPE_GPS);           // 0x02
    sbufWriteS32BE(dst, gpsSol.llh.lat);            // int32, deg / 10,000,000
    sbufWriteS32BE(dst, gpsSol.llh.lon);            // int32, deg / 10,000,000
    sbufWriteU16BE(dst, (gpsSol.groundSpeed * 36 + 50) / 100); // cm/s → km/h/10
    sbufWriteU16BE(dst, gpsSol.groundCourse * 10);  // degrees * 10
    sbufWriteU16BE(dst, getEstimatedAltitudeCm() / 100 + 1000); // cm → m + 1000 offset
    sbufWriteU8(dst, gpsSol.numSat);                // satellites
}
```

### 페이로드 바이트 오프셋

| 오프셋 | 필드 | 타입 | 단위/스케일 | 비고 |
|--------|------|------|-------------|------|
| 0 | 프레임 타입 | u8 | 0x02 | 고정 |
| 1-4 | 위도 | s32BE | deg / 10^7 | gpsSol.llh.lat |
| 5-8 | 경도 | s32BE | deg / 10^7 | gpsSol.llh.lon |
| 9-10 | 지상 속도 | u16BE | km/h × 10 | 변환 공식 적용 |
| 11-12 | 지상 방향 | u16BE | deg × 10 | |
| 13-14 | 고도 | u16BE | m + 1000 오프셋 | 1000 = 0 m |
| 15 | 위성 수 | u8 | 개수 | |

---

## 2. GPS 속도(GSpd) 전송 경로와 단위 문제

### 2.1 Rotorflight 측: groundSpeed 단위

`gpsSol.groundSpeed`의 실제 단위는 **cm/s**입니다.

`src/main/io/gps.c` NMEA 파싱부 (줄 1134, 1224):
```c
gps_Msg.speed = ((grab_fields(string, 1) * 5144L) / 1000L);    // speed in cm/s
...
gpsSol.groundSpeed = gps_Msg.speed;
```

`src/main/io/gps.h`의 `gpsSolutionData_t` 주석은 `groundSpeed`를 "0.1 m/s"라고 표기하지만, 이는 **오류(구식 주석)**입니다. 실제 값은 cm/s입니다.

### 2.2 Rotorflight 측: CRSF 인코딩 공식

`crsf.c:348`:
```c
sbufWriteU16BE(dst, (gpsSol.groundSpeed * 36 + 50) / 100); // cm/s → km/h/10
```

**변환 원리**:
- 1 cm/s = 0.036 km/h
- km/h × 10 단위로 표현: cm/s × 0.036 × 10 = cm/s × 0.36 = cm/s × 36 / 100
- `+ 50`은 반올림(offset)

**예시**:
| 실제 속도 | groundSpeed (cm/s) | CRSF 전송값 (km/h × 10) | 실제 km/h |
|-----------|-------------------|------------------------|-----------|
| 1 m/s | 100 | 36 | 3.6 |
| 10 m/s | 1000 | 360 | 36.0 |
| 20 m/s | 2000 | 720 | 72.0 |

### 2.3 Devo8S 측: CRSF 디코딩 공식

`/home/betaflight/devo8s/src/protocol/crsf_uart.c:361-364`:
```c
if (getCrossfireTelemetryValue(11, &value, 2)) {
    // CRSF sends tenths of km/h, the shared GPS display uses mm/s.
    Telemetry.gps.velocity = ((u16)value * 250u + 4) / 9;
    TELEMETRY_SetUpdated(TELEM_GPS_SPEED);
}
```

**변환 원리**:
- CRSF 값(km/h × 10) → mm/s
- 1 km/h = 1000/36 mm/s ≈ 27.78 mm/s
- km/h × 10 → mm/s: value × (1000/36) / 10 = value × 1000 / 360 = value × 250 / 9
- `(value * 250 + 4) / 9`는 value × 250 / 9의 반올림 버전

**예시**:
| CRSF 값 (km/h × 10) | Devo8S 내부 (mm/s) | 실제 m/s |
|---------------------|-------------------|----------|
| 36 | 1000 | 1.0 |
| 360 | 10000 | 10.0 |
| 720 | 20000 | 20.0 |

### 2.4 Devo8S에서 "K 단위"와 숫자 불일치 원인

**문제 1: 단위 표기 불일치**
- Rotorflight는 CRSF 프레임에 **km/h × 10**을 넣음
- Devo8S는 이를 **mm/s**로 변환해 내부 저장
- Devo8S 화면이 "K"(km/h)로 표시되지만 내부 값은 mm/s라면, 표시 숫자가 360배 차이날 수 있음 (예: 실제 10 km/h → CRSF 100 → Devo8S 내부 2778 mm/s → "K" 모드로 표시하면 2778 km/h로 보임)

**문제 2: groundSpeed 단위 혼동**
- `gps.h` 주석이 "0.1 m/s"라고 적혀 있어 개발자가 dm/s로 오해할 수 있음
- 실제 NMEA 파싱은 cm/s를 사용. 이 불일치가 속도 계산 오류의 근본 원인일 수 있음

**문제 3: 너무 빠르게 변함**
- `groundSpeed`는 GPS 수신 주기(통상 5-10 Hz)마다 갱신되며 필터링 없이 그대로 전송됨
- Devo8S에서도 추가 스무딩 없이 표시되므로 숫자가 급변해 보임
- 비교를 위해선 양쪽 모두 평균값이나 필터링된 값을 봐야 함

---

## 3. GPS 고도(Galt) 전송 경로와 0 고정 문제

### 3.1 Rotorflight 측: getEstimatedAltitudeCm()

`crsf.c:350`:
```c
sbufWriteU16BE(dst, getEstimatedAltitudeCm() / 100 + 1000);
```

**중요**: 여기서 보내는 고도는 **GPS 원시 고도(`gpsSol.llh.altCm`)가 아닙니다**. `src/main/flight/position.c`의 `getEstimatedAltitudeCm()`은 고도 추정 필터의 출력입니다.

`position.c:86-89`:
```c
int getEstimatedAltitudeCm(void)
{
    return lrintf(alt.altitude * 100);
}
```

`position.c:145-156` (고도 소스 선택 로직):
```c
if (alt.haveBaroAlt && alt.baroAltOffset) {
    alt.altitude = alt.baroAlt - alt.baroAltOffset;  // 기압 고도 우선
    alt.variometer = calculateVario(alt.baroAlt);
}
else if (alt.haveGpsAlt && alt.gpsAltOffset) {
    alt.altitude = alt.gpsAlt - alt.gpsAltOffset;    // GPS 고도 (기압 없으면)
    alt.variometer = calculateVario(alt.gpsAlt);
}
else {
    alt.altitude = 0;   // 둘 다 없으면 0
    alt.variometer = 0;
}
```

**고도 소스 우선순위**: 기압(BARO) > GPS > 0

### 3.2 Devo8S 측: CRSF 디코딩 공식

`crsf_uart.c:370-372`:
```c
if (getCrossfireTelemetryValue(15, &value, 2)) {
    Telemetry.gps.altitude = ((u16)value - 1000) * 1000; // offset meters to mm
    TELEMETRY_SetUpdated(TELEM_GPS_ALT);
}
```

**변환 원리**:
- CRSF 값(m + 1000) → mm
- (CRSF 값 - 1000) = 미터 단위 고도
- 미터 × 1000 = mm

**예시**:
| CRSF 값 | Devo8S (mm) | 실제 고도 |
|---------|-------------|-----------|
| 1000 | 0 | 0 m (기준점) |
| 1050 | 50000 | 50 m |
| 1123 | 123000 | 123 m |

### 3.3 Galt가 0으로 고정되는 원인

1. **비무장(Disarmed) 상태 + 기압센서 없음 + GPS 미수신**: `alt.altitude = 0` → CRSF에 1000 전송 → Devo8S에 0 mm 표시
2. **비무장 상태**: 고도 오프셋 보정이 활성화되지만, 실제 비행 고도가 0 기준점으로 보정되므로 지상에서는 0 근처
3. **기압센서 우선**: 무장(Armed) 상태에서 기압센서가 있으면 **기압 고도**가 전송되며, 이는 GPS 고도(`gpsSol.llh.altCm`)와 다를 수 있음. 사용자가 "GPS 고도"를 기대하는데 기압 고도가 오면 혼란 발생
4. **GPS 미수신**: `STATE(GPS_FIX)`가 false면 `alt.haveGpsAlt = false` → 고도 소스 없음 → 0

---

## 4. Rotorflight vs Devo8S 단위 비교 요약

| 항목 | Rotorflight 내부 | CRSF 전송값 | Devo8S 내부 | Devo8S 표시 |
|------|-----------------|-------------|-------------|-------------|
| GPS 속도 | cm/s | km/h × 10 | mm/s | K(km/h) 또는 mm/s |
| GPS 고도 | cm (추정 고도) | m + 1000 | mm | m |
| 위도/경도 | deg × 10^7 | deg × 10^7 | 초 × 1000 | deg |

---

## 5. Devo8S 텔레메트리 오류 진단 및 수정 가이드

### 5.1 GSpd(속도) 오류

**증상**: "K 단위로 보여주고 숫자도 다르다"

**원인 분석**:
- Devo8S는 CRSF 값(km/h × 10)을 mm/s로 변환함
- Devo8S 표시가 km/h(K) 모드라면, 내부 mm/s 값을 km/h로 잘못 환산해 360배 부풀려진 수치 표시 가능성
- 또는 Devo8S가 CRSF 값을 직접 km/h로 오해해 (km/h × 10)을 km/h로 표시해 10배 차이 발생 가능성

**수정 방향**:
1. Devo8S `crsf_uart.c:363`의 변환 공식을 확인: `((u16)value * 250u + 4) / 9`는 mm/s로 변환하는 공식임. 이 값을 km/h로 표시하려면 다시 `/ 1000 * 36` 또는 `value / 10` (km/h × 10 → km/h) 처리가 필요함
2. Rotorflight 측 `gps.h` 주석 "0.1 m/s"를 "cm/s"로 수정해 단위 혼동 방지

### 5.2 Galt(고도) 0 고정 오류

**증상**: "GPS 고도는 0으로 고정되어 있다"

**원인 분석**:
- `getEstimatedAltitudeCm()`은 GPS 원시 고도가 아닌 **추정 고도**이며, 기압센서 우선 로직을 따름
- 비무장 상태 또는 GPS 미수신 시 0 반환
- Devo8S는 (CRSF 값 - 1000) × 1000 mm로 해석하므로, CRSF가 1000을 보내면 Devo8S는 0 m 표시

**수정 방향**:
1. 사용자가 GPS 고도(`gpsSol.llh.altCm`)를 원한다면, `crsfFrameGps()`에서 `getEstimatedAltitudeCm()` 대신 `gpsSol.llh.altCm`을 사용하도록 수정
   - 단, `gpsSol.llh.altCm`은 cm 단위이므로 `/ 100` 필요
   - 예: `sbufWriteU16BE(dst, gpsSol.llh.altCm / 100 + 1000);`
2. 또는 Devo8S 측에서 고도 0을 "데이터 없음"으로 처리하지 않고, CRSF 값 1000을 기준 고도로 인식하도록 설정
3. 고도 소스(기압/GPS) 선택 로직(`position.c`) 확인: `positionConfig()->alt_source`가 GPS 우선으로 설정되어 있는지 확인

### 5.3 속도 값 급변 문제

- `groundSpeed`는 필터링 없이 GPS 주기(5-10 Hz)로 전송됨
- Devo8S에서도 스무딩 없음
- 비교 테스트 시 두 기기 모두 평균값을 내거나, 정지 상태에서 0 근처에서 변동폭을 확인하는 것이 적절함

---

## 6. 관련 소스 코드 참조

### Rotorflight (`/home/betaflight/rotorflight`)

| 파일 | 줄 | 내용 |
|------|----|------|
| `src/main/telemetry/crsf.c` | 343-352 | `crsfFrameGps()` — GPS 프레임(0x02) 인코딩 |
| `src/main/telemetry/crsf.c` | 333-342 | GPS 프레임 페이로드 구조 주석 |
| `src/main/io/gps.c` | 1134 | NMEA 속도 파싱 (cm/s) |
| `src/main/io/gps.c` | 1224 | `gpsSol.groundSpeed` 할당 |
| `src/main/io/gps.h` | 44-51 | `gpsSolutionData_t` 구조체 (groundSpeed 주석 오류) |
| `src/main/flight/position.c` | 86-156 | `getEstimatedAltitudeCm()` — 추정 고도 로직 |
| `src/main/flight/position.c` | 121 | `gpsSol.llh.altCm / 100.0f` — GPS 고도 미터 변환 |
| `src/main/telemetry/sensors.c` | 313 | `TELEM_GPS_GROUNDSPEED` → `gpsSol.groundSpeed` |
| `src/main/telemetry/sensors.c` | 260 | `TELEM_GPS_ALTITUDE` → `getEstimatedAltitudeCm()` |

### Devo8S (`/home/betaflight/devo8s`)

| 파일 | 줄 | 내용 |
|------|----|------|
| `src/protocol/crsf_uart.c` | 350-377 | TYPE_GPS 프레임 파싱 |
| `src/protocol/crsf_uart.c` | 361-364 | 속도 디코딩: `(value * 250 + 4) / 9` → mm/s |
| `src/protocol/crsf_uart.c` | 370-372 | 고도 디코딩: `(value - 1000) * 1000` → mm |
| `src/telemetry/telem_crsf.c` | 62-101 | CRSF 텔레메트리 이름·단위 매핑 |
| `src/telemetry/telem_crsf.c` | 145 | `TELEM_CRSF_RPM_1` → "RPM1" (참조) |
| `src/pages/320x240x16/telemtest_page.c` | 54-63 | CRSF 모니터 화면 고정 배치 |

---

## 7. 요약: 즉시 확인할 사항

1. **Rotorflight GPS 설정 확인** (CLI):
   - `get gps_provider` → UBLOX 또는 NMEA
   - `get gps_ublox_mode` → 공중 모드(AIRBORNE) 확인
   - `status` → GPS FIX 상태, 위성 수

2. **Rotorflight 고도 소스 확인**:
   - 기압센서가 있으면 고도는 **기압 고도**가 전송됨 (GPS 고도 아님)
   - GPS 고도만 보고 싶으면 `crsf.c:350`의 `getEstimatedAltitudeCm()` → `gpsSol.llh.altCm` 변경 검토

3. **Devo8S 속도 표시 단위 확인**:
   - Devo8S 내부 값은 mm/s. 화면이 km/h(K)로 표시된다면 변환 계수 확인 필요
   - CRSF 전송값(km/h × 10)을 그대로 km/h로 보려면 `value / 10`

4. **정지 상태 테스트**:
   - 드론이 정지해 있을 때 GSpd가 0 근처에서 변동하는지, Galt가 기준 고도(이륙점)에서 변동하는지 확인
   - 두 값이 동시에 0에 고정되어 있다면 GPS 수신 자체 문제
