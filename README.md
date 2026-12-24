# Deviation firmware for RC transmitters
The Deviation firmware project is hosted at http://www.deviationtx.com

※ 해당 사이트(http://www.deviationtx.com)는 폐쇄·중지되었습니다.

# Devo8S 로컬 저장소 작업 설명

이 저장소는 Deviation 펌웨어를 **Devo8** 하드웨어와 **emu_devo8** 에뮬레이터 타겟으로만 트리밍한 포크입니다. 사이트 폐쇄 이후 로컬에서 수행한 주요 작업 내용은 다음과 같습니다.

## 1. CRSF / ELRS 텔레메트리 구현 (중심)

Rotorflight(및 ELRS 호환 수신기)의 CRSF **Legacy(NATIVE)** 텔레메트리를 Devo8S 기본 모니터 화면에 표시하도록 구현했습니다.

### 주요 변경
- **모니터 레이아웃 재구성** (`src/pages/320x240x16/telemtest_page.c`): 링크 통계 8칸(rxRSSI1/2, rxQual, rxSNR, txRSSI, txPower, txSNR, txQual) 보존 + FC 센서 7개(Volt, Curr, FMode, Alt, Vario, RPM1, TEMP1) 추가. 종류별(수신 링크 / 송신 링크 / 배터리 / 비행 모드 / 고도 / 회전수 / 온도)로 3열 배치.
- **테일 RPM(RPM2) 디코딩**: `0x0C` RPM 프레임의 두 번째 24비트 값(`TELEM_CRSF_RPM_2`) 추가 디코딩.
- **Flight Mode 전체 문자열**: 기존 4바이트만 저장하던 것을 전체 문자열(`Telemetry.fmode[16]`)로 저장. 무장 표시(`*`) 보존. 모니터는 전체 문자열, 메인 박스는 7자(`Main RPM` 등)로 제한 표시.
- **RFMode 단위 수정**: `%` 단위 버그 수정, 모드 번호(raw) 그대로 표시.
- **GPS 항목 추가**: GSpd(속도), Sats(위성 수), GAlt(고도)를 모니터에 추가(위도/경도/진행방향 제외).
- **`TELEMETRY_GetMonitorStr` 신규**: 모니터 전용 문자열 함수로 FMode 전체/GPS 축약 문자열 처리. 메인 화면·알람 경로는 기존 `TELEMETRY_GetValueStr` 미변경.
- **이름 통일**: RPM1→`Main`/`Main RPM`, RPM2→`Tail`/`Tail RPM`, FMode `NORMAL`→`READY`, `NORMAL*`→`ARMING`.
- **수신기 신호 끊김 표시**: 2초 동안 유효 프레임이 없으면 모든 모니터 항목이 붉은색(`TELEM_ERR_FONT`)으로 표시(`crsf_signal_lost`, `TELEM_ERROR_TIME`).

### 관련 파일
- `src/protocol/crsf_uart.c` — CRSF 프레임 디코딩, 신호 끊김 감지
- `src/telemetry/telem_crsf.c` — 문자열·이름·단위·알람 범위
- `src/telemetry.c` — `TELEMETRY_GetMonitorStr`, GPS 약어(GAlt, GSpd)
- `src/telemetry.h` — `TELEM_CRSF_RPM_2`, `fmode` 버퍼, `TELEMETRY_GetMonitorStr` 선언
- `src/pages/320x240x16/telemtest_page.c` — 모니터 20칸 레이아웃
- `src/pages/common/_telemtest_page.c` — 모니터 값 콜백
- `crsflegacy.md` — 구현 설계 문서
- `utils/test_crsf.c` — 호스트 테스트(ASan/UBSan 통과)

## 2. 터치 저하 원인 분석 및 수정안 (`touch.md`)

Devo8S 터치 감도 저하(거의 동작 안 함)에 대한 원인 분석 및 수정 코드 초안입니다.

### 주요 원인
- SPI1 속도 18 MHz가 터치 칩(ADS7843/XPT2046) 스펙(최대 2 MHz)을 9배 초과
- `read_channel()` 무한 busy-wait (타임아웃 없음)
- 캘리브레이션 기본값 0 → 좌표 (0,0) 고정
- 메인 루프 블로킹 증가 → 터치 샘플링 지연
- 압력(Z1/Z2) 검증·디바운스 없음
- PENIRQ 풀업 약함(내부 40 kΩ만)
- 제어 레지스터 RESET(0xA5) 전송(XPT2046 비호환)

### 수정 패치 (7개)
패치 1(속도 분리) → 패치 2(타임아웃) → 패치 3(기본값) → 패치 4(백업/복원) → 패치 5(우선순위/스로틀) → 패치 6(압력/디바운스) → 패치 7(RESET 제거)

## 3. 이미지 최적화 (`imagemake.md`)

Devo8S LCD(320×240 16비트)에 부담이 적은 이미지 포맷 가이드입니다.

### 권장 포맷
- **8비트 인덱드 팔레트 BMP(비압축, BI_RGB)**: 픽셀당 팔레트 룩업 1회로 연산 부담 최소
- **16비트 다이렉트 BMP**: 색상 품질은 좋으나 픽셀당 채널 변환 연산 필요
- **행 정렬**: 4바이트 경계 (BMP 표준)

### 디더링
- Floyd-Steinberg / Riemersma / Ordered / 없음(플랫 UI용)
- 원본(16/24비트)에서 **한 번에** 변환해야 이중 양자화 방지

### 관련 파일
- `imagemake.md` — 변환 가이드 및 상세 사양
- `internal-storage/media/` — UI 이미지(63개, 모두 8비트 팔레트 BMP로 변환 완료)
- `internal-storage/modelico/` — 모델 아이콘(14개, 96×96 8비트 팔레트 BMP)

## 4. 빌드 방법

```bash
cd src
make devo8        # 펌웨어 (arm-none-eabi-gcc + libopencm3 서브모듈 필요)
make emu_devo8    # 에뮬레이터 (FLTK 필요)
```

빌드 성공 시 `devo8.elf`가 생성됩니다. `xgettext`/`cpplint` 메시지는 선택적 도구 부재 알림이며 오류가 아닙니다.

## 5. 테스트

```sh
sh utils/test_crsf.sh
```

호스트(gcc, ASan/UBSan)에서 CRSF 텔레메트리 디코딩, 캘리브레이션, 모니터 레이아웃 겹침 검사 등을 수행합니다.

## 6. 내부 저장소 이미지

- `internal-storage/media/` — UI 버튼, 토글, 메뉴, 배경 등 49개 파일
- `internal-storage/modelico/` — 모델 아이콘 14개
- `internal-storage/` — 모델 파일, 레이아웃, 언어 파일 등

※ `modelmnu.bmp`는 512px 폭으로 디코더 버퍼 제한(384px)을 초과하고 참조처도 없어 삭제했습니다.

## 7. 참고

- 원본 Deviation 프로젝트: http://www.deviationtx.com (폐쇄·중지)
- 이 저장소는 Devo8 하드웨어에 특화된 포크입니다.
- CRSF는 Rotorflight/ELRS 호환 수신기의 NATIVE 텔레메트리 모드를 기반으로 합니다.