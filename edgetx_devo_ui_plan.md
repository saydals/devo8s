# Jumper T15 Pro (EdgeTX)용 Devo 8S 스타일 Lua 서브시스템 계획 초안

## 1. 목표 및 핵심 컨셉

- **배경**: EdgeTX는 기능이 강력하지만 일반적인 비행/헬기 세팅에 비해 메뉴 구조(Inputs / Mixes / Outputs / Curves / Logical Switches / Special Functions)가 지나치게 복잡함.
- **핵심 아이디어**:
  - **하부 엔진(OS · RF · 실시간 믹싱 · CRSF/ELRS · 4in1)**: 검증된 **EdgeTX 네이티브 C++ 엔진**을 그대로 유지.
  - **상부 UI · 설정 계층**: 사용자가 매일 보는 메인 화면과 채널/믹서/서보 설정만 **DeviationTX(Devo 8S) 방식의 단순한 Lua 서브시스템**으로 구현.
- **안전 원칙**: 비행 중 실시간 서보 믹싱 자체는 Lua(`SCRIPTS/MIXES`)로 돌리지 않고, **설정 시에만 Devo UI(Lua)가 입력을 받아 EdgeTX 네이티브 모델(`Outputs`, `Mixes`, `Curves`, `Timers`)에 즉시 저장**하는 래퍼(Facade) 방식을 채택.



---

## 2. 대상 하드웨어: Jumper T15 Pro

| 항목           | Jumper T15 Pro 사양                                         | Devo 8S 대비 활용 포인트                                                      |
|:-------------- |:----------------------------------------------------------- |:----------------------------------------------------------------------------- |
| **디스플레이** | 3.5인치 IPS 컬러 터치스크린 (**480 × 320**)                 | Devo 8S(`320×240`) 대비 약 1.5배 해상도 — 기존 UI를 선명하게 확대·재배치 가능 |
| **입력 장치**  | 터치스크린, 로터리 휠(Confirm), `MDL`/`RTN`/`PAGE`/`SYS`/`TELE` 버튼 | Devo 8S의 터치 + 6버튼(`L/R/UP/DN/ENT/EXT`)을 T15 Pro 휠/물리 버튼에 1:1 매핑 (아래 2.1 참고) |
| **RF / 모듈**  | 내장 ELRS(CRSF) + 외장 JR 베이(4in1 등)                     | 기존 Devo 8S에서 쓰던 CRSF(Rotorflight), DSMX, FrSky, FlySky 등 전부 호환     |
| **스토리지**   | SD카드 / 내장 스토리지                                      | Lua 스크립트, 아이콘(BMP/PNG), Devo `model*.ini` 프리셋 자유롭게 저장         |

### 2.1 버튼 할당 방법 (Devo 8S → Jumper T15 Pro)

터치스크린 조작과 병행하여, 기존 Devo 8S의 6버튼 조작감을 T15 Pro 물리 입력에 아래와 같이 매핑합니다.

| Devo 8S 버튼 | Jumper T15 Pro 입력 | 주요 동작 (`DevoSetup` 기준) |
|:--- |:--- |:--- |
| **`R` / `L`** | **Scroll Wheel** (로터리 휠 회전) | 좌우 이동, 스핀박스 값 증감, 커브 포인트 이동 |
| **`ENT` (Enter)** | **Confirm** (로터리 휠 클릭) | 항목 선택, 편집 모드 진입 및 확정 |
| **`UP` / `DN`** | **`MDL` (UP) / `RTN` (DN)** | 메뉴·리스트 상하 이동 (`MDL`=위, `RTN`=아래) |
| **`EXT` (Exit)** | **`PAGE`** | 상위 메뉴로 뒤로 가기, 편집 취소, 페이지 닫기 |
| *(미할당)* | **`TELE`** *(추천 활용)* | **Channel & Telemetry Monitor 즉시 토글** — 믹서/리미트 설정 중 서보 출력 바그래프 및 CRSF 텔레메트리 빠른 확인 |
| *(미할당)* | **`SYS`** *(추천 활용)* | **빠른 홈 / 유틸리티** — `DevoSetup` 내부에서 메인 메뉴 복귀 또는 키 매핑 도움말·빠른 저장 오버레이 표시 (메인 화면에서는 EdgeTX 기본 `SYS → Tools` 진입 유지) |

> **구현 메모 (EdgeTX Lua 이벤트 처리)**:
> - `ui.lua`에 입력 추상화 계층을 두어 T15 Pro의 물리 이벤트(`EVT_ROT_*`, `EVT_ENTER_*`, `EVT_MODEL_*`, `EVT_EXIT_*`, `EVT_PAGE_*`, `EVT_SYS_*`, `EVT_TELEM_*`)를 논리 이벤트(`L/R/UP/DN/ENT/EXT/SYS/TELE`)로 변환해 전 페이지가 공통으로 사용합니다.
> - Lua 툴 실행 중 `RTN` 짧은 누름을 `DN`으로 소비(스크립트에서 `0` 반환)하고, `MDL`/`SYS`/`TELE`가 EdgeTX 전역 단축키로 가로채기되지 않고 Lua `run(event)`로 전달되는지 Phase 1 시뮬레이터 및 T15 Pro 실기기에서 우선 검증합니다.

---

## 3. 시스템 아키텍처 (3계층 구조)

```text
┌──────────────────────────────────────────────────────────┐
│  1. DevoMain 위젯 (WIDGETS/DevoMain/)                    │
│     - 480×320 전체 화면 메인 비행 대시보드               │
│     - 좌측 채널/텔레메트리 박스, 중앙 토글/트림, 우측 바 │
│     - CRSF 링크 로스 빨간 경고 박스 등 Devo 8S UX 재현   │
├──────────────────────────────────────────────────────────┤
│  2. DevoSetup 툴 (SCRIPTS/TOOLS/DevoSetup/)              │
│     - Devo 8S 방식의 단순 설정 메뉴                      │
│     - 채널 관리(Reverse/Subtrim/Travel/Failsafe)         │
│     - 서보 믹서(Simple / Expo&DR / Complex / Curve)      │
│     - 타이머 · 텔레메트리 알람 · 메인 레이아웃 설정      │
├──────────────────────────────────────────────────────────┤
│  3. EdgeTX 네이티브 엔진 (C++ 런타임)                    │
│     - Lua API로 기록된 Mix/Output/Curve를 실시간 연산    │
│     - ELRS/CRSF, 4in1 멀티모듈, 텔레메트리 수신 담당     │
└──────────────────────────────────────────────────────────┘
```

---

## 4. Devo 8S 기능 ↔ EdgeTX Lua API 매핑

### 4.1 채널 관리 (Outputs)

Devo의 `Mixer → Limits` (Reverse, Subtrim, Scale+/Scale-, Min/Max, Safety)를 한 화면에 통합.

- **사용 API**: `model.getOutput(ch)`, `model.setOutput(ch, tbl)`
- **제어 항목**:
  - `revert` (리버스)
  - `offset` (서브트림)
  - `min` / `max` (트래블/리미트)
  - `ppmCenter` (센터 오프셋)
  - `name` (채널 이름: AIL, ELE, THR, RUD, PIT 등)

### 4.2 서보 믹싱 (Mixer)

EdgeTX의 `Inputs` + `Mixes` 이원화 구조를 숨기고, **Devo 방식의 채널 중심 믹서**로 단순화.

- **사용 API**: `model.getMix(ch, idx)`, `model.insertMix(ch, idx, tbl)`, `model.deleteMix(ch, idx)`, `model.getCurve(i)`, `model.setCurve(i, tbl)`
- **지원 모드**:
  1. **Simple**: 소스 1개 + Scale(Weight) + Offset + Curve(1-to-1 / Expo / 커스텀)
  2. **Expo & D/R**: 스위치별(3단 FMOD/DR) High/Mid/Low 레이트와 Expo를 EdgeTX Mix 라인 2~3개로 자동 생성
  3. **Complex**: Devo의 다중 페이지(Replace / Add / Multiply)를 EdgeTX Mix의 `multpx` (`REPLACE` / `ADD` / `MULTIPLY`)로 1:1 매핑
  4. **Throttle Hold / Safety**: 지정 스위치 조건에서 고정값(-100% 등)을 출력하는 Replace 믹스 라인 자동 관리

### 4.3 메인 화면 및 텔레메트리 (`DevoMain` 위젯)

- **화면 구성 (`480 × 320`)**:
  - 상단 헤더: 설정(DevoSetup 진입 안내) / 모델명 / 송신기 배터리 전압
  - 좌측 영역: 채널 출력(%) 및 CRSF/Rotorflight 텔레메트리 박스 (링크 로스 시 빨간 배경 경고)
  - 중앙 영역: 비행모드(`F0`/`F1`/`F2`), 홀드/암(`M0`/`ARM`), 트림 바
  - 우측 영역: 모델 아이콘 + 4채널 출력 바그래프
- **레이아웃 설정**: 위젯 설정 또는 `DevoSetup` 내 레이아웃 편집기에서 박스 표시 항목을 선택하며, Devo 8S에서 개선한 **번호-박스 하이라이트 연동** UX도 그대로 적용.

### 4.4 기존 Devo 8S 모델 가져오기 (선택 기능)

- `internal-storage/models/model*.ini` 파일을 SD카드 특정 폴더(`/DEVO_IMPORT/`)에 넣어두면, `DevoSetup`에서 파싱해 현재 EdgeTX 모델의 채널 리버스·서브트림·트래블·기본 믹서·커브를 자동으로 세팅.

---

## 5. T15 Pro SD카드 디렉토리 구조안

```text
/WIDGETS/DevoMain/
├── main.lua              # 480×320 Devo 8S 스타일 전체화면 메인 위젯
├── layout.lua            # 박스/토글/트림/바그래프 렌더링 모듈
├── telem.lua             # CRSF / Rotorflight 텔레메트리 읽기 및 경고 처리
└── assets/               # 모델 아이콘, 토글 아이콘(BMP/PNG)

/SCRIPTS/TOOLS/DevoSetup/
├── main.lua              # DevoSetup 진입점 및 메뉴 라우터
├── ui.lua                # 터치 + T15 Pro 버튼 매핑(휠/MDL/RTN/PAGE/SYS/TELE) 공용 UI 컴포넌트
├── page_mixer.lua        # 채널별 Simple / Expo&DR / Complex 믹서 편집
├── page_limits.lua       # 채널별 Reverse / Subtrim / Travel / Safety 편집
├── page_curves.lua       # 5~13포인트 커브 그래프 편집
├── page_timers.lua       # 타이머 1·2 설정
├── page_layout.lua       # DevoMain 박스 항목 및 배치 설정
└── import_ini.lua        # (Phase 4) DeviationTX model*.ini 가져오기
```

---

## 6. 단계별 개발 로드맵

### Phase 1: MVP — 기본 골격 & 채널 관리 (1~2주)

- EdgeTX PC 시뮬레이터(`T15` / `480×320` 타겟) 개발 환경 구축.
- `DevoMain` 전체화면 위젯 프로토타입 (상단 바 + 좌측 채널/텔레메트리 박스 6개 + 우측 바그래프 4개).
- `DevoSetup` 공통 터치/버튼 UI 프레임워크 작성 (Devo `R/L/ENT/UP/DN/EXT` ↔ T15 Pro `Wheel/Confirm/MDL/RTN/PAGE` 및 `SYS`/`TELE` 이벤트 매핑 검증 포함).
- **채널 출력 설정 페이지(`page_limits.lua`)**: Ch1~Ch16 목록에서 Reverse, Subtrim, Min/Max를 Devo 스타일로 즉시 편집 및 반영 검증.

### Phase 2: Devo 방식 서보 믹서 & 커브 (2~3주)

- `page_mixer.lua`: 채널별 `Simple` / `Expo&DR` / `Complex` 편집기 구현.
- `DevoSetup`이 생성한 EdgeTX Mix 라인을 식별·재편집할 수 있도록 일관된 네이밍/메타 규칙 정의 (예: SD카드 모델별 경량 설정 파일 `/DEVO_CFG/<model>.lua`와 EdgeTX 네이티브 Mix 동기화).
- `page_curves.lua`: 터치/휠로 포인트 편집 가능한 커브 그래프 구현.

### Phase 3: 텔레메트리 · 타이머 · 레이아웃 커스터마이징 (1~2주)

- CRSF / Rotorflight 핵심 텔레메트리(RxRSSI, TxRSSI, LQ, VBat, Curr, RPM Main/Tail, FMode 등) 및 링크 로스 경고 표시.
- `page_timers.lua` 및 `page_layout.lua` 구현 (박스 선택 ↔ 설정 목록 번호 하이라이트 동기화 포함).
- T15 Pro 실기기 업로드 및 터치 감도·가독성·메모리 사용량 튜닝.

### Phase 4: 마이그레이션 도구 및 진입 편의성 (선택)

- `import_ini.lua`: 기존 Devo 8S `model*.ini` 파일을 읽어 T15 Pro 모델로 일괄 변환.
- (선택) 순정 EdgeTX에서는 `SYS → Tools → DevoSetup`으로 진입하지만, 원할 경우 EdgeTX C++ 소스에서 특정 버튼/길게 누르기로 `DevoSetup`을 바로 띄우는 최소 패치 검토.

---

## 7. 제약 사항 및 리스크 대응

| 리스크 / 제약                     | 대응 방안                                                                                                                                            |
|:--------------------------------- |:---------------------------------------------------------------------------------------------------------------------------------------------------- |
| **EdgeTX Lua 메모리 제한**        | 모든 페이지를 한 번에 로드하지 않고, 페이지 전환 시 `loadScript()`로 필요한 모듈만 동적 로드 후 `collectgarbage()` 수행                              |
| **EdgeTX 네이티브 편집과의 충돌** | DevoSetup으로 관리하는 모델은 가급적 DevoSetup으로만 편집하도록 하고, 외부에서 수동 수정된 Mix가 있어도 읽을 때 안전하게 표시(또는 덮어쓰기 전 확인) |
| **EdgeTX 버전별 Lua API 차이**    | T15 Pro에 설치된 EdgeTX 버전(2.10 / 2.11+) 기준으로 API 호환성 체크 (특히 컬러 터치 이벤트 `EVT_TOUCH_*` 및 `lcd.draw*` 함수)                        |
| **물리 버튼 이벤트 가로채기**     | `RTN` 짧은 누름은 Lua에서 소비하여 `DN`으로 사용하되, `MDL`/`SYS`/`TELE`가 EdgeTX 전역 메뉴로 빠져나가는지 Phase 1에서 검증. 가로채기 발생 시 터치 보조 버튼 제공 또는 Phase 4 최소 C++ 패치로 대응 |
| **비행 중 스크립트 중단 위험**    | 실시간 조종·믹싱은 100% EdgeTX 네이티브가 수행하므로, 최악의 경우 Lua 위젯이 꺼져도 비행 조종에는 전혀 영향이 없도록 분리                            |

---

## 8. 다음 단계 (착수 전 확인 사항)

1. T15 Pro에 현재 설치된 **EdgeTX 버전** 확인 (예: 2.10.x / 2.11.x)
2. 실제 비행에서 **가장 자주 쓰는 설정 항목 우선순위** 확정 (예: 헬기/Rotorflight 기준 피치·스로틀 커브, 홀드, 서브트림, 트래블 등)
3. Phase 1 프로토타입을 `edgetx-devo/` 같은 별도 폴더에서 시작할지 여부 결정

---

## 9. Q&A 및 사전 기술 검토 정리

### Q1. Devo 8S 원본 메인보드에 EdgeTX를 올릴 수 있는가?

- **결론: 불가능.**
- Devo 8S는 **STM32F103 (Flash 256 KB, RAM 48 KB, 외부 SDRAM 없음)** 사양인 반면, EdgeTX 컬러(LVGL)는 **Flash 2 MB 이상 + 외부 SDRAM 8 MB 이상**(320×240 16bit 프레임버퍼 1장만 ~150 KB), 흑백 타겟조차 **Flash 512 KB~1 MB / RAM 128 KB 이상**이 필요함.
- 따라서 Devo 8S 원본 기기에서는 DeviationTX를 유지·커스터마이징하는 것이 현실적임.

### Q2. 반대로 Devo 8S의 모델·설정을 EdgeTX 조종기로 옮길 수 있는가?

- **모델·수신기·세팅 이식: 가능 (권장).**
  - EdgeTX 조종기(내장 ELRS/CRSF + 4in1 멀티모듈)는 기존 Devo 8S에서 쓰던 DEVO, DSMX, FrSky, FlySky, SFHSS, CRSF(Rotorflight) 수신기를 모두 지원함.
  - `model*.ini`는 평문 INI 형식이므로 스크립트나 임포터를 통해 EdgeTX 모델(`.yml` 또는 Lua API)로 변환·이식 가능.
- **DeviationTX 펌웨어 자체를 EdgeTX 기기에 포팅: 이론상 가능하나 비추천.**
  - 하드웨어 성능은 충분하지만 LTDC LCD, I2C 터치, 로터리 휠, SDIO, 모듈 전원제어 드라이버를 전부 새로 작성해야 해 실익이 낮음.

### Q3. EdgeTX를 단순하게 쓰려면 Lua 외에 다른 방법은 없는가?

순정 EdgeTX 안에서 플러그인처럼 확장하는 공식 방법은 **Lua가 유일**하며, 전체 선택지는 아래 3가지로 정리됨.

| 방식                                     | 내용                                                                   | 장점                                                          | 단점                                             |
|:---------------------------------------- |:---------------------------------------------------------------------- |:------------------------------------------------------------- |:------------------------------------------------ |
| **1. Lua 스크립트 (순정 EdgeTX 유지)**   | SD카드에 `.lua` 위젯 + 설정 툴 추가                                    | 펌웨어 플래싱 불필요, EdgeTX 업데이트 호환 높음               | 물리 `MDL` 버튼 완전 대체 불가, 메모리/성능 제약 |
| **2. EdgeTX C++ / LVGL 직접 수정·빌드**  | EdgeTX 오픈소스 자체를 수정해 커스텀 펌웨어 빌드                       | `MDL` 버튼 완전 대체·불필요한 탭 숨기기 가능, 제약 없음       | 코드베이스가 크고 본가 업데이트 시 병합 부담 큼  |
| **3. 템플릿 + 메인 위젯만 (하이브리드)** | PC Companion으로 기본 모델 템플릿만 만들어 복사 + 메인 화면만 Lua 위젯 | 개발·유지보수 부담 최소 (Rotorflight 기체는 FC가 대부분 처리) | 조종기 내 상세 설정은 기본 메뉴 사용             |

### Q4. Lua 스크립트만으로 Devo UI · 믹싱 · 채널 표시를 다 구현할 수 있는가?

- **Lua만으로 100% 구현 가능한 영역 (매일 쓰는 핵심 기능)**:
  - **메인 화면 & 채널 표시 (`WIDGETS/`)**: 실시간 채널 출력(`ch1`~`ch16`), 바그래프, 스틱·스위치·트림, CRSF/Rotorflight 텔레메트리 및 링크 로스 경고, 토글·모델 아이콘, 타이머, 터치 UI
  - **채널 출력 설정**: 리버스, 서브트림, 트래블(Min/Max), 센터 오프셋, 채널 이름 (`model.getOutput` / `setOutput`)
  - **서보 믹싱**: Simple / Expo & D/R / Complex(Replace·Add·Multiply), 스위치 조건, Weight, Offset, Slow/Delay (`model.getMix` / `insertMix` / `deleteMix`) — 설정은 Lua UI에서 하고 실제 비행 연산은 EdgeTX 네이티브 엔진이 수행
  - **커브 & 타이머**: 5~13포인트 커브 그래프 편집, 타이머 설정 (`model.getCurve` / `setCurve`, `model.getTimer` / `setTimer`)
- **EdgeTX 기본 메뉴를 사용해야 하는 영역 (최초 1회 또는 시스템 기능)**:
  - 모델 생성 / 삭제 / 다른 모델 전환 (`MDL` 목록)
  - RF 프로토콜 선택 및 수신기 바인딩 (4in1 / ELRS)
  - 텔레메트리 센서 최초 탐색(Discover) 및 Failsafe 설정
  - 물리 `MDL` 버튼 가로채기 (순정 EdgeTX에서는 `SYS → Tools` 또는 메인 위젯 터치로 DevoSetup 진입)

---

## 10. 구현 시 예상 페이지 계층도 (펼침 폴더 구조)

본 계획대로 구현했을 때 Jumper T15 Pro (`480 × 320`)에서 사용자가 실제로 보게 되는 전체 화면 계층도입니다.  
(기존 Devo 8S 원본 계층도는 [devo8_page_hierarchy.md](file:///root/devo8s/devo8_page_hierarchy.md) 참고)

```text
📂 Jumper T15 Pro (EdgeTX 부팅)
├── 📄 EdgeTX Splash                             ─ 부팅 로고 (완료 후 메인 화면으로 이동)
│
├── 📂 DevoMain 메인 비행 화면 (전체화면 Lua 위젯)  [WIDGETS/DevoMain/main.lua]
│   ├── 📄 상단 헤더 (모델명 · 프로토콜 배지 · TX 배터리 전압 · 🔧 안내 아이콘)
│   ├── 📄 좌측 박스 영역 (Ch1~Ch4 출력%, TxRSSI%/RxRSSI%, Tail RPM 등 · 링크 로스 시 빨간 경고)
│   ├── 📄 중앙 영역 (비행모드 F0/F1/F2, 홀드/암 M0/HLD, 타이머, 수직/수평 트림 바)
│   ├── 📄 우측 영역 (모델 아이콘 카드 + 4채널 출력 바그래프)
│   └── ⚡ 위젯 내 빠른 동작 (터치/버튼)
│       ├── 텔레메트리 박스 터치 ──────────────────▶ 텔레메트리 상세 뷰 / 오버레이
│       └── SYS 버튼 → Tools → DevoSetup ─────────▶ DevoSetup 설정 툴 진입
│
├── 📂 DevoSetup 설정 툴 (Lua 서브시스템)          [SCRIPTS/TOOLS/DevoSetup/main.lua]
│   │
│   ├── 📂 1. Channel Limits (채널 출력 관리)     [page_limits.lua]
│   │   └── 📄 Ch1 ~ Ch16 상세 (Reverse · Subtrim · Min/Max Travel · Center · 이름)
│   │       └─ 즉시 반영: model.setOutput()
│   │
│   ├── 📂 2. Mixer (Devo 방식 서보 믹서)         [page_mixer.lua]
│   │   ├── 📄 Simple 모드 (Source · Weight · Offset · Curve)
│   │   ├── 📄 Expo & D/R 모드 (3단 스위치별 High / Mid / Low 레이트 & Expo)
│   │   ├── 📄 Complex 모드 (다중 페이지 · Replace / Add / Multiply · 스위치 · Slow/Delay)
│   │   ├── 📄 Throttle Hold / Safety (안전 스위치 고정 출력)
│   │   └── 📄 Edit Curve (5~13포인트 커브 그래프 편집) [page_curves.lua]
│   │       └─ 즉시 반영: model.insertMix() / model.setCurve()
│   │
│   ├── 📄 3. Timers (타이머 1 · 2 설정)          [page_timers.lua]
│   │   └─ 즉시 반영: model.setTimer()
│   │
│   ├── 📂 4. Main Page Config (메인 화면 배치)   [page_layout.lua]
│   │   ├── 💬 박스 번호 목록 다이얼로그 (번호 ↔ 뒤쪽 박스 하이라이트 실시간 연동)
│   │   ├── 📄 박스별 표시 소스 선택 (Ch1~16, CRSF/Rotorflight 텔레메트리, Timer 등)
│   │   └── 📄 아이콘 / 배치 저장 (/DEVO_CFG/<model>.lua)
│   │
│   ├── 📄 5. Channel & Telemetry Monitor         ─ 채널 바그래프 · CRSF 링크/센서 실시간 확인
│   │
│   └── 📄 6. Devo INI Import (Phase 4)           [import_ini.lua]
│       └─ /DEVO_IMPORT/model*.ini 파싱 → EdgeTX Outputs / Mixes / Curves 일괄 적용
│
└── 📂 EdgeTX 네이티브 기본 메뉴 (최초 1회 / 시스템 전용)
    ├── 📄 MDL → 모델 선택 / 생성 / 복사 / 삭제
    ├── 📄 MDL → RF 프로토콜 설정 & 수신기 바인딩 (내장 ELRS / 외장 4in1) · Failsafe
    ├── 📄 MDL → Telemetry → Discover new sensors (최초 1회 센서 탐색)
    └── 📄 SYS → 조종기 기본 설정 (스틱 캘리브레이션, 밝기, 소리, USB 스토리지, SD카드)
```

### Devo 8S 원본 계층도와의 주요 차이점
- **단순화**: Devo의 `Advanced` / `Standard` 이중 메뉴 분기를 없애고, `DevoSetup` 하나의 메뉴 안에 `Limits · Mixer · Curves · Timers · Layout`만 집중 배치.
- **역할 분리**: 매일 쓰는 비행 화면·채널·믹싱·커브·타이머·레이아웃은 전부 **Devo Lua 서브시스템**에서 처리하고, 기체 최초 등록 시 1회성 작업(모델 생성, 바인딩, 센서 탐색, USB/스틱 보정)만 **EdgeTX 네이티브 메뉴**에 위임.
