# orchestrate

오늘 · 캘린더 · 할 일 · 가계부 · 읽을 것을 한 화면에 모은 개인 사이트다. 강의와 논문을 읽는 Javis가 함께 들어 있다. 프로그램은 내 PC 안(127.0.0.1)에서만 돌고, 자료는 설치 폴더 밖으로 나가지 않는다.

## 필요한 것

| 무엇 | 비고 |
|---|---|
| Windows 10(1809 이상) 또는 11, 64비트 | Mac에서는 아래의 이전 공개판을 사용한다 |
| 디스크 약 2 GB | Javis 받아쓰기 모델을 받으면 더 |
| 인터넷 | 설치할 때 Node 패키지와 Python 도구를 받는다 |
| Node.js 24 | [Node.js](https://nodejs.org/)를 설치하고 PowerShell을 새로 연다 |

## Windows에서 새로 설치

PowerShell에서 실행하면 `%LOCALAPPDATA%\orchestrate-forme`에 설치된다. 설치기는 릴리스 정보의 Ed25519 서명과 ZIP의 SHA-256을 확인한다. 기존 Windows 공개판의 자료를 쓰려면 아래의 자료 이전 절차를 먼저 따른다.

```powershell
$installer = Join-Path $env:TEMP ('orchestrate-forme-' + [guid]::NewGuid() + '.ps1')
Invoke-WebRequest https://raw.githubusercontent.com/choohui/forme/main/install.ps1 -OutFile $installer -UseBasicParsing -ErrorAction Stop
powershell -NoProfile -ExecutionPolicy Bypass -File $installer -Dir "$env:LOCALAPPDATA\orchestrate-forme"
```

설치가 끝나면 브라우저에 **처음 안내**가 열린다. 관리자 권한은 필요 없다. [Windows 설치기](install.ps1)

### 이전 Windows 자료 옮기기

`v20261121-71f675e`에서 자료를 옮길 수 있다. 구버전 앱의 녹음·채팅·변환을 마치고 앱을 종료한 뒤, 설치 폴더 전체를 별도 위치에 복사한다. 다른 곳에 둔 Javis 작업 폴더도 별도로 복사한다. 위 설치기 다운로드 명령을 실행한 뒤, 아래 예제의 사본 경로를 바꿔 실행한다. 새 설치 폴더는 비어 있어야 한다.

```powershell
$next = Join-Path $env:LOCALAPPDATA 'orchestrate-forme'
powershell -NoProfile -ExecutionPolicy Bypass -File $installer -Dir $next -ExtractOnly
Set-Location $next
npm ci --omit=dev --prefix app
node scripts/migrate-forme.mjs --from 'C:\백업\orchestrate'
```

별도로 복사한 Javis 작업 폴더가 있으면 이전 명령에 `--workspace 'C:\백업\Javis'`를 붙인다. 이전 명령이 끝나면 `data/import-reports/`의 대조표를 읽고 새 폴더에서 `powershell -NoProfile -ExecutionPolicy Bypass -File .\setup.ps1`을 실행한다. 새 앱에서 일정·할 일·가계부·Javis를 확인하고, 필요한 연결은 설정에서 다시 연결한다.

### macOS에서 설치

macOS 13(Ventura) 이상에서는 `v20261121-71f675e`를 사용한다. 아래 명령은 그 판을 받는다. [macOS 공개판](https://github.com/choohui/forme/releases/tag/v20261121-71f675e)

```bash
curl -fsSL https://raw.githubusercontent.com/choohui/forme/main/install.sh | bash
```

ZIP의 SHA-256을 확인하고 `~/Library/Application Support/orchestrate`에 푼 뒤 `setup.sh`를 실행한다. Node.js와 uv가 없으면 Homebrew로 설치할지 묻는다. [Mac 설치기](install.sh) · [Homebrew](https://brew.sh/)

Mac에서 다른 점:

- 키는 macOS 키체인에 들어간다.
- 자동 시작은 launchd(로그인할 때, 매일 06:30)다. 손으로는 `bash scripts/start.sh` · `bash scripts/stop.sh --javis`.
- `v20261121-71f675e`를 이미 쓰는 경우 같은 명령은 설치된 판과 시작 명령을 표시한다. 지우려면 설치 폴더에서 `bash uninstall.sh`를 실행한다.
- Word·PowerPoint 파일을 PDF로 바꾸는 변환은 Windows의 Office를 쓰므로 Mac에서는 빠진다(PDF로 올리면 된다).

## 처음 안내에서 고르는 것

### 1. 쓰는 방식

| | 이 컴퓨터에서만 | 이 컴퓨터를 서버로 |
|---|---|---|
| 여는 곳 | 이 PC의 브라우저 | 이 PC + 내 다른 컴퓨터 · 폰 |
| 주소 | `http://127.0.0.1:8800` | 다른 기기는 `https://<PC 이름>.<tailnet>.ts.net` |
| 더 받는 것 | 없음 | [Tailscale](https://tailscale.com/)(이 PC와 쓸 기기마다, 무료 개인 요금제) |
| 설정 | 없음 | Tailscale 로그인, 주소 잇기, 자동 시작. 화면의 "설정 창 열기"가 한다 |
| 필수 키 | 없음 | 다른 기기 로그인 비밀번호(직접 정한다) |
| 인터넷에 열림 | 아니다 | 아니다(같은 Tailscale 계정의 기기끼리만) |

나중에 바꿀 수 있다(설정 › 키 › 안내 다시 보기).

### 2. 키

키마다 **필수**인지 **선택**인지, 무엇에 쓰는지, 넣지 않으면 무엇이 비는지 적혀 있다. 입력칸 옆 **상세 설명**을 누르면 그 값을 받는 순서가 펼쳐진다. 값은 Windows 자격 증명 관리자에 암호화되어 들어가고 화면에 다시 나오지 않는다.

| 키 | 필수/선택 | 쓰는 곳 |
|---|---|---|
| 다른 기기 로그인 비밀번호 | 서버 방식에서 필수 | 내 계정이 아닌 기기가 들어올 때 |
| 공공데이터포털 | 선택 | 오늘 화면의 날씨 · 미세먼지 · 공휴일 · 버스 도착 |
| 서울 열린데이터광장 | 선택 | 지하철 도착 |
| Google | 선택 | Google 캘린더, 가계부(Google 시트). 연결한 뒤 "가계부 시트 만들기"로 내 드라이브에 가계부 시트를 만든다 |
| Kakao, ntfy | 선택 | 알림 |
| eTL | 선택 | 서울대 eTL의 과제 · 마감, 강의 자료 |

### 3. LLM

요약 · 추천 · AI 패널은 이 PC에 로그인한 Claude Code나 Codex CLI를 쓴다. 구독이 없으면 Claude API 키를 쓸 수 있다: Claude Code를 설치해 두고, 설정 › 키에 키를 넣은 뒤 설정 › 브리핑 · 리뷰 › AI에서 "Claude API 키"를 고른다(고른 곳만 쓴 만큼 과금). 아무것도 없으면 "LLM 없이 쓰기"를 고른다. 나머지 기능은 그대로 쓴다.

## 매일

| 할 일 | 방법 |
|---|---|
| 열기 | `http://127.0.0.1:8800` |
| 켜기 | 자동 시작을 등록했으면 저절로 켜진다. 손으로는 설치 폴더의 `scripts\start.ps1` |
| 끄기 | `scripts\stop.ps1 -Javis` |

## Windows 업데이트

설치한 PC의 설정 › 상태에서 현재 판과 변경점을 확인한다. 새 판이 있으면 **업데이트**를 눌러 적용한다. 적용이 끝나면 화면을 새로고침해 결과와 새 설정을 확인한다. [Windows 공개판](https://github.com/choohui/forme/releases/latest)

**밤에 자동 적용**은 기본값이 꺼져 있다. 설치한 PC에서 켜면 현지 시각 오전 3시에 확인한다. 녹음·답변 생성·자료 이전·백업 등이 진행 중이면 다음 밤으로 미룬다. 새 판이 시작에 실패하면 이전 판과 자료를 복구하고 같은 판의 자동 재시도를 차단한다. 폰에서는 설정과 결과를 확인할 수 있다.

## 지우기

Windows 설치 폴더(`%LOCALAPPDATA%\orchestrate-forme`)에서 다음을 실행한다.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\uninstall.ps1
```

끄고, 자동 시작 작업을 지우고, 프로그램을 지운다. 자료와 키는 지울지 따로 묻는다(기본은 남김). 서버 방식이었다면 먼저 `scripts\mode.ps1 -Mode local`로 다른 기기에서 여는 주소를 끈다.

## 안 될 때

설치 폴더의 `INSTALL.md`에 증상별 확인 방법이 있다. 먼저 볼 것:

- 화면이 안 뜬다: `data\logs\hub-*.err.log`의 끝부분.
- "스크립트를 실행할 수 없습니다": 위 명령처럼 `-ExecutionPolicy Bypass`를 붙여 돌린다(시스템 설정은 바꾸지 않는다).
- 다른 기기에서 안 열린다(서버 방식): 그 기기의 Tailscale이 같은 계정으로 켜져 있는지, 이 PC가 깨어 있는지 본다.

## 자료가 있는 곳

- `data\`: DB, 로그, 매일 03:30의 백업(14개 유지).
- `apps\javis\workspace\`: 강의 · 논문 · 탐구 파일.
- 키: Windows 자격 증명 관리자(이 Windows 사용자 계정으로 암호화). Mac은 로그인 키체인.

서명한 Windows 공개판은 `orchestrate-<판>.zip`, `.sha256`, `latest.json`, `latest.json.sig`를 함께 제공한다. [릴리스 파일](https://github.com/choohui/forme/releases)

## 라이선스

MIT. 전문은 [LICENSE](LICENSE)에 있다(Javis의 바탕인 easy-study의 저작권 고지를 함께 담았다). 함께 들어 있는 다른 것들의 고지는 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
