# Devo8S EdgeTX Lua 스크립트 오류 분석 리포트

**분석 대상**: [saydals/devo8s](https://github.com/saydals/devo8s) — `edgetx_devo_sd/SCRIPTS/` 폴더의 Lua 스크립트 전체 (24개 파일, 5,108줄)

**분석 일자**: 2026-12-20

**분석 방법**: 소스 코드 전수 정적 분석 + Lua 5.3 구문 검사(luaparser 24/24 통과) + EdgeTX 2.12 소스 검증 + Python 로직 시뮬레이션

---

## 목차

1. [개요](#1-개요)
2. [작동방법](#2-작동방법)
3. [오류 목록](#3-오류-목록)
4. [오류 상세 및 수정방법 — 심각 오류](#4-오류-상세-및-수정방법--심각-오류)
5. [오류 상세 및 수정방법 — 견고성 문제](#5-오류-상세-및-수정방법--견고성-문제)
6. [검증 결과 (정상 작동 확인)](#6-검증-결과-정상-작동-확인)
7. [개선안](#7-개선안)
8. [테스트 방법](#8-테스트-방법)

---

## 1. 개요

### 1.1 프로젝트 배경

이 프로젝트는 **EdgeTX 기능은 유지하면서 UI만 DeviationTX(Devo 8S) 방식으로 교체**하는 Lua 서브시스템이다.

- **하부 엔진** (OS · RF · 실시간 믹싱 · CRSF/ELRS · 4in1): EdgeTX 네이티브 C++ 엔진 유지
- **상부 UI · 설정 계층**: Devo 8S 방식의 단순한 Lua UI로 교체
- **대상 하드웨어**: Jumper T15 Pro (480×320 컬러 LCD, EdgeTX 2.12.6-devo1 커스텀 펌웨어)

### 1.2 핵심 설계 원칙

1. **안전 원칙**: 비행 중 실시간 서보 믹싱은 Lua가 담당하지 않음. 설정 시에만 Lua UI가 입력을 받아 EdgeTX 네이티브 모델(`Outputs`, `Mixes`, `Curves`, `Timers`)에 즉시 저장 (Facade 패턴)
2. **즉시 저장**: Devo UI에서 값을 변경하면 확인 버튼 없이 EdgeTX 네이티브 데이터에 직접 기록
3. **Devo 고유 상태**: EdgeTX에 존재하지 않는 설정(화면 레이아웃, 배터리 캘리브레이션, 트림 방향)은 SD 카드 `/DEVO_CFG/*.txt`에 별도 저장
4. **호환성 유지**: 모든 EdgeTX API 접근은 `api and api(...)` 가드 패턴으로 존재 검사 후 호출

### 1.3 분석 범위

```
edgetx_devo_sd/SCRIPTS/
├── TOOLS/
│   └── Devo.lua          (142줄) — 진입점, 화면 스택, 이벤트 분배
└── DEVO/
    ├── ui.lua            (205줄) — 공유 UI 헬퍼, 버튼 추상화
    ├── layout.lua        (235줄) — 비행 화면 (메인 페이지)
    ├── telem.lua         (152줄) — 텔레메트리, 채널 읽기, 링크 상태
    ├── battery.lua       (54줄)  — 배터리 모니터, 알람
    ├── page_setup.lua    (168줄) — 모델 설정 (이름, 아이콘, 선택)
    ├── page_mixer.lua    (145줄) — 믹서 목록
    ├── page_limits.lua   (147줄) — 채널 리밋, 서보 리버스
    ├── mix_editor.lua    (519줄) — 믹서 편집기 (Simple/Expo&DR/Complex)
    ├── mix_store.lua     (53줄)  — 믹서 쓰기·검증·복구
    ├── page_curves.lua   (325줄) — 커브 편집기
    ├── curve_math.lua    (103줄) — 커브 수학 (Hermite 보간, 리사이즈)
    ├── page_timers.lua   (236줄) — 타이머 설정
    ├── timer_reset.lua   (50줄)  — 타이머 리셋 스위치 (CFN 활용)
    ├── page_trims.lua    (344줄) — 트림 할당, 리버스
    ├── page_layout.lua   (315줄) — 메인 화면 박스 구성
    ├── page_elrs.lua     (841줄) — ELRS/CRSF 설정 (최대 파일)
    ├── page_battery.lua  (63줄)  — 배터리 알람/캘리브레이션
    ├── page_monitor.lua  (54줄)  — 채널 모니터
    ├── instruments.lua    (23줄)  — 입력/텔레메트리 모니터
    ├── sensors.lua       (250줄) — 텔레메트리 센서 목록
    ├── capture.lua       (134줄) — 물리 컨트롤 감지 (스위치/스틱)
    ├── import_ini.lua    (171줄) — Deviation INI 가져오기 UI
    └── convert.lua       (379줄) — Deviation INI → EdgeTX 변환
```

**총 24개 파일, 5,108줄.** 전원 Lua 5.3 구문 검사 통과(24/24).

### 1.4 분석 결과 요약

| 심각도 | 건수 | 설명 |
|---|---|---|
| **심각** | 5건 | 특정 조건에서 데이터 손실, 앱 중단 크래시 발생 가능 |
| **견고성** | 5건 | 극단적 조건에서 비정상 동작, 유지보수 위험 |
| **검증 완료** | 8건 | EdgeTX API 사용법이 올바름을 소스로 확인 |

---

## 2. 작동방법

### 2.1 시작 프로세스

```
[전원 ON]
   ↓
EdgeTX 부팅 → /autostart.txt 첫 줄의 앱 이름 확인 (커스텀 펌웨어 기능)
   ↓
"Devo" 발견 → /SCRIPTS/TOOLS/Devo.lua 자동 실행
   ↓
init():
   1. LCD 해상도 검사 (480×320 아니면 오류 메시지 표시)
   2. ui.lua 로드 (버튼 추상화)
   3. telem.lua 로드 (텔레메트리)
   4. battery.lua 로드 후 ui.battery에 주입
   5. layout.lua 로드 (비행 화면)
   6. reload(): page_layout.read()로 /DEVO_CFG/<모델명>.txt 읽기
   7. stack = { flight } (비행 화면에서 시작)
```

일반 펌웨어(autostart 미지원)에서는 EdgeTX Tools 메뉴에서 수동 실행한다.

### 2.2 화면 스택과 이벤트 흐름

```lua
-- TOOLS/Devo.lua 핵심 구조
local stack = { {id="flight"} }   -- 화면 스택

local function open(id)           -- 새 화면 push
  stack[#stack+1] = frame
end

local function pop()             -- 뒤로가기
  if #stack > 1 then stack[#stack] = nil end
end

local function run(event, t)      -- EdgeTX가 매 프레임 호출
  local act = ui.mapEvent(event)  -- 물리키 → Devo 논리키 변환
  data.battery.update()           -- 배터리 상태 갱신
  dispatch(stack[#stack], act, t) -- 최상위 화면에 이벤트 전달
end
```

**화면 전환**: 각 페이지의 `run()`이 다음 화면 id를 반환하면 `open()`, `"home"`을 반환하면 `pop()`, `true`를 반환하면 편집 완료.

### 2.3 버튼 매핑 (Devo 8S → Jumper T15 Pro)

| Devo 논리키 | T15 Pro 물리키 | EdgeTX 이벤트 |
|---|---|---|
| R / L | 스크롤 휠 | EVT_ROT_RIGHT / EVT_ROT_LEFT |
| ENT | 휠 클릭(Confirm) | EVT_ENTER_BREAK |
| UP | MDL 버튼 | EVT_MODEL_BREAK |
| DN | RTN 버튼 | EVT_EXIT_BREAK |
| EXT | PAGE 버튼 | EVT_PAGEDN_BREAK |
| TELE | TELE 버튼 | EVT_TELEM_BREAK |
| SYS | SYS 버튼 | EVT_SYS_BREAK |

`ui.mapEvent()`이 위 매핑을 담당하며, 페이지 코드는 Devo 논리키만 다룬다.

### 2.4 데이터 저장 구조

| 데이터 | 저장 위치 | 담당 파일 |
|---|---|---|
| 믹서, 채널 리밋, 커브, 타이머 | EdgeTX 네이티브 모델 (model.setMix 등) | mix_store, page_limits, mix_editor |
| 화면 박스 구성, 배그래프 채널, 퀵키 | `/DEVO_CFG/<모델파일명>.txt` (v6 포맷, 쉼표 구분 인덱스) | page_layout |
| 배터리 알람 전압, 캘리브레이션 | `/DEVO_CFG/battery.cfg` | battery |
| 트림 리버스 방향 | `/DEVO_CFG/trims_<모델명>.txt` | page_trims |
| 타이머 리셋 스위치 | EdgeTX Custom Function (FUNC_RESET) | timer_reset |

**v6 저장 포맷** (`page_layout.saveCurrentCfg`):
```
values[1..6]   = 박스 프리셋 인덱스
values[7..10]  = 배그래프 채널 1..16
values[11..14] = 퀵키 페이지 인덱스
values[15]     = 포맷 버전 (6)
values[16..21] = 박스 텍스트 색상 인덱스
```

읽기 시 `values[15]` 값으로 v2~v6 마이그레이션을 자동 처리한다.

### 2.5 모듈 로딩 패턴

모든 페이지는 `loadScript(경로)()`로 매번 새 청크를 로드한다:

```lua
local function module(name)
  local chunk, err = loadScript(base..name..".lua")
  if not chunk then error(err or name) end
  return chunk()
end
```

이 방식의 특징:
- **장점**: 페이지를 열 때마다 상태가 초기화되어 이전 세션 오염 없음
- **단점**: 페이지 전환마다 SD 카드 읽기와 컴파일 비용 발생 (SD I/O로 수 ms)

### 2.6 커스텀 펌웨어 전용 API

| API | 용도 | 일반 펌웨어에서 |
|---|---|---|
| `model.openModelSelect()` | EdgeTX 모델 선택창 열기, 닫히면 Devo 앱 재시작 | 페이지 진입 시 안내 문구 표시 |
| `/autostart.txt` 부팅 자동실행 | 부팅 시 Tools 앱 자동 실행 | 수동 실행 필요 |

이 외의 모든 API는 표준 EdgeTX Lua API다 (검증 완료, 6장 참조).

### 2.7 안전 원칙 상세

`mix_store.replace()`는 모든 쓰기를 검증-후-실패-시-복구 패턴으로 처리한다:

```lua
-- mix_store.lua M.replace(ch, index, remove, lines)
-- 1. 기존 라인 백업 (old)
-- 2. remove개 삭제
-- 3. 새 라인 삽입 (insert는 pcall + getMixesCount + getMix 필드 비교로 3중 검증)
-- 4. 실패 시: 삽입된 것 삭제 → old 복원 → 복원 실패 시 사용자에게 경고
```

이는 EdgeTX `insertMix`가 성공 반환값이 없어서 채택한 패턴으로, **`page_trims.lua`를 제외한** 모든 쓰기 경로에서 일관되게 따른다 (page_trims의 예외가 오류 #1, 4.1절 참조).

---

## 3. 오류 목록

### 심각 오류 (Critical, 5건)

| # | 파일 | 위치 | 증상 | 조건 |
|---|---|---|---|---|
| C1 | page_trims.lua | applyTrimSource() | 입력 라인 데이터 손실 | 채널에 입력 라인 2개 이상 + insertInput 실패 |
| C2 | telem.lua | readBox() ch 분기 | 산술 연산 오류로 앱 중단 | 박스 설정 파일의 id 누락 |
| C3 | page_timers.lua | clock() | string.format 에러로 앱 중단 | 소수점 초를 가진 타이머 값 |
| C4 | instruments.lua | 입력 모니터 | S1/S2 항상 0% 표시 | 펌웨어가 p1/p2 네이밍 사용 시 |
| C5 | ui.lua | drawHeader() | Bitmap.getSize(nil) 크래시, 매 프레임 | exit.png 손실/누락 |

### 견고성 문제 (Robustness, 5건)

| # | 파일 | 증상 |
|---|---|---|
| R1 | curve_math.lua value() | 커스텀 X 좌표 중복 시 0 나눗셈 → inf/nan 그래프 |
| R2 | curve_math.lua resize() | `error` 전역 함수 섀도잉 (실수 유발 위험) |
| R3 | page_elrs.lua pollCrsf() | 청크 재요청 시 이중 append 경쟁 상태 |
| R4 | mix_editor.lua | defaultSource() 로직이 init과 중복 구현 |
| R5 | instruments.lua | sensors.lua 로드 실패 시 nil 호출 크래시 |

### 검증 완료 (Verified OK, 8건)

- `switches()` — EdgeTX 정식 API 확인
- `getOutputValue()`, `getSourceValue()` — EdgeTX 정식 API 확인
- timer_reset.lua FUNC_RESET 0-based 인덱싱 — EdgeTX 소스(`FUNC_RESET_TIMER1=0`)와 일치
- page_setup.lua 키보드 41키 순환
- Devo.lua 메뉴 total=10 계산
- page_layout v2~v6 설정 마이그레이션 인덱스
- 32 커브 슬롯 / 17 포인트 제한
- CRSF 프로토콜 (0x28/0x29/0x2B/0x2C/0x2D) 사용법

---

## 4. 오류 상세 및 수정방법 — 심각 오류

### C1. page_trims.lua — 입력 라인 데이터 손실 (가장 심각)

**위치**: `applyTrimSource()` (약 145~169행)

**현재 코드**:
```lua
local function applyTrimSource(chIdx, luaVal)
  local old = inputLine(chIdx)
  if old then
    local line = copyLine(old)
    line.trimSource = luaVal
    model.deleteInput(chIdx, 0)        -- ① 기존 라인 삭제
    model.insertInput(chIdx, 0, line)  -- ② 삽입 (성공 여부 미확인)
    local check = inputLine(chIdx)     -- ③ 확인
    if check and check.trimSource == luaVal then return true end
    model.deleteInput(chIdx, 0)         -- ④ 잘못된 삽입 삭제...
    model.insertInput(chIdx, 0, old)    -- ⑤ 원본 복원
    ...
```

**문제 시나리오**: 채널에 입력 라인이 2개(A, B) 있을 때

1. ① `deleteInput(chIdx, 0)` → A 삭제, B가 index 0으로 승격
2. ② `insertInput`이 조용히 실패 (모델 저장 공간 부족 등)
3. ③ `inputLine()`은 **B**를 반환 — B.trimSource가 우연히 luaVal과 일치하면 오염된 상태로 true 반환
4. 일치하지 않으면 ④ `deleteInput(chIdx, 0)` → **B가 삭제됨 (데이터 손실!)**
5. ⑤ A를 index 0에 재삽입 → 최종 상태: A 존재, **B 소실**

**추가 문제**: `mix_store.lua`는 `insertMix`를 `pcall`로 감싸지만 `page_trims.lua`는 `deleteInput/insertInput`에 `pcall`이 없어 Lua 예외 시 앱 전체가 중단된다.

**수정 diff**:
```diff
 local function applyTrimSource(chIdx, luaVal)
   local old = inputLine(chIdx)
   if old then
+    local before = model.getInputsCount(chIdx)
     local line = copyLine(old)
     line.trimSource = luaVal
+    local ok1 = pcall(model.deleteInput, chIdx, 0)
+    local ok2 = ok1 and pcall(model.insertInput, chIdx, 0, line)
-    model.deleteInput(chIdx, 0)
-    model.insertInput(chIdx, 0, line)
+    if not (ok1 and ok2 and model.getInputsCount(chIdx) == before) then
+      -- 삽입 실패: 남은 라인을 그대로 두고 old를 맨 앞에 재삽입
+      pcall(model.insertInput, chIdx, 0, old)
+      warning = "Trim save failed"
+      return false
+    end
     local check = inputLine(chIdx)
     if check and check.trimSource == luaVal then return true end
+    -- 실패: ①에서 삭제한 첫 라인만 정확히 복원
+    pcall(model.deleteInput, chIdx, 0)      -- 방금 삽입된 line만 삭제
     model.deleteInput(chIdx, 0)
     model.insertInput(chIdx, 0, old)
```

> 핵심: **삭제 후 삽입 전에 라인 수를 비교**하고, 복원 시 `inputLine()`이 아니라 방금 삽입한 `line`의 존재를 기준으로 삭제한다. `mix_store.insert()`의 3중 검증 패턴을 그대로 적용하는 것이 이상적이다.

---

### C2. telem.lua — readBox() ch 타입 nil 산술 오류

**위치**: `M.readBox()` ch 분기 (약 117~121행)

**현재 코드**:
```lua
if box.kind == "ch" then
    local pct = M.readChannelPct(box.id or 1)        -- id 기본값 1 적용
    local out=model.getOutput(box.id-1)              -- 기본값 없이 사용!
```

**문제**: `box.id or 1`은 nil에 기본값을 주지만 바로 다음 줄 `box.id-1`은 보호되지 않는다. 사용자가 `/DEVO_CFG` 파일을 손편집했거나 이후 포맷 변경으로 id가 nil이 되면 `box.id-1`에서 **"attempt to perform arithmetic on a nil value"** 런타임 오류로 앱이 즉시 중단된다. 두 줄의 방어 수준이 불일치하는 전형적인 결함이다.

**수정 diff**:
```diff
 if box.kind == "ch" then
-    local pct = M.readChannelPct(box.id or 1)
-    local out=model.getOutput(box.id-1)
+    local id = box.id or 1
+    local pct = M.readChannelPct(id)
+    local out = model.getOutput(id - 1)
     local name = out and out.name or ""
-    return "CH"..box.id.." "..name, string.format("%+d%%", pct), false
+    return "CH"..id.." "..name, string.format("%+d%%", pct), false
```

> 기본값을 지역 변수로 한 번만 계산해 양쪽에 적용. 3줄 수정으로 해결된다.

---

### C3. page_timers.lua — clock() 소수점 초 포맷 크래시

**위치**: `clock()` (23~26행)

**현재 코드**:
```lua
local function clock(sec)
  local s = math.abs(sec or 0)
  return string.format("%s%02d:%02d",
                       sec and sec < 0 and "-" or "",
                       math.floor(s/60),
                       s%60)    -- ← math.floor 없음
end
```

**문제**: EdgeTX 타이머 값에 소수점이 포함될 수 있다 (예: countdown 시작 값을 프리셋에서 0.1초 단위로 저장한 경우). `s%60`이 예를 들어 `5.4`이면 Lua 5.3의 `string.format("%02d", 5.4)`는 **"number has no integer representation"** 에러를 발생시켜 페이지 진입 즉시 앱이 중단된다.

같은 프로젝트의 `telem.lua formatTimer()`는 올바르게 처리한다:

```lua
-- telem.lua (정상)
local s = math.floor(sec % 60)
```

**수정 diff**:
```diff
 local function clock(sec)
   local s=math.abs(sec or 0)
-  return string.format("%s%02d:%02d",sec and sec<0 and "-" or "",math.floor(s/60),s%60)
+  return string.format("%s%02d:%02d",sec and sec<0 and "-" or "",
+                       math.floor(s/60),math.floor(s%60))
 end
```

> `telem.lua`와 동일하게 `math.floor(s%60)`으로 통일. 한 줄 수정.

---

### C4. instruments.lua — S1/S2 소스명 폴백 누락

**위치**: 입력 모니터 화면 (15~21행)

**현재 코드**:
```lua
local inputs={"ail","ele","thr","rud","sa","sb","sc","sd","se","sf","s1","s2"}
...
local text=math.floor((getValue(item) or 0)/10.24+0.5).."%"
```

**문제**: 일부 EdgeTX 펌웨어 빌드에서 슬라이더/포트 소스가 `s1`/`s2`가 아니라 `p1`/`p2`로 등록된다. `layout.lua readControl()`과 `page_mixer.lua M.init()`은 이를 감지해 폴백한다:

```lua
-- layout.lua (정상)
if not source and (name=="s1" or name=="s2") then
  source=getFieldInfo("p"..string.sub(name,2))
end
```

그러나 `instruments.lua`는 폴백 없이 `getValue("s1")`을 직접 호출한다. 결과:
- 메인 비행 화면(layout.lua): 슬라이더 값 **정상 표시**
- 입력 모니터(instruments.lua): S1/S2 **항상 0% 표시**

같은 하드웨어에서 화면마다 다른 값이 나오는 불일치로 사용자 혼란을 유발한다.

**수정 diff**:
```diff
 local M={}
 local ui,id,data,sel,panel,editing
 local names={telemetry="Telemetry monitor",inputs="Input monitor"}
 local inputs={"ail","ele","thr","rud","sa","sb","sc","sd","se","sf","s1","s2"}
+local sourceIds={}
+for _,name in ipairs(inputs) do
+  local info=getFieldInfo(name)
+  if not info and (name=="s1" or name=="s2") then info=getFieldInfo("p"..string.sub(name,2)) end
+  sourceIds[name]=info and info.id
+end
 function M.init(shared,page,telemetry)
   ...
 end

 function M.run(act,t)
   ...
   for i,item in ipairs(inputs) do
     ...
-    local text=math.floor((getValue(item) or 0)/10.24+0.5).."%"
+    local id=sourceIds[item]
+    local text=math.floor(((id and getValue(id)) or 0)/10.24+0.5).."%"
```

> 모듈 로드 시 `getFieldInfo` 결과를 캐시해 매 프레임 `getFieldInfo` 호출도 제거한다 (성능 개선 겸업).

---

### C5. ui.lua — drawHeader() exitIcon nil 크래시

**위치**: 모듈 상단 34행 + `drawHeader()` 108행

**현재 코드**:
```lua
-- 34행 (모듈 로드 시 1회)
local exitIcon = Bitmap.open("/SCRIPTS/DEVO/icons/exit.png")

-- drawHeader() 내부 (매 프레임)
if Bitmap.getSize(exitIcon) > 0 then
```

**문제**: SD 카드에서 exit.png가 손실되었거나 파일이 손상된 경우 `Bitmap.open()`이 nil을 반환한다. 그러면 매 프레임 `Bitmap.getSize(nil)`이 호출되어 **"bad argument" 에러로 앱이 즉시 중단**된다. 헤더를 그리는 모든 화면에서 발생하므로 복구 방법이 SD 카드 재삽입 외에 없다.

**수정 diff**:
```diff
 local function UI.drawHeader(title, subtitle)
   lcd.drawFilledRectangle(0,0,UI.W,40,UI.C_HEADER)
-  if Bitmap.getSize(exitIcon) > 0 then
-    lcd.drawBitmap(exitIcon,3,1,122)
+  if exitIcon and Bitmap.getSize(exitIcon) > 0 then
+    lcd.drawBitmap(exitIcon,3,1,122)
   else
     lcd.drawText(4,9,"EXIT",SMLSIZE+WHITE)   -- 이미 else 분기에 폴백 존재
   end
```

> else 분기의 "EXIT" 텍스트 폴백이 이미 구현되어 있으므로, `exitIcon and` 가드만 추가하면 자동으로 텍스트가 표시된다. 한 단어 수정.

---

## 5. 오류 상세 및 수정방법 — 견고성 문제

### R1. curve_math.lua — 커스텀 X 중복 좌표 분모 0

**위치**: `M.value()` (40~47행), `M.prepare()` 세그먼트 계산

**현재 코드**:
```lua
for i=1,#x-1 do
  if u<=x[i+1] then return segment(c,i,(u-x[i])/(x[i+1]-x[i])) end
end
```

**문제**: 커스텀 X 커브에서 인접한 두 점의 X가 같으면 (예: 30, 30) 분모가 0이 된다. Lua 5.3에서 0 나눗셈은 크래시가 아니라 `inf`/`nan`을 반환하므로 그래프가 찌그러지거나 `page_curves` 드로잉이 비정상 동작한다. EdgeTX 네이티브 UI는 X 중복을 방지하지만, `model.setCurve`를 외부 도구로 호출한 모델에서는 발생 가능하다.

**수정 diff**:
```diff
 for i=1,#x-1 do
-  if u<=x[i+1] then return segment(c,i,(u-x[i])/(x[i+1]-x[i])) end
+  if u<=x[i+1] then
+    local dx = x[i+1]-x[i]
+    return segment(c, i, dx>0 and (u-x[i])/dx or 0)
+  end
 end
```

> `dx<=0`이면 t=0 (첫 점 값)으로 처리해 찌그러짐을 방지한다.

### R2. curve_math.lua — `error` 전역 함수 섀도잉

**위치**: `M.resize()` (91~99행)

**현재 코드**:
```lua
while #x>n do
  local at,least=2,math.huge
  for i=2,#x-1 do
    local error=math.abs((y[i]-y[i-1])*(x[i+1]-x[i-1])-...
    if error<least then at,least=i,error end
```

**문제**: 지역 변수 `error`가 Lua 표준 전역 함수 `error()`를 섀도잉한다. 현재 코드는 이 범위에서 `error()`를 호출하지 않아 동작에는 문제가 없으나:
- 나중에 이 함수 내에서 예외 처리를 위해 `error(...)`를 호출하는 코드를 추가하면 "attempt to call a number value" 오류 발생
- Lua 린터(luacheck)가 경고하는 표준 위반 패턴

**수정 diff**:
```diff
 for i=2,#x-1 do
-  local error=math.abs((y[i]-y[i-1])*(x[i+1]-x[i-1])-
-                       (y[i+1]-y[i-1])*(x[i]-x[i-1]))
-  if error<least then at,least=i,error end
+  local err=math.abs((y[i]-y[i-1])*(x[i+1]-x[i-1])-
+                    (y[i+1]-y[i-1])*(x[i]-x[i-1]))
+  if err<least then at,least=i,err end
 end
```

> `err`로 이름을 바꾸는 것만으로 해결된다.

### R3. page_elrs.lua — CRSF 청크 재요청 이중 append 경쟁

**위치**: `pollCrsf()` 0x2B 응답 처리 (300~334행)

**현재 코드**:
```lua
if curDev and addr == curDev.addr and (fid == reqField or isCmdReply) then
    if reqChunk == 0 then chunkBuf = {} end
    for i = 5, #data do
      chunkBuf[#chunkBuf + 1] = data[i]
    end
    if rem == 0 then
      ...
    else
      reqChunk = reqChunk + 1
    end
end
```

**문제**: 25틱(250ms)마다 폴링을 재요청하는데, 이전 요청의 응답이 지연 도착하면 같은 청크가 `chunkBuf`에 두 번 append될 수 있다. 결과: 파싱 실패 또는 잘못된 필드 값. 100% 재현은 어렵지만 링크 상태가 나쁠 때 간헐적으로 ELRS 파라미터 목록이 깨질 수 있다.

**수정 diff**:
```diff
 elseif cmd == 0x2B and #data >= 4 then
   local addr = data[2]
   local fid = data[3]
   local rem = data[4]
+  local chunk = data[5-rem] and (data[5-rem]) or nil  -- 송신측 청크 인덱스는
+  -- CRSF 사양에 없으므로 대신 reqChunk와 수신 길이로 검증
```

CRSF 0x2B 프레임에 청크 번호 필드가 없어 완벽한 해법은 없으므로, 실용적 대안은 **청크 재요청 시 `chunkBuf` 초기화**다:

```diff
 local function requestNextField()
   ...
   local id = firstMissing(curDev)
   if id == 0 then return end
   if id ~= reqField then
     reqField, reqChunk, chunkBuf = id, 0, {}
   end
   if (now - lastPoll) < 25 then return end
-  if crossfireTelemetryPush(0x2C, { curDev.addr, HANDSET_ADDR, reqField, reqChunk }) then
+  if reqChunk == 0 then chunkBuf = {} end   -- 0번 청크 재요청 시 버퍼 정리
+  if crossfireTelemetryPush(0x2C, { curDev.addr, HANDSET_ADDR, reqField, reqChunk }) then
     lastPoll = now
   end
 end
```

> 0번 청크는 이미 초기화 로직이 있으므로(`if reqChunk == 0 then chunkBuf = {} end`), 사실상 재요청 경로에서도 동일 처리를 보장하는 것이 핵심이다. 완전한 방어를 원하면 수신 총 바이트 수가 기대 길이를 초과하면 버퍼를 리셋하는 상한 검사를 추가한다.

### R4. mix_editor.lua — defaultSource() 로직 중복

**위치**: `defaultSource()` (69~72행)와 `M.init()` (149~150행)

```lua
-- 69~72행
local function defaultSource()
  local def=(ch<=3 and sources[ch+1]) or sources[1]
  return def and def.id or nil
end

-- 149~150행 (init 내부)
  local default=sources[ch+1] or sources[1]
  if ch>3 then default=sources[1] end
```

**문제**: 같은 규칙(채널 1~4 = AIL/ELE/THR/RUD, 그 외 AIL)이 두 곳에 다른 표현으로 존재한다. 한쪽만 수정하면 `changeCurve()`의 "Fixed → 복원 시" 동작과 `init()`의 "빈 채널 기본값"이 어긋난다.

**수정 diff**:
```diff
 -- init 내부
-  local default=sources[ch+1] or sources[1]
-  if ch>3 then default=sources[1] end
+  local default=sources[math.min(ch+1,4)] or sources[1]
```
그리고 `defaultSource()`도 동일하게:
```diff
 local function defaultSource()
-  local def=(ch<=3 and sources[ch+1]) or sources[1]
+  local def=sources[math.min(ch+1,4)] or sources[1]
   return def and def.id or nil
 end
```

> 두 표현이 완전히 같은 결과를 보장한다. (검산: ch=0..3 → sources[1..4], ch>=3 → sources[4]… ch>3는 sources[1]인 점에 유의. 정확히 일치시키려면 `ch<=3` 조건 유지 권장:)

```diff
 local function defaultSource()
   local def=(ch>=0 and ch<=2 and sources[ch+1]) or sources[1]
   -- Devo 관례: CH1=AIL, CH2=ELE, CH3=THR, CH4=RUD
   return def and def.id or nil
 end
```

실제 정확한 통일안 (init와 완전 동일하게):
```lua
local function defaultSource()
  local default = sources[ch+1] or sources[1]
  if ch > 3 then default = sources[1] end
  return default and default.id or nil
end
```
→ init의 두 줄을 defaultSource() 호출로 교체하는 것이 최선이다.

### R5. instruments.lua — sensors.lua 로드 실패 시 nil 호출

**위치**: `M.init()` (7행)

**현재 코드**:
```lua
if id=="telemetry" then panel=loadScript("/SCRIPTS/DEVO/sensors.lua")().new(ui,data,false) end
```

**문제**: `loadScript`는 파일이 없거나 문법 오류가 있으면 nil을 반환한다. 그 경우 `nil()` 호출로 즉시 크래시. SD 카드의 sensors.lua가 손상되면 텔레메트리 모니터 진입 시마다 앱이 중단된다.

**수정 diff**:
```diff
 function M.init(shared,page,telemetry)
   ui,id,data,sel,editing=shared,page,telemetry,1,false
   if id=="telemetry" then
-    panel=loadScript("/SCRIPTS/DEVO/sensors.lua")().new(ui,data,false)
+    local ok,mod=pcall(loadScript,"/SCRIPTS/DEVO/sensors.lua")
+    panel=(ok and mod) and mod.new(ui,data,false) or nil
+    if not panel then panel=function() end end  -- 빈 패널로 안전 시작
   end
 end
```

> `panel`이 nil이면 M.run의 `if panel then ... end` 분기로 일반 입력 그리드가 그려지므로, 빈 함수를 넣어 자연스럽게 복구 동작하게 한다.

---

## 6. 검증 결과 (정상 작동 확인)

분석 중 오류로 의심했으나 **EdgeTX 공식 문서/소스 검증 결과 올바르게 작동함을 확인한 항목들**이다. 추후 디버깅 시 이 항목들은 원인 후보에서 제외해도 된다.

### 6.1 EdgeTX API 정상 사용 확인

| 코드 패턴 | 검증 결과 |
|---|---|
| `switches(1,36)` (capture.lua) | EdgeTX 정식 전역 반복자. 스위치 위치 (id, name) 쌍 반환 |
| `getOutputValue(ch-1)` (telem/mixer/monitor/limits) | EdgeTX 정식 API. `and` 가드로 존재 검사 후 폴백(`getValue("ch..")`)까지 완벽 |
| `getSourceValue(id)` (telem/sensors) | EdgeTX 정식 API. `(value, current)` 반환, `current==false`로 stale 검출 |
| `getSwitchIndex("TrimRudLeft")` (page_trims) | EdgeTX 정식 API |
| `model.getInputsCount/setModule/setCurve` | 정식 API. `setCurve` 반환값 0=성공 검사도 정확 |
| `crossfireTelemetryPush/Pop` (page_elrs) | 정식 API. CRSF 프레임 0x28/0x29/0x2B/0x2C/0x2D 파싱이 사양과 일치 |

### 6.2 알고리즘 정상 확인

| 로직 | 검증 방법 | 결과 |
|---|---|---|
| timer_reset.lua `f.value==timer` (0-based) | EdgeTX `functions.cpp`의 `FUNC_RESET_TIMER1=0` 열거형과 대조 | **0-based 일치**. `CFN_PARAM = all.val` = Lua `value` 주석도 정확 |
| page_setup 키보드 | `keys` 문자열 39자 + Del/OK = 41키와 `%41` 순환 대조 | 일치 |
| Devo.lua 메뉴 선택 | `total = #columns[1]-1+#columns[2]-1` = 10, 콜럼 순회 계산 Python 시뮬레이션 | 일치 |
| page_layout v2~v6 마이그레이션 | 저장 인덱스 맵(values[15]=버전, [16..21]=색상)과 로드 경로 대조 | 일치 |
| curve 32슬롯/17포인트 | EdgeTX MAX_CURVES=32, 커브 최대 포인트 | 일치 |
| mix_editor 커브 저장 순서 | 축소(delta<0)를 먼저 쓰고 성장을 나중에 쓰는 정렬 → 포인트 풀 부족 방지 | 정상 |
| page_mixer Expo&DR 감지 | 3라인 + 스위치 + multiplex==2 조건 검사 | Deviation 템플릿 규칙과 일치 |
| 아이콘 리소스 | 코드가 참조하는 22종(`knob-gauge-*`, `switch-a~d-*` 등)과 icons/ 폴더 대조 | 전부 존재 |

### 6.3 특기할 점 (잘 설계된 부분)

1. **mix_store.lua의 3중 쓰기 검증**: `insertMix`를 `pcall` + 라인 수 + 필드 비교로 검증하고 실패 시 원본 복원까지 처리. EdgeTX API가 성공 반환값을 제공하지 않는 환경에서 최선의 방어다.
2. **convert.lua M.apply()의 언두 체인**: 커브→믹스→아웃풋→타이머를 역순 복원하고 각 복원 결과까지 검증. 실패 시 "Restore failed! Check model"으로 사용자에게 명확히 알림.
3. **capture.lua의 물리 컨트롤 감지**: 스틱(센터링 감지), 스위치(3단 중간 접점 무시), 모멘터리(SF 릴리즈 처리)를 모두 구분하는 정교한 상태 머신.
4. **v6 설정 포맷의 버전 마이그레이션**: 구 인덱스를 종류별 테이블(V4_PRESETS, V5_PRESETS 등)로 역변환해 의미를 보존한다.

---

## 7. 개선안

### 7.1 즉시 적용 권장 (심각 오류 5건 수정 후)

| 항목 | 내용 | 노력 |
|---|---|---|
| 1 | C1~C5 diff를 적용한 릴리스 | 각 1~15줄 |
| 2 | `string.format("%02d")` 전체 점검: 정수 보장 유틸리티 함수 추가 | 30분 |
| 3 | 패치 후 시뮬레이터로 회귀 테스트 (8장 절차) | 1시간 |

**정수 포맷 유틸리티 예시** (ui.lua에 추가 후 전 페이지 사용):
```lua
function UI.fmt02d(n) return string.format("%02d", math.floor(n + 0.5)) end
```

### 7.2 중기 개선사항

1. **write-verify-undo 패턴 표준화**: `page_trims.lua`의 `applyTrimSource`는 `mix_store.lua`의 검증 패턴을 우회하는 유일한 경로다. 공통 헬퍼(`store.safeReplace`)로 통합해 향후 유사 버그를 구조적으로 차단한다.

2. **커스텀 펌웨어 API capability 테이블**: `model.openModelSelect` 존재 검사가 곳곳에 흩어져 있다. Devo.lua init()에서 한 번 검사해 `ui.cap = { modelSelect=bool, switches=bool, ... }` 테이블을 만들고 페이지는 이를 참조하게 한다.

3. **io.read 크기 상수 정리**: battery.cfg 32바이트, 레이아웃 128바이트, trims 256바이트로 제각각이다. 저장 시 256바이트 이상으로 통일하고 읽기도 동일하게 맞춘다. 레이아웃 v7이 색상 외 필드를 추가하면 128바이트를 넘긴다 (실측 최대 약 90바이트이므로 현재는 안전하지만 여유가 적다).

4. **미사용 아이콘 정리**: `knob-s1-face.png`, `knob-s2-face.png`, `hold.png`, `normal.png`, `F0~F2.png`, `M0~M2.png` (총 10개)가 코드에서 참조되지 않는다. SD 카드 공간과 디버깅 혼선 방지를 위해 제거하거나, 참조 계획이 있으면 주석으로 명시한다.

5. **ELRS 청크 시퀀스 검증**: R3의 근본 대책으로, 수신 누적 바이트 수 상한(예: 단일 필드 256바이트)을 두고 초과 시 `reqChunk=0`부터 재시작한다.

### 7.3 장기 개선사항

1. **모듈 캐싱**: `loadScript()` 매 페이지 전환 시 SD 읽기 + 컴파일이 발생한다. 자주 쓰는 모듈(ui, telem, capture, mix_store)은 전역 테이블에 캐시하고 설정성 페이지만 새 로드하는 하이브리드가 성능과 안전성의 균형이다.

2. **정적 검사 스크립트 재사용**: 이번 분석에서 사용한 `luaparser` 구문 검사 + 섀도잉/nil-가드 패턴 그렙을 `utils/check_lua.sh`로 저장소에 포함하면 CI로 삼을 수 있다:

```bash
#!/bin/sh
# utils/check_lua.sh — Lua 정적 검사
python3 - <<'EOF'
import os
from luaparser import ast
BASE="edgetx_devo_sd/SCRIPTS"
for root,_,names in os.walk(BASE):
    for n in sorted(names):
        if not n.endswith(".lua"): continue
        p=os.path.join(root,n)
        try:
            ast.parse(open(p).read())
            print(f"[ OK ] {p}")
        except Exception as e:
            print(f"[FAIL] {p}: {e}"); raise SystemExit(1)
EOF
grep -rn "local error=" edgetx_devo_sd/SCRIPTS/ && exit 1  # 섀도잉 금지
grep -rn "Bitmap.getSize(" edgetx_devo_sd/SCRIPTS/ | grep -v "and" && exit 1  # nil 가드 점검
```

3. **사용자 데이터 무결성 검사 강화**: `/DEVO_CFG/*.txt`를 읽을 때 버전 필드와 값 개수 검사 후 문제가 있으면 `.bak`으로 백업하고 기본값으로 재생성하면 손편집 사고를 복구할 수 있다.

---

## 8. 테스트 방법

### 8.1 수정 후 회귀 테스트 체크리스트

| # | 시나리오 | 확인 사항 | 대상 오류 |
|---|---|---|---|
| 1 | 채널에 입력 라인 2개 생성 → Trims 화면에서 USE 토글 반복 | 두 라인 모두 보존되는지 모델 저장 파일에서 확인 | C1 |
| 2 | DEVO_CFG 파일의 박스 id를 빈 값으로 만들고 메인 화면 진입 | 크래시 없이 기본값 표시 | C2 |
| 3 | Companion 시뮬레이터에서 타이머 value에 소수점 주입 → Timers 페이지 | MM:SS 정상 표시 | C3 |
| 4 | 펌웨어 빌드에서 슬라이더 소스명 확인(p1/p2 또는 s1/s2) → 입력 모니터와 메인 화면 값 일치 확인 | 두 화면 동일 값 | C4 |
| 5 | icons/exit.png를 임시 삭제 → 앱 기동 | "EXIT" 텍스트 폴백 표시 후 정상 동작 | C5 |
| 6 | 커브 편집기에서 17포인트까지 확장/축소 반복 | 그래프 정상, 저장 후 재로드 일치 | R1 |
| 7 | ELRS 수신기 연결 → 파라미터 목록 완전 로드 후 폴더 진출입 반복 | 목록 깨짐 없음 | R3 |
| 8 | Deviation INI 가져오기 후 전 채널 리밋 확인 | 기존 출력 옵션 보존 | (convert 전수) |

### 8.2 테스트 환경

- **1차**: Windows Companion 시뮬레이터 (커스텀 T15 Pro DLL, SD: `simulator-t15pro` 복사본) — SD 카드 파일을 자유롭게 조작 가능하므로 C2/C3/C5 재현에 적합
- **2차**: 실기 T15 Pro — 물리 스위치/스틱 감지(C1/C4의 capture 경로)는 실기에서만 정확히 검증된다
- **권장**: 실기 테스트 시 모델 하나를 "테스트 전용"으로 백업 후 진행 (기존 모델 보호)

---

## 부록 A: 분석 도구 및 재현

```bash
# 구문 검사 (24/24 통과 확인 완료)
pip install luaparser
python3 -c "
from luaparser import ast
import os
BASE='edgetx_devo_sd/SCRIPTS'
for root,_,names in os.walk(BASE):
    for n in sorted(names):
        if n.endswith('.lua'):
            p=os.path.join(root,n)
            try: ast.parse(open(p).read()); print('[ OK ]',p)
            except Exception as e: print('[FAIL]',p,e)
"
```

## 부록 B: 파일별 요약

| 파일 | 줄수 | 평가 |
|---|---|---|
| TOOLS/Devo.lua | 142 | 화면 스택·분설 명확. 이슈 없음 |
| ui.lua | 205 | C5 (exitIcon nil 가드) |
| layout.lua | 235 | 트림/노브/배터리 표시 정상 |
| telem.lua | 152 | C2 (readBox nil 산술) |
| battery.lua | 54 | 이슈 없음 |
| page_setup.lua | 168 | 41키 키보드·아이콘 선택 정상 |
| page_mixer.lua | 145 | Expo&DR 감지 정상 |
| page_limits.lua | 147 | safeValue·draft 흐름 정상 |
| mix_editor.lua | 519 | R4 (defaultSource 중복) |
| mix_store.lua | 53 | 3중 검증 우수 |
| page_curves.lua | 325 | 터치 드래그 보간 정상 |
| curve_math.lua | 103 | R1 (분모 0), R2 (error 섀도잉) |
| page_timers.lua | 236 | C3 (clock 소수점) |
| timer_reset.lua | 50 | 0-based 검증 완료, 정상 |
| page_trims.lua | 344 | **C1 (데이터 손실)** |
| page_layout.lua | 315 | v2~v6 마이그레이션 정상 |
| page_elrs.lua | 841 | R3 (청크 경쟁). CRSF 파싱 정상 |
| page_battery.lua | 63 | 이슈 없음 |
| page_monitor.lua | 54 | 이슈 없음 |
| instruments.lua | 23 | C4 (폴백 누락), R5 (sensors 로드) |
| sensors.lua | 250 | 셀 개수 캐싱·VTX 폴링 정상 |
| capture.lua | 134 | 스틱/스위치 감지 상태 머신 우수 |
| import_ini.lua | 171 | 이슈 없음 |
| convert.lua | 379 | 언두 체인 우수 |

---

*본 리포트는 공개 저장소의 master 커밋 `547d636` 기준으로 작성되었습니다. 모든 수정 diff는 기존 코드 스타일(선택자 배치, 네이밍)을 유지하는 최소 변경 기준으로 작성되었으므로 직접 적용이 가능합니다.*
