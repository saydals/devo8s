# Walkera Devo 8S DeviationTX 에뮬레이터 실행 가이드

저장소의 실제 DeviationTX C 펌웨어(`../src/`)와 조종기 내부 스토리지(`../internal-storage/`)를 그대로 실행하는 웹 기반 에뮬레이터입니다.

## 1. 사전 요구사항

- Node.js / npm
- GCC / GNU Make (네이티브 펌웨어 바이너리 빌드용)

## 2. 빌드 및 서버 실행

```bash
cd /root/devo8s/emulator

# (최초 1회) 의존성 설치 (node_modules가 이미 있으면 생략 가능)
npm install

# 네이티브 펌웨어 바이너리 + Next.js 프로덕션 빌드
npm run build

# 에뮬레이터 서버 실행 (기본 포트: 3000)
npm run start
```

서버가 실행되면 브라우저에서 아래 주소로 접속합니다.

- http://localhost:3000

### 다른 포트로 실행할 때

```bash
cd /root/devo8s/emulator
npx next start -p 3001
```

### 개발 모드로 실행할 때 (프론트엔드 코드 수정 시)

```bash
cd /root/devo8s/emulator
npm run build:native   # 최초 1회 또는 src/ 펌웨어 수정 시
npm run dev
```

## 3. `src/` 펌웨어 코드를 수정한 뒤 반영하는 법

펌웨어 C 소스를 수정했다면 네이티브 바이너리만 다시 빌드한 뒤 서버를 재실행(또는 웹 화면의 **재부팅** 버튼 클릭)하면 즉시 반영됩니다.

```bash
cd /root/devo8s/emulator
npm run build:native
npm run start
```

## 4. 조작 방법

- **LCD 화면**: 마우스 클릭 및 드래그로 터치 입력
- **좌측 버튼 3개**:
  - `Exit`: 마우스 클릭 또는 키보드 `Esc`
  - `Up`: 마우스 클릭 또는 키보드 `↑`
  - `Dn`: 마우스 클릭 또는 키보드 `↓`
- **우측 버튼 3개**:
  - `Ent`: 마우스 클릭 또는 키보드 `Enter`
  - `R`: 마우스 클릭 또는 키보드 `→`
  - `L`: 마우스 클릭 또는 키보드 `←`
- **상단 툴바**:
  - `전체 조종기` / `LCD · 버튼 확대`: 화면 보기 전환
  - `재부팅`: 현재 설정을 유지한 채 펌웨어 재시작
  - `초기화`: `../internal-storage/` 원본 상태로 복원 후 재시작

## 5. 참고 사항

- 에뮬레이터는 실행 시 `../internal-storage/`를 `emulator/.runtime-fs/`로 복사해 사용하므로 원본 `internal-storage/` 파일은 수정되지 않습니다.
- 서버 종료는 터미널에서 `Ctrl + C`를 누르면 됩니다.
