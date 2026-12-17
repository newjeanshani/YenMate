# 구조와 기술 설명

YenMate의 코드 구조, 웹판(PWA)이 동작하는 방식, 빌드·배포 과정, 보안 설계를 설명합니다.
실행 방법은 [README](../README.md#로컬에서-실행하기), 배포 순서는 [DEPLOY.md](DEPLOY.md)에 있습니다.

## 1. 웹 전환 방식

YenMate는 처음부터 Flutter로 만든 앱입니다. Flutter는 같은 Dart 코드를 Android·iOS·웹으로 빌드할 수 있으므로, 웹판은 **새로 만들지 않고 같은 코드를 웹으로 빌드**했습니다.

- 화면·계산·저장 코드는 휴대폰 앱과 같습니다. 웹 때문에 다르게 둔 것은 DB 여는 방법, 임시 파일 정리, 새 버전 안내, 몇 가지 웹 전용 안내 문구뿐입니다.
- PWA에 필요한 것(매니페스트, 서비스 워커, 설치용 아이콘, 오프라인 실행, 새 버전 안내)은 Flutter 기본 서비스 워커 대신 직접 만들었습니다. Flutter의 기본 서비스 워커는 없어질 예정(deprecated)이고, 받은 파일 내용을 빌드 목록과 맞춰 보는 확인과 새 버전을 언제 켤지 정하는 흐름을 앱에 맞게 두고 싶어서입니다.
- 웹에서만 쓰는 화면 문구는 `kIsWeb`으로 나누고, 휴대폰 앱에서는 그리지 않는 것을 테스트로 확인합니다(`test/widget/web_notices_test.dart`).

## 2. 코드 구조

```mermaid
flowchart TB
  UI["lib/ui<br/>화면·위젯·테마·글자 포맷"] --> State["lib/state<br/>Riverpod provider"]
  State --> Data["lib/data<br/>DB 스키마·저장소·환율 HTTP·백업·CSV"]
  State --> Domain["lib/domain<br/>순수 Dart: 금액·유리수·날짜·원장·예측·환율·근무·세금·여행·규칙"]
  Data --> Domain
  UI --> I18n["lib/i18n<br/>한국어 원문 → 일본어·영어"]
```

| 폴더 | 내용 |
| --- | --- |
| `lib/domain` | Flutter에 기대지 않는 계산 규칙. 금액은 정수 최소 단위(`money.dart`), 환율·비율은 유리수(`rational.dart`), 날짜는 도쿄 날짜(`local_date.dart`, `clock.dart`). 원장(`ledger.dart`), 날짜별 잔액 예측(`forecast.dart`), 근무시간 한도·가산임금(`work_rules.dart`, `worktime.dart`), 세금(`tax/`), 여행·면세(`travel.dart`), 상황 비교(`scenario.dart`), 법규 규칙 레지스트리(`rules.dart`)와 공식 자료 목록(`sources.dart`) |
| `lib/data` | SQLite 스키마(v6)와 구조 올리기, 저장소(원장·근무·예정·예산·여행·설정·상황), Frankfurter HTTP 클라이언트와 환율 캐시, 암호 백업, CSV, 파일 저장·고르기, 웹 새 버전 안내 연결 |
| `lib/state` | 화면이 쓰는 provider. 저장소와 도메인 계산을 묶습니다. |
| `lib/ui` | 테마(색·글꼴·간격), 공통 위젯, 화면. 가로 840 이상·세로 500 이상이면 두 칸 배치 |
| `lib/i18n` | 화면 문구는 한국어 원문을 키로 쓰고 일본어·영어 표를 둡니다. 빠진 번역과 화면 코드의 하드코딩 한글은 테스트가 잡습니다. |
| `web/` | 웹 진입 페이지, 매니페스트, 서비스 워커, 페이지 스크립트, SQLite 작업자·wasm, 글꼴 |
| `tool/` | 웹 빌드·뒷정리, 웹용 SQLite 작업자 원본, 앱 아이콘 생성, 색 대비 검사 |

### 플랫폼마다 다른 부분

조건부 import로 웹용과 휴대폰용 파일을 나눴습니다. 나머지 코드는 어느 쪽인지 모릅니다.

| 파일 | 휴대폰 앱 | 웹 |
| --- | --- | --- |
| `lib/data/connection.dart` | 앱 전용 폴더의 `yenmate.sqlite` | 브라우저 저장소(아래 4장) |
| `lib/data/local_files.dart` | 내보내기·파일 고르기 임시 사본 정리 | 할 일 없음 |
| `lib/data/app_update_bridge.dart` | 아무것도 하지 않음 | `web/pwa.js`의 새 버전 알림을 받아 화면에 전달 |

## 3. 데이터 모델

모든 기록은 SQLite 하나에 있습니다. 스키마는 SQL로 직접 선언해 CHECK·UNIQUE·외래키·트리거를 DB가 지키게 했습니다.

- **원장:** `entry`(거래 한 건)와 `posting`(지갑·분류별 금액 줄). 한 거래의 `posting`은 통화별로 합이 0이어야 합니다(복식부기). 환전은 통화마다 환전 정산 계정을 둬서 통화별로 맞춥니다. 거래는 지우지 않고 취소 기록을 남깁니다.
- **지갑·분류:** `account`. 사용자가 만드는 은행·현금·전자지갑·보증금·카드, 시스템이 만드는 기초자본·환전 정산, 수입·지출 분류가 모두 계정입니다. 은행·현금·전자지갑·보증금 지갑은 잔액을 아직 넣지 않았는지(`balance_unset`, v6)를 함께 둡니다. 이런 지갑은 합계와 가용 금액 계산에서 빠지고, 잔액을 넣으면 기록과의 차이를 기초잔액 거래로 남깁니다.
- **예정:** `plan`(반복 규칙), `occurrence`(회차), `plan_match`(예정과 실제 거래 연결)
- **근무:** `job`(근무처), `shift`(근무), `break_period`(휴게), `vacation`(방학 기간), `payslip`(급여 명세)
- **그 밖:** `budget`, `trip`·`tax_free_purchase`(여행·면세), `fx_rate`·`fx_fetch_state`(받아 둔 환율과 통화별 상태), `scenario`(저장한 상황), `setting`, `profile`, `audit`

DB 구조를 올릴 때(v1→v6) 휴대폰 앱은 바꾸기 전 파일을 옆에 한 부 남깁니다. 테스트는 예전 구조의 DB를 만들어 지금 구조로 올려 봅니다(`test/data/migration_test.dart`).

## 4. 웹에서 DB 열기

웹에서는 SQLite를 WebAssembly(`web/sqlite3.wasm`)로 돌리고, drift가 웹 작업자(`web/drift_worker.js`) 안에서 브라우저 저장소에 파일을 씁니다. 브라우저마다 쓸 수 있는 방식이 달라서 처음 열 때 실제로 열어 보고 고릅니다(`lib/data/connection_web.dart`).

```mermaid
flowchart TD
  A["작업자에게 쓸 수 있는 방식 묻기<br/>(매번 새 작업자, 단계마다 최대 30초)"] --> B{"이미 저장된<br/>기록이 있나?"}
  B -- 있음 --> C["그 기록이 있는 저장소(OPFS 또는 IndexedDB)를<br/>쓰는 방식만 후보"]
  B -- 없음 --> D["쓸 수 있는 방식 모두 후보<br/>opfsShared → opfsLocks → sharedIndexedDb → unsafeIndexedDb"]
  C --> E["후보를 순서대로 실제로 열어 보기"]
  D --> E
  E -- 열림 --> F["그 방식으로 사용<br/>(unsafeIndexedDb면 '탭 하나로만 열어 주세요' 안내)"]
  E -- "실패: 새 작업자로 다시 확인 후 다음 후보" --> E
  E -- "모두 실패, 기록 있음" --> G["오류 화면<br/>(빈 저장소로 갈아타지 않음)"]
  E -- "모두 실패, 기록 없음" --> H["메모리에만 저장<br/>모든 화면 맨 위에 '기록이 저장되지 않아요'"]
```

- 기록이 있는데 그 저장소를 못 열 때 빈 저장소로 넘어가면 기록이 사라진 것처럼 보이므로, 그때는 오류를 그대로 보입니다.
- 실패한 시도가 작업자를 붙잡고 있으면 다음 방식도 같이 멈추므로, 실패할 때마다 새 작업자로 다시 확인합니다.
- 서버가 COOP/COEP 헤더를 보내면 일부 브라우저에서 OPFS 방식이 응답하지 않아 30초 뒤 다음 방식으로 넘어갑니다. 그래서 이 헤더를 쓰지 않습니다.
- 첫 화면이 뜬 뒤 `navigator.storage.persist()`로 저장 공간이 모자랄 때 이 사이트 기록을 먼저 지우지 말아 달라고 요청합니다(Chrome·Safari는 브라우저가 스스로 정함). Firefox는 묻는 창을 띄우므로 자동으로 요청하지 않습니다.

## 5. PWA 구성

| 파일 | 하는 일 |
| --- | --- |
| `web/index.html` | 진입 페이지. CSP, 화면 맞춤(`viewport-fit=cover`), 밝게·어둡게 테마 색, iOS 홈 화면 앱용 메타 태그·아이콘, 매니페스트 연결, 앱을 받는 동안 도는 표시. 인라인 스크립트가 없습니다. |
| `web/manifest.json` | 이름 "YenMate - 일본 생활 가계부", 짧은 이름 "YenMate", `start_url`·`scope` `./`(상대 경로라 어느 경로에 올려도 됨), `display: standalone`, 아이콘 192·512(일반·maskable), 배경·테마 색 `#F3F2EE` |
| `web/pwa.js` | 서비스 워커 등록(`updateViaCache: 'none'`), 새 버전 확인(화면으로 돌아올 때 10분에 한 번, 열어 두면 1시간마다), 새 버전 적용, 첫 화면 뒤 로딩 표시 지우기, 쓴 파일 목록을 서비스 워커에 알려 저장, 저장소 유지 요청 |
| `web/sw.js` | 서비스 워커. 빌드 목록에 있는 같은 사이트 파일만 맡고, 환율 API 같은 다른 사이트 요청과 GET이 아닌 요청은 건드리지 않습니다. |
| `web/flutter_bootstrap.js` | Flutter 시작. 대체 글꼴을 `web/fonts`에서 찾게 하고, Flutter 기본 서비스 워커는 등록하지 않습니다. |

### 서비스 워커가 파일을 저장하는 방식

- 빌드할 때 `tool/web_postbuild.py`가 모든 파일의 경로·크기·SHA-256과 빌드 버전을 `sw.js`의 `BUILD` 자리에 넣습니다. 파일이 하나라도 바뀌면 `sw.js` 내용이 바뀌므로 브라우저가 새 버전을 알아챕니다.
- 저장소 이름은 `yenmate:<사이트 경로>:<빌드 버전>`입니다. 같은 `github.io` 주소에 다른 앱이나 다른 경로의 YenMate가 있어도 서로의 저장분을 지우지 않습니다.
- 받은 파일은 SHA-256이 목록과 같을 때만 저장합니다. 그사이 서버에 새 버전이 올라가 내용이 다르면 저장하지 않고 서버가 준 그대로 넘깁니다. 새 파일과 옛 파일이 섞인 채 저장되는 일을 막기 위해서입니다.
- 설치할 때 늘 필요한 파일(core, 약 10.7MB: 앱 코드, SQLite wasm, 한국어·일본어 글꼴, 아이콘 등)을 받습니다. 화면 엔진(CanvasKit, 브라우저에 따라 둘 중 하나)과 이모지·기호 글꼴처럼 쓸 때만 필요한 파일(약 17.1MB)은 실제로 쓴 것만 저장합니다. 처음 열 때 받는 양은 약 16~18MB입니다.
- 새 버전을 설치할 때 내용이 같은 파일은 지난 버전 저장분에서 옮겨 오고, 바뀐 파일만 새로 받습니다.
- 화면 이동 요청은 앱 첫 화면(`index.html`)만 저장분으로 답합니다. 사이트 맨 위에 올린 빌드에서는 없는 주소를 서버의 `404.html`이 앱 첫 화면으로 돌려보냅니다. GitHub Pages의 공유 링크 구조에서는 앱 위치를 알려 주지 않도록 사이트 맨 위의 404 화면(`pages_root/404.html`)이 나옵니다. 앱 안의 화면 이동은 주소의 `#` 뒤만 바꾸므로 새로 고쳐도 서버 오류가 나지 않습니다.
- 개발 실행(`flutter run`)처럼 `BUILD`가 비어 있으면 아무것도 저장하지 않고, 예전에 저장한 것도 지웁니다.

### 새 버전 흐름

```mermaid
sequenceDiagram
  participant U as 사용자
  participant P as 앱 화면 + pwa.js
  participant W as 새 서비스 워커
  participant S as GitHub Pages
  P->>S: sw.js 확인(화면으로 돌아올 때, 1시간마다)
  S-->>P: 내용이 바뀐 sw.js
  P->>W: 설치
  W->>S: 바뀐 파일만 받기(SHA-256 확인)
  W-->>P: 설치 끝, 대기 중
  P->>U: "새 버전이 준비됐어요" (지금 적용 / 나중에)
  U->>P: 지금 적용
  P->>W: SKIP_WAITING
  W->>W: 켜짐, 지난 버전 저장분 지움
  P->>P: 다시 열기(기록은 브라우저 저장소에 그대로)
```

- 새 버전은 저절로 켜지지 않습니다. 쓰던 입력이 날아가지 않게 "지금 적용"을 누르거나, 앱을 모두 닫았다 다시 열 때 켜집니다.
- 다른 탭에서 새 버전을 켜면 이 탭은 저절로 다시 열지 않고 안내만 띄웁니다.
- '새 버전'은 이 앱의 서비스 워커(같은 경로의 `sw.js`)끼리만 견줍니다. 처음 설치할 때나, 다른 경로(예: 1.1.0이 남긴 사이트 맨 위)의 서비스 워커에서 넘어올 때는 알리지 않습니다. Safari는 '설치 끝'을 그 서비스 워커가 이미 화면을 맡은 뒤에 알리기도 해서, 화면을 맡은 서비스 워커가 이 앱의 다른 버전일 때만 알립니다(1.1.0의 잘못된 안내를 고친 방식).

## 6. 빌드와 배포 과정

```mermaid
flowchart LR
  A["push to main"] --> B["dart format 검사"]
  B --> C["flutter analyze"]
  C --> D["flutter test (326개)"]
  D --> E["flutter build web --release<br/>--no-web-resources-cdn<br/>--base-href /YenMate/(공유 경로)/"]
  E --> F["tool/web_postbuild.py<br/>안 쓰는 파일 빼기 · 목록·SHA-256 넣기"]
  F --> F2["tool/assemble_pages.py<br/>맨 위: 안내 화면 · 404 · 옛 서비스 워커 정리<br/>(공유 경로)/: 앱"]
  F2 --> G["upload-pages-artifact"]
  G --> H["deploy-pages → 빌드 묶음 지우기<br/>https://newjeanshani.github.io/YenMate/"]
```

- `tool/build_web.sh`가 E·F를 묶습니다. 로컬과 GitHub Actions가 같은 스크립트를 씁니다.
- 공유 경로는 비밀값 `PAGES_APP_DIR`에서 받아 로그에서 가리고(`::add-mask::`), 빌드 출력에도 찍지 않습니다(`YENMATE_HIDE_BASE=1`). 맨 위 파일에 공유 경로가 들어가면 묶기가 멈춥니다. 배포가 끝나면 `github-pages` 빌드 묶음을 지웁니다. 풀 리퀘스트는 무작위 경로로 빌드만 합니다.
- `--no-web-resources-cdn`: 화면 엔진(CanvasKit)을 Google CDN이 아니라 앱과 같은 곳에서 받습니다. 그래서 오프라인에서도 열리고, CSP를 같은 사이트로 좁힐 수 있습니다.
- 빌드 뒷정리가 빼는 파일: 쓰지 않는 다른 렌더러(skwasm·wimp·webparagraph) 파일, 디버그 기호(`*.symbols`, `flutter.js.map`), `.last_build_id`, Flutter 기본 서비스 워커. 필수 파일이 빠지면 빌드를 실패로 끝냅니다.
- 서비스 워커 목록에 든 파일은 51개입니다. 서버 코드와 비밀값이 없어 정적 호스팅이면 어디든 올릴 수 있습니다.

## 7. 보안

### 콘텐츠 보안 정책(CSP)

`web/index.html`의 `<meta http-equiv="Content-Security-Policy">`입니다. GitHub Pages는 응답 헤더를 바꿀 수 없어서 메타 태그로 넣었습니다.

| 지시어 | 값 | 이유 |
| --- | --- | --- |
| `default-src` | `'self'` | 기본은 같은 사이트만 |
| `script-src` | `'self' 'wasm-unsafe-eval'` | 스크립트는 같은 사이트 파일만. 인라인 스크립트와 `eval`은 막고, WebAssembly(CanvasKit·SQLite) 컴파일만 허용 |
| `style-src` | `'self' 'unsafe-inline'` | Flutter 엔진이 스타일을 직접 넣음 |
| `img-src` | `'self' data: blob:` | 앱 이미지와 엔진이 만드는 이미지 |
| `font-src` | `'self' data:` | 앱에 넣은 Noto 글꼴 |
| `connect-src` | `'self' blob: https://api.frankfurter.dev` | 앱 파일, 고른 백업 파일 읽기(`blob:`), 환율 API만 |
| `worker-src` | `'self' blob:` | 서비스 워커, SQLite 작업자 |
| `manifest-src` | `'self'` | 매니페스트 |
| `object-src` | `'none'` | 플러그인 막기 |
| `base-uri` | `'self'` | `<base>` 바꿔치기 막기 |
| `form-action` | `'none'` | 폼 전송 없음 |

- `connect-src`의 `blob:`은 웹 복원에 필요합니다. 웹의 파일 고르기(`file_selector_web`)는 고른 파일을 `blob:` 주소로 넘기고, `XFile.readAsBytes()`가 그 주소를 `XMLHttpRequest`로 읽습니다. 이 값이 없어서 1.1.0 개발 중 웹 복원이 "파일을 열지 못했어요"로 끝났고, 테스트(`test/web/web_files_test.dart`)가 이 목록을 고정합니다.
- iOS 15·16의 Safari는 `'wasm-unsafe-eval'`을 모르는 것으로 알려져 있어, 그 판에서는 웹판이 열리지 않을 수 있습니다(확인하지 못함).

### XSS와 입력 처리

- 화면은 Flutter가 캔버스에 그립니다. 사용자가 넣은 글(메모·지갑 이름 등)은 Flutter의 `Text`로만 보이고 HTML로 해석되지 않습니다.
- 앱 코드와 `web/*.js`에는 `innerHTML`, `eval`, `document.write`, `HtmlElementView`가 없습니다. 인라인 스크립트도 없어서 CSP가 인라인 실행을 모두 막습니다.
- URL 해시·검색어를 읽어 화면에 넣는 곳이 없습니다.
- CSV 내보내기는 `=`, `+`, `-`, `@` 또는 제어문자로 시작하는 글자 칸 앞에 작은따옴표를 붙여 스프레드시트 수식 주입을 막습니다(`lib/data/csv_export.dart`).

### 비밀값과 공급망

- API 키·토큰·서버 비밀값이 없습니다. 환율 API는 키가 필요 없습니다. `.gitignore`가 `.env*`, `*.keystore`, `*.jks`, `key.properties`, 빌드 결과와 설치 파일을 막습니다.
- 공유 경로(`PAGES_APP_DIR`)는 앱의 비밀값이 아니라 '링크를 아는 사람만' 열게 하는 주소입니다. 저장소·로그·빌드 묶음에 남기지 않지만, 링크를 받은 사람은 누구나 알 수 있습니다(잠금 아님).
- 패키지 버전은 `pubspec.lock`으로 고정하고, CI는 `flutter pub get --enforce-lockfile`로 잠금 파일과 다르면 실패합니다.
- GitHub Actions의 외부 액션은 태그가 아니라 커밋 해시로 고정했습니다(태그가 바뀌어도 같은 코드가 돎).
- 워크플로 권한은 최소로 뒀습니다. 빌드 작업은 `contents: read`, `pages: read`만, 배포 작업만 `pages: write`, `id-token: write`와 빌드 묶음을 지울 `actions: write`를 받습니다. 소스를 받을 때 `persist-credentials: false`로 토큰을 남기지 않습니다. 풀 리퀘스트는 빌드만 하고 배포하지 않습니다.

### 백업 암호화

- 키 유도: Argon2id(메모리 19MiB, 2회). 암호화: XChaCha20-Poly1305. 파일마다 무작위 salt·nonce를 써서 같은 기록·같은 비밀번호라도 파일이 매번 다릅니다.
- 암호화하지 않은 머리글(만든 때 등)도 인증 데이터에 넣어, 머리글이나 암호문이 한 글자라도 바뀌면 열리지 않습니다.
- 열린 뒤에도 원장 지문이 맞지 않거나 모르는 열이 섞이면 전부 되돌리고 지금 기록을 그대로 둡니다. 기기를 멈출 만큼 큰 키 유도 설정이 들어 있으면 열지 않습니다.
- 웹에서도 계산하는 동안 화면이 멈추지 않는 것을 확인했습니다(개발용 Mac에서 1.1~1.2초).

## 8. 테스트와 CI

- 테스트 326개: 도메인 계산(금액·환율·세금 표 경계·근무 한도·예측·상황 비교), 저장소(되돌리기·멱등 키·DB 제약·구조 올리기·잔액 미입력과 잔액 맞추기·환율 캐시·백업 변조), 화면 흐름(시작→홈, 입력, 언어 바꾸기, 넓은 화면, 접근성·글자 200%·대비), 웹 설정 파일(CSP·매니페스트·서비스 워커·빌드 목록·공유 링크 구조), 번역 누락. 목록은 [DEVELOPMENT.md](DEVELOPMENT.md#2-테스트)에 있습니다.
- 법규 규칙은 공식 자료의 표·예시에서 손으로 옮긴 기대값으로 테스트하고, 통과한 규칙만 켭니다.
- GitHub Actions(`.github/workflows/web.yml`)가 push와 풀 리퀘스트마다 형식·분석·테스트·웹 빌드를 돌리고, `main`이면 배포까지 합니다.
- 서비스 워커의 실제 동작(오프라인·새 버전)은 자동 테스트가 없고, iPhone 시뮬레이터에서 손으로 확인했습니다([STATUS.md](STATUS.md)).

## 9. 휴대폰 앱과 코드 공유

- 웹판과 Android·iOS 앱은 같은 저장소, 같은 코드입니다. 기능을 고치면 세 판에 함께 들어갑니다.
- 백업 파일은 같은 코드로 만들고 읽으므로, 웹판과 휴대폰 앱 사이에도 백업 파일로 기록을 옮기도록 만들었습니다. 다만 서로 다른 판 사이의 복원은 아직 손으로 해 보지 않았습니다.
- 휴대폰 앱만의 기능: 공유 창으로 파일 보내기, 복원·구조 올리기 전 사본 남기기, iOS의 iCloud 백업 제외, Android 자동 백업 끄기.
