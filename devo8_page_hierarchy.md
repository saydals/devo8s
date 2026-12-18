# Devo 8S (DeviationTX) 페이지 계층도

저장소의 실제 펌웨어([pagelist.h](file:///root/devo8s/src/pages/320x240x16/pagelist.h), [menus.c](file:///root/devo8s/src/pages/320x240x16/menus.c), [main_page.c](file:///root/devo8s/src/pages/320x240x16/main_page.c)) 기준으로 정리한 **펼침 폴더 구조의 전체 화면 계층도**입니다.

---

## 1. 전체 페이지 트리 (펼침 폴더 구조)

```text
📂 Devo 8S 펌웨어 (부팅)
├── 📄 Splash (Welcome)                          [PAGEID_SPLASH]  ─ 부팅 로고 (완료 후 Main으로 이동)
└── 📂 Main page (메인 비행 화면)                 [PAGEID_MAIN]
    │
    ├── ⚡ 빠른 진입 (메인 화면 단축 동작)
    │   ├── 🔧 아이콘 / ENT 길게 누르기 ──────────▶ Main menu
    │   ├── 모델명 / 모델 아이콘 터치 ────────────▶ Model menu / 모델 불러오기 (Load/Save)
    │   ├── 텔레메트리 박스 터치 ─────────────────▶ Telemetry monitor
    │   └── UP / DOWN / LEFT / RIGHT 길게 누르기 ─▶ Quick Page 1~4 (사용자 지정 페이지)
    │
    └── 📂 Main menu (메인 메뉴)                  [PAGEID_MENU]
        │
        ├── 📂 1. Model menu (모델 메뉴)          [PAGEID_MODELMNU]
        │   │
        │   ├── 📂 Model setup (모델 기본 설정)   [PAGEID_MODEL]
        │   │   ├── 📄 Load / Save / Copy / Reset [PAGEID_LOADSAVE]
        │   │   ├── 📄 Model Icon 선택            [PAGEID_LOADSAVE]
        │   │   ├── 📄 Model Type 설정 (Heli/Plane/Multi) [PAGEID_TYPECFG]
        │   │   ├── 📂 Protocol 설정              [PAGEID_PROTOCFG / PAGEID_CRSFCFG]
        │   │   │   └── 📄 CRSF Device Config     [PAGEID_CRSFDEVICE]
        │   │   └── 📄 Trainer Config             [PAGEID_TRAINCFG]
        │   │
        │   ├── 📂 [Advanced GUI 전용]
        │   │   ├── 📂 Mixer (믹서)               [PAGEID_MIXER]
        │   │   │   ├── 📄 Channel Limits (출력 제한/리버스/서브트림) [PAGEID_EDITLIMIT]
        │   │   │   ├── 📂 Mix Template (Simple / Expo&DR / Complex) [PAGEID_MIXTEMPL]
        │   │   │   │   ├── 📄 Edit Curve (커브 편집) [PAGEID_EDITCURVE]
        │   │   │   │   └── 📄 Reorder List (믹스 순서 변경) [PAGEID_REORDER]
        │   │   │   └── 📄 Channel Monitor (채널 출력 확인) [PAGEID_CHANMON]
        │   │   └── 📂 Trims (트림 설정)          [PAGEID_TRIM]
        │   │       └── 📄 Trim Edit (트림 상세 편집) [PAGEID_TRIMEDIT]
        │   │
        │   ├── 📂 [Standard GUI 전용] (헬기/비행기 표준 모드)
        │   │   ├── 📄 Reverse (서보 리버스)        [PAGEID_REVERSE]
        │   │   ├── 📄 D/R & Exp (듀얼레이트/익스포) [PAGEID_DREXP]
        │   │   ├── 📄 Subtrim (서브트림)           [PAGEID_SUBTRIM]
        │   │   ├── 📄 Travel adjust (타각/엔드포인트) [PAGEID_TRAVELADJ]
        │   │   ├── 📄 Throttle curves (스로틀 커브) [PAGEID_THROCURVES]
        │   │   ├── 📄 Pitch curves (피치 커브)     [PAGEID_PITCURVES]
        │   │   ├── 📄 Throttle hold (스로틀 홀드)  [PAGEID_THROHOLD]
        │   │   ├── 📄 Gyro sense (자이로 감도)     [PAGEID_GYROSENSE]
        │   │   ├── 📄 Swash (스와시 믹싱)          [PAGEID_SWASH]
        │   │   ├── 📄 Fail-safe (페일세이프)       [PAGEID_FAILSAFE]
        │   │   └── 📄 Switch assignment (스위치 할당) [PAGEID_SWITCHASSIGN]
        │   │
        │   ├── 📂 Timers (타이머)                [PAGEID_TIMER]
        │   │   └── 📄 Set permanent timer        [PAGEID_SETTIMER]
        │   │
        │   ├── 📄 Telemetry config (텔레메트리 알람 설정) [PAGEID_TELEMCFG]
        │   │
        │   └── 📂 Main page config (메인 화면 배치 설정) [PAGEID_MAINCFG]
        │       ├── 💬 Page Config (요소 추가 / 템플릿 / QuickPage 설정 다이얼로그)
        │       ├── 💬 Page Config (선택 타입별 번호 목록 · 항목 · 삭제 다이얼로그)
        │       ├── 📂 Toggle Icon Select (토글 아이콘 선택) [PAGEID_TGLEDIT]
        │       └── 📄 Load Layout (레이아웃 불러오기) [PAGEID_LOADSAVE]
        │
        ├── 📂 2. Transmitter menu (조종기 메뉴)  [PAGEID_TXMENU]
        │   ├── 📂 Transmitter config (조종기 설정) [PAGEID_TXCFG]
        │   │   ├── 📄 Select Language (언어 선택) [PAGEID_LANGUAGE]
        │   │   ├── 📄 Stick Calibration (스틱 보정) [PAGEID_CALIB]
        │   │   └── 📄 Touch Test (터치 테스트/보정) [PAGEID_TOUCH]
        │   ├── 📄 Channel monitor (채널 모니터)  [PAGEID_CHANMON]
        │   ├── 📄 Telemetry monitor (텔레메트리 모니터) [PAGEID_TELEMMON]
        │   ├── 📄 Input monitor (입력/스위치 모니터) [PAGEID_INPUTMON]
        │   └── 📄 Button monitor (버튼 모니터)   [PAGEID_BTNMON]
        │
        ├── 📄 3. USB Storage (USB 연결 모드)     [PAGEID_USB]
        ├── 📄 4. Battery calib (배터리 전압 보정) [PAGEID_BATCALIB]
        └── 📄 5. Debuglog (디버그 로그 - dev 빌드) [PAGEID_DEBUGLOG]
```

---

## 2. GUI 모드에 따른 Model menu 분기 규칙

Devo 8S는 모델 설정(`mixer_mode`)에 따라 **Model menu** 내부 항목이 자동으로 바뀝니다([_menus.c](file:///root/devo8s/src/pages/common/_menus.c#L39-L40)).

| GUI 모드 | 공통 표시 항목 | 모드 전용 항목 |
| :--- | :--- | :--- |
| **Advanced (`MIXER_ADVANCED`)** | Model setup, Timers, Telemetry config, Main page config | **Mixer**, **Trims** |
| **Standard (`MIXER_STANDARD`)** | Model setup, Timers, Telemetry config, Main page config | **Reverse, D/R & Exp, Subtrim, Travel adjust, Throttle curves, Pitch curves, Throttle hold, Gyro sense, Swash, Fail-safe, Switch assignment** |

---

## 3. Devo 8S 타겟에서 비활성화된 페이지 (`target_defs.h`)

[target_defs.h](file:///root/devo8s/src/target/tx/devo/devo8/target_defs.h) 설정상 Devo 8S 빌드에서는 아래 페이지들이 제외됩니다.
- `Real Time Clock` (`HAS_RTC = 0`)
- `Scanner` (`SUPPORT_SCANNER = 0`)
- `XN297 Dump` (`SUPPORT_XN297DUMP = 0`)
- `Music Config` (`HAS_MUSIC_CONFIG = 0`)

---

## 4. EdgeTX (Jumper T15 Pro) Lua 서브시스템 구현 시 예상 페이지 계층도

[edgetx_devo_ui_plan.md](file:///root/devo8s/edgetx_devo_ui_plan.md) 계획대로 Jumper T15 Pro (`480 × 320`)에 Devo 스타일 Lua 서브시스템을 구현했을 때의 예상 화면 계층도입니다.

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
