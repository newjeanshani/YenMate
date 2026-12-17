# YenMate

[![Web (GitHub Pages)](https://github.com/newjeanshani/YenMate/actions/workflows/web.yml/badge.svg)](https://github.com/newjeanshani/YenMate/actions/workflows/web.yml)

**일본에서 공부하며 일하는 한국인 유학생과, 일본을 여행하는 사람을 위한 개인 재무 앱입니다.**
"학비 내는 날, 엔화 지갑에 돈이 충분한가?"를 날짜별 잔액으로 계산합니다.

- **웹앱:** 링크를 받은 사람만 열 수 있도록, 짐작하기 어려운 경로에 배포하고 검색엔진에도 올리지 않습니다(주소는 저장소에 적지 않고 따로 공유합니다). 설치·가입 없이 브라우저에서 열고, 홈 화면에 추가하면 앱처럼 씁니다.
- 같은 Flutter 코드로 웹(PWA)·Android·iOS 앱을 만듭니다. `main` 브랜치에 올리면 GitHub Actions가 검사·테스트를 거쳐 웹판을 자동으로 배포합니다.
- 상태: 개인 프로젝트, 정식 출시 전 시험 버전(1.2.0). 세금·보험·근무 규칙은 공식 자료와 대조했지만 세무사·노무사 검토 전이라 화면에 "예상"으로 표시합니다.

> 日本語の概要は[このページの最後](#日本語の概要)にあります。

## 왜 만들었나요

일본 유학생의 돈 관리는 보통 가계부 앱으로 잘 풀리지 않습니다.

- 엔화(생활비·알바 급여)와 원화(한국에서 보내 주는 돈)를 함께 다루고, 환율에 따라 준비할 원화가 달라집니다.
- 학비·월세처럼 큰돈이 나가는 날이 정해져 있어서, "지금 잔액"보다 "그날 잔액"이 중요합니다.
- 유학생 자격으로는 학기 중 일주일 28시간까지만 일할 수 있고, 급여에는 일본의 세금·보험 규칙이 붙습니다.

YenMate는 이 세 가지를 한 앱에서 봅니다. 처음에는 Android 설치 파일(APK)로 지인에게 나눠 줬는데, iPhone·PC 사용자는 쓸 수 없어서 같은 코드를 웹 애플리케이션(PWA)으로도 내게 되었습니다.

### 대상 사용자

| 모드 | 대상 | 아래 탭 |
| --- | --- | --- |
| 유학생 | 일본에서 공부하며 아르바이트하는 사람 | 홈 · 가계부 · 근무·급여 · 재무계획 · 더보기 |
| 여행 | 일본을 여행하는 사람 | 여행 · 가계부 · 환율 · 면세 |

## 주요 기능

| 영역 | 할 수 있는 것 |
| --- | --- |
| 가계부 | 지출·수입·이체·환전 기록. 잘못 넣은 거래는 지우지 않고 취소 기록을 남깁니다. |
| 지갑 | 현금·은행·전자지갑·카드·보증금 지갑(엔화·원화), 지갑별 잔액, 홈의 "지금 쓸 수 있는 돈" |
| 예산·분석 | 분류별 월 예산, 기간별 지출·수입과 저축률 보고서, CSV 내보내기 |
| 환율 | Frankfurter의 하루 단위 기준환율, 견줄 통화 6개(원화·위안화·미국 달러·호주 달러·유로화·대만 달러), 기간 그래프(7일~1년)와 표, 환전 계산기(수수료 반영), 직접 입력. 인터넷이 안 되면 마지막으로 받은 환율과 받은 시각을 보여 줍니다. |
| 근무·급여 | 근무처·시급, 근무 기록(야간·휴게), 시간외·휴일·심야 가산과 월 60시간 넘는 시간외, 지역 최저임금 비교, 급여 명세 기록 |
| 유학생 근무 한도 | 학기 중 연속 7일 28시간, 방학 중 하루 8시간, 자격외활동 허가 유무 |
| 세금·보험 (예상) | 소득세와 연말정산(2026년분), 월급 원천징수(2026·2027년 월액표), 근로학생공제, 한일 조세조약 학생 조항, 비거주자 20.42%, 주민세(도쿄 23구), 국민건강보험(세타가야구 기준) |
| 재무계획 | 반복 예정(학비·월세·급여 등)으로 날짜별 잔액 예측, 다음 학비를 내고 남는 돈, 원화로 준비할 돈, "조건을 바꿔 계산하기"(환율·근무·장학금·큰 지출 등 조건을 넣어 원래 계획과 비교한 미리보기), 지역 평균·내 지출로 본 생활비 |
| 여행 | 여행 기간·예산으로 하루에 쓸 돈, 여행 지출, 내가 바꾼 환전의 평균 환율, 면세(돌려받을 세금 10%·8%, 구매일부터 90일 안 출국) |
| 백업·복원 | 비밀번호로 잠근 백업 파일(Argon2id + XChaCha20-Poly1305), 복원 전에 무엇이 들어 있는지 미리 보기 |
| 언어·접근성 | 한국어·일본어·영어, 화면 읽기(TalkBack·VoiceOver), 글자 200%, 밝게·어둡게(기기 설정을 따름), 넓은 화면에서 두 칸 배치 |
| 웹판(PWA) | 홈 화면에 추가, 주소창 없는 화면, 오프라인 실행, 새 버전 안내, 브라우저 저장소의 한계 안내 |

아직 없는 것: CSV 가져오기, 워킹홀리데이 전용 기능, 실시간(분 단위) 환율, 기기 간 동기화, 카드 결제일별 청구 구간. 사회보험 가입 판정·고용보험·36협정 상한은 규칙 검토가 끝나지 않아 계산하지 않습니다. 자세한 목록은 [docs/STATUS.md](docs/STATUS.md)에 있습니다.

## 스크린샷

iPhone 17 시뮬레이터(iOS 27.2)에서 연 웹판입니다. 숫자는 시험용으로 넣은 값입니다.

<table>
  <tr>
    <td><img src="docs/images/web/onboarding-ko.png" width="180" alt="시작 화면(한국어)"></td>
    <td><img src="docs/images/web/onboarding-ja.png" width="180" alt="시작 화면(일본어)"></td>
    <td><img src="docs/images/web/home-ko.png" width="180" alt="홈"></td>
    <td><img src="docs/images/web/fx-ko.png" width="180" alt="환율"></td>
    <td><img src="docs/images/web/backup-ko.png" width="180" alt="백업·복원"></td>
  </tr>
  <tr>
    <td align="center">시작 화면</td>
    <td align="center">시작 화면(일본어)</td>
    <td align="center">홈</td>
    <td align="center">환율</td>
    <td align="center">백업·복원</td>
  </tr>
</table>

앱(iOS 시뮬레이터) 화면과 디자인 개편 전후 사진은 [docs/design/](docs/design/)에 있습니다.

## 기술 스택

| 구분 | 사용 |
| --- | --- |
| 언어·프레임워크 | Dart 3.14.2, Flutter 3.50.2 (웹: CanvasKit 렌더러, dart2js) |
| 상태 관리 | flutter_riverpod 3.5.0 |
| 저장소 | SQLite + drift 2.35.4. 웹은 `sqlite3.wasm`과 브라우저 저장소(OPFS 또는 IndexedDB), 휴대폰은 앱 전용 폴더의 파일 |
| 암호화 | cryptography 2.9.0 (Argon2id 키 유도, XChaCha20-Poly1305) |
| 환율 | http 1.6.0 → [Frankfurter API](https://frankfurter.dev) (키 없음) |
| 파일 | file_selector 1.1.0, share_plus 13.3.1 |
| PWA | Web App Manifest, 직접 작성한 서비스 워커(Cache Storage, SHA-256 확인), 콘텐츠 보안 정책(CSP) |
| CI/CD | GitHub Actions(커밋 해시로 고정한 액션), GitHub Pages |
| 테스트 | flutter_test 326개(도메인·데이터·화면·웹 설정) |

## 시스템 아키텍처

```mermaid
flowchart LR
  subgraph Browser["브라우저 (iPhone·Android·PC)"]
    UI["화면 lib/ui"] --> State["Riverpod lib/state"]
    State --> Domain["규칙·계산 lib/domain<br/>(순수 Dart)"]
    State --> Data["저장·환율·백업 lib/data"]
    Data --> Worker["SQLite 작업자<br/>drift_worker.js + sqlite3.wasm"]
    Worker --> Store[("OPFS 또는 IndexedDB<br/>사용자 기록")]
    SW["서비스 워커 sw.js"] --> Cache[("Cache Storage<br/>앱 파일")]
  end
  Pages["GitHub Pages"] -- "앱 파일(HTTPS)" --> SW
  Data -- "통화 코드·날짜만(HTTPS)" --> FX["Frankfurter API"]
```

- 화면(`lib/ui`)과 계산 규칙(`lib/domain`)을 나눴습니다. 금액·환율·날짜·원장·세금·근무 규칙은 Flutter에 기대지 않는 순수 Dart라 웹과 휴대폰 앱이 그대로 같이 씁니다.
- 플랫폼마다 다른 부분(DB 열기, 임시 파일, 새 버전 안내)은 조건부 import로 웹용·휴대폰용 파일을 나눴습니다.
- 사용자 기록은 기기(브라우저) 밖으로 나가지 않습니다. 서버는 앱 파일을 주는 GitHub Pages와 환율 API뿐입니다.

설계에서 신경 쓴 점:

- 돈은 정수 최소 단위(1엔·1원)로, 환율은 유리수로 계산해 반올림을 한 곳에서만 합니다.
- 복식부기 원장: 거래는 통화별 차변·대변 합이 0이 되게 저장하고, DB 제약(CHECK·UNIQUE·외래키·트리거)과 무결성 검사로 지킵니다. 저장은 멱등 키가 있어 두 번 눌러도 한 번만 들어가고, 실패하면 전부 되돌립니다.
- 날짜는 기기 시간대와 관계없이 도쿄 날짜로 셉니다.
- 법규 규칙 레지스트리: 규칙마다 공식 자료·확인일·검토 단계를 두고, 손으로 옮긴 기대값 테스트를 통과한 규칙만 켭니다. 켜지 않은 규칙의 결과는 0이 아니라 "계산 안 함"으로 보여 줍니다(`lib/domain/rules.dart`).
- 웹의 서비스 워커는 빌드 목록의 SHA-256과 맞는 파일만 저장해, 새 버전과 옛 버전 파일이 섞이지 않게 합니다.

자세한 구조·저장소 선택·업데이트 흐름·보안은 [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)에 있습니다.

## 로컬에서 실행하기

필요한 것: Flutter 3.50.2(stable), Chrome 같은 브라우저, Python 3(빌드 뒷정리와 간단한 서버).

```bash
flutter pub get
```

```bash
flutter run -d chrome --web-port 8080
```

- 포트를 고정해야 다음 실행 때도 같은 브라우저 저장소(같은 기록)를 씁니다.
- 개발 실행에서는 서비스 워커가 아무것도 저장하지 않습니다. 오프라인 실행과 새 버전 안내는 아래 배포용 빌드로 확인합니다.

배포판과 같은 PWA 빌드를 로컬에서 열려면:

```bash
tool/build_web.sh
```

```bash
python3 -m http.server 8080 --directory build/web
```

그다음 브라우저에서 <http://localhost:8080> 을 엽니다. Android·iOS 앱 실행과 테스트 목록은 [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md)에 있습니다.

## 빌드와 배포

- **자동 배포:** `main` 브랜치에 push하면 `.github/workflows/web.yml`이 형식 검사 → 정적 분석 → 테스트 → 웹 빌드 → GitHub Pages 배포를 합니다. 풀 리퀘스트는 빌드까지만 하고 배포하지 않습니다.
- **공유 링크로만 열기:** 앱은 `https://<사용자>.github.io/YenMate/<공유 경로>/`에만 올리고, 저장소 주소 맨 위에는 안내 화면(`pages_root/`)만 둡니다. 공유 경로는 GitHub Actions 비밀값 `PAGES_APP_DIR`에만 있고 코드·로그에 나오지 않으며, 배포가 끝나면 빌드 묶음(아티팩트)도 지웁니다. 로그인 같은 잠금은 아니어서, 링크를 받은 사람은 누구나 열고 다른 사람에게 넘길 수 있습니다.
- **처음 한 번:** 저장소 Settings → Pages → Build and deployment → Source를 "GitHub Actions"로 두고, Settings → Secrets and variables → Actions에 `PAGES_APP_DIR`(영어 소문자·숫자 16~64자)을 넣습니다.
- **직접 빌드:** 사이트 맨 위(`/`)에 올릴 때는 `tool/build_web.sh`. GitHub Pages와 같은 구성은 `tool/build_web.sh /YenMate/<공유 경로>/` 다음 `python3 tool/assemble_pages.py build/web build/pages --app-dir <공유 경로>`. 서버 코드·API 키가 없어 정적 호스팅이면 어디든 올릴 수 있습니다.
- 앱에는 API 키 같은 비밀값이 없어서 `.env` 예시 파일을 두지 않았습니다. 배포에 쓰는 비밀값은 공유 경로 하나입니다.

단계별 안내, 다른 호스팅(Cloudflare Pages·Vercel·Netlify)에 올릴 때 주의할 점, 되돌리는 방법은 [docs/DEPLOY.md](docs/DEPLOY.md)에 있습니다.

## 데이터 저장과 개인정보

- 회원가입·로그인이 없고, 개발자가 운영하는 서버도 없습니다. 광고·이용 통계·오류 수집 도구와 쿠키를 쓰지 않습니다.
- 기록은 그 기기의 브라우저 저장소(웹) 또는 앱 전용 폴더(휴대폰 앱)의 SQLite에만 저장됩니다.
- 바깥으로 나가는 요청은 앱 파일을 받는 GitHub Pages와, 환율을 받는 Frankfurter(통화 코드와 날짜만)뿐입니다. 두 서버는 접속한 IP 주소를 받을 수 있습니다. 앱 주소(공유 경로)는 바깥 요청에 싣지 않습니다(`no-referrer`).
- 같은 링크로 여러 사람이 들어와도 기록은 각자 브라우저에만 있어서 서로 볼 수 없습니다.
- 브라우저의 사이트 데이터를 지우면 기록도 지워지고, 기기끼리 자동으로 맞춰지지 않습니다. 앱 안(시작 화면·백업 화면)에서도 알리고, 기기를 옮길 때는 비밀번호 백업 파일로 옮깁니다.
- CSV 내보내기 파일은 암호화되지 않습니다.

자세한 내용은 [docs/PRIVACY.md](docs/PRIVACY.md)에 있습니다. 법적 효력이 있는 개인정보 처리방침은 아직 없습니다.

## 알려진 제한

- 웹판은 iPhone 시뮬레이터의 Safari·홈 화면 앱과 데스크톱 Chromium 창에서만 확인했습니다. Android Chrome, 데스크톱 Chrome·Edge·Firefox·Safari, 실제 휴대폰에서는 아직 시험하지 않았습니다.
- iOS 15·16의 Safari는 웹판이 쓰는 CSP 지시어(`'wasm-unsafe-eval'`)를 모르는 것으로 알려져 있어 열리지 않을 수 있습니다(확인하지 못함).
- 처음 열 때 약 16~18MB를 받습니다(화면 엔진·글꼴·SQLite). 그다음부터는 저장해 둔 파일로 엽니다.
- iPhone에서 Safari 탭과 홈 화면 앱은 기록을 따로 저장합니다. 홈 화면에 먼저 추가한 뒤 쓰는 것을 권합니다.
- 세금·보험·근무 규칙은 전문가 검토 전이라 "예상"입니다. 일본어·영어 번역은 원어민 검토를 받지 않았습니다.
- 웹판에서 화면 읽기(VoiceOver·TalkBack)는 확인하지 않았습니다. 휴대폰 앱에서는 TalkBack으로 확인했습니다.
- 공유 링크는 '링크를 아는 사람만' 방식이라 로그인 잠금이 아닙니다. 링크가 퍼졌다면 공유 경로를 바꿔 다시 배포합니다(예전 링크는 열리지 않음, [docs/DEPLOY.md](docs/DEPLOY.md)).
- 환율은 하루 단위 기준환율이라 은행·환전소의 실제 환율과 다릅니다(화면에 "환전 수수료 제외"로 표시).

전체 목록과 확인 범위는 [docs/STATUS.md](docs/STATUS.md)에 있습니다.

## 테스트

```bash
flutter test
```

```bash
flutter analyze
```

- 326개 테스트가 네트워크 없이 돕니다(환율은 고정 응답). 세금 표 경계, 근무시간 한도, 원장 대차, 예측, 백업 암호화·변조 감지, DB 구조 올리기(v1→v6), 화면 흐름·접근성, 웹 설정 파일(CSP·매니페스트·서비스 워커)과 공유 링크 구조(안내 화면·옛 서비스 워커 정리·새 버전 알림 조건)를 봅니다.
- GitHub Actions가 push와 풀 리퀘스트마다 같은 검사를 돌립니다.

## 로드맵

- [ ] Android Chrome·데스크톱 브라우저·실제 휴대폰에서 웹판 시험
- [ ] CSV 가져오기(다른 가계부에서 옮겨 오기)
- [ ] 워킹홀리데이 모드(체류 조건 규칙 검토 후)
- [ ] 사회보험 가입 판정·고용보험·36협정 규칙 검증 후 켜기
- [ ] 카드 결제일별 청구 구간
- [ ] 세무사·사회보험노무사 검토, 일본어·영어 원어민 검토
- [ ] 정식 개인정보 처리방침, 필요하면 자체 도메인
- [ ] (검토) 기기 간 동기화: 서버와 개인정보 부담이 커서 백업 파일 방식을 먼저 다듬습니다

## 문서

| 문서 | 내용 |
| --- | --- |
| [docs/INSTALL.md](docs/INSTALL.md) | iPhone·Android·PC에서 웹앱 설치하기, 기록 옮기기, 지우기 |
| [docs/DEPLOY.md](docs/DEPLOY.md) | GitHub 업로드와 GitHub Pages 배포, 다른 호스팅, 되돌리기 |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | 구조, 웹 저장소 선택, PWA 구성, 빌드 과정, 보안 |
| [docs/PRIVACY.md](docs/PRIVACY.md) | 데이터가 저장되는 곳과 바깥으로 나가는 요청 |
| [docs/WEB_VS_APP.md](docs/WEB_VS_APP.md) | Android 앱(APK)과 웹판 비교 |
| [docs/STATUS.md](docs/STATUS.md) | 구현한 것, 확인한 범위, 남은 문제 |
| [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) | Android·iOS 실행, 테스트 목록, 기능별 확인 기록 |
| [docs/design/DESIGN_SYSTEM.md](docs/design/DESIGN_SYSTEM.md) | 디자인 기준 |
| [CHANGELOG.md](CHANGELOG.md) | 버전별 변경 기록 |

## 라이선스

아직 이 프로젝트의 라이선스를 정하지 않았습니다(라이선스 파일 없음). 코드를 가져다 쓰려면 먼저 [Issues](https://github.com/newjeanshani/YenMate/issues)로 문의해 주세요.

함께 쓰는 것:

- 웹 글꼴 Noto Sans·Noto Sans KR·JP·Math·Symbols·Noto Color Emoji: SIL Open Font License 1.1 (`web/fonts/LICENSES`)
- 사용한 패키지의 라이선스는 앱의 설정 → 앱 정보 → 오픈소스 라이선스에서 볼 수 있습니다.
- 환율: Frankfurter (frankfurter.dev)

## 日本語の概要

**YenMate**は、日本で勉強しながらアルバイトをする韓国人留学生と、日本を旅行する人のための家計簿・資金計画アプリです。「学費の支払日に円の口座残高は足りるか」を日付ごとの残高で計算します。

- **Webアプリ:** リンクを共有された人だけが開けるよう、推測しにくいパスに公開し、検索エンジンにも登録していません(アドレスはリポジトリに書かず、個別に共有します)。インストール・会員登録は不要で、ホーム画面に追加するとアプリのように使えます。
- **主な機能:** 円・ウォンの財布と家計簿、月予算とレポート、為替レート(Frankfurter、6通貨と比較、期間グラフ、両替計算)、アルバイトの勤務記録と割増賃金、留学生の資格外活動の時間制限(連続7日で28時間など)、所得税・住民税・国民健康保険の見込み額、学費日程に基づく資金繰り予測とシナリオ比較、旅行モード(1日の予算・免税)、パスワード付きバックアップ。韓国語・日本語・英語に対応しています。
- **技術:** Flutter 3.50.2 / Dart 3.14.2、Riverpod、SQLite(drift、WebではOPFS/IndexedDB上のsqlite3.wasm)、自作のService WorkerによるPWA(オフライン起動・更新通知)、GitHub ActionsによるGitHub Pagesへの自動デプロイ、テスト301件。
- **データとプライバシー:** アカウントも開発者のサーバーもありません。記録は端末(ブラウザ)内のSQLiteにのみ保存され、外部への通信はアプリファイルの取得(GitHub Pages)と為替レートの取得(通貨コードと日付のみ)だけです。
- **注意:** 税金・社会保険・労働時間のルールは公的資料と照合し、手計算の期待値テストに通ったものだけを有効にしていますが、専門家(税理士・社会保険労務士)の確認前のため、画面上はすべて「見込み」と表示しています。日本語訳はネイティブチェック前です。
