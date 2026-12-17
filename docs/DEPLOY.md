# GitHub 업로드와 웹 배포 안내

YenMate 소스를 GitHub에 올리고, 웹판(PWA)을 GitHub Pages로 배포·갱신·되돌리는 방법입니다.

| 항목 | 값 |
| --- | --- |
| 저장소 | <https://github.com/newjeanshani/YenMate> (공개) |
| 앱 주소(공유 링크) | `https://newjeanshani.github.io/YenMate/<공유 경로>/` — 공유 경로는 저장소에 적지 않고 받을 사람에게만 따로 알립니다 |
| 저장소 주소 맨 위 | <https://newjeanshani.github.io/YenMate/> — 안내 화면만 있음("공유받은 링크로만 열 수 있어요") |
| 배포 방식 | `main` 브랜치에 push → GitHub Actions(`.github/workflows/web.yml`) → GitHub Pages |
| 필요한 비밀값 | `PAGES_APP_DIR`(공유 경로) 하나. 환율 API는 키가 필요 없음 |

다른 계정이나 다른 저장소 이름으로 올릴 때는 아래의 `newjeanshani`와 `YenMate`를 바꿔 읽으면 됩니다. 워크플로는 저장소 이름에 맞는 경로(`/<저장소>/`)를 스스로 알아내므로 고칠 곳이 없습니다.

### 공유 링크로만 여는 방식

GitHub Pages(무료)에는 "허락한 사람만 보기" 기능이 없습니다(비공개 사이트는 GitHub Enterprise Cloud 조직 전용). 또 무료 플랜에서 저장소를 비공개로 바꾸면 Pages 사이트가 내려갑니다. 그래서 YenMate는 저장소와 코드는 공개로 두고, 앱만 짐작하기 어려운 경로에 올립니다.

- 앱은 `…/YenMate/<공유 경로>/`에만 있습니다. 저장소 주소 맨 위에는 안내 화면(`pages_root/index.html`)만 있고, 없는 주소에는 앱 위치를 알려 주지 않는 404 화면(`pages_root/404.html`)이 나옵니다.
- 공유 경로는 GitHub Actions 비밀값 `PAGES_APP_DIR`에만 있습니다. 코드·README·커밋에 적지 않고, Actions 로그에는 `***`로 가려집니다. 빌드 묶음(아티팩트)에는 경로가 보이므로 배포가 끝나면 워크플로가 바로 지웁니다.
- 앱 페이지와 안내 화면은 검색엔진에 올리지 않고(`noindex`), 바깥 요청에 주소를 싣지 않습니다(`no-referrer`).
- **잠금이 아닙니다.** 링크를 받은 사람은 누구나 열 수 있고 다른 사람에게 넘길 수 있습니다. 링크가 퍼졌다면 5장대로 공유 경로를 바꿉니다. 같은 링크로 여러 사람이 들어와도 기록은 각자 브라우저에만 있어 서로 볼 수 없습니다.
- 받은 사람만 들어오게 하려면(로그인) GitHub Pages가 아니라 접근 제어가 있는 호스팅(예: Cloudflare Pages와 Cloudflare Access)으로 옮겨야 합니다. 이 저장소에서는 해 보지 않았습니다.
- **1.1.0(12월 14일판)에서 옮길 때:** 1.1.0은 앱을 저장소 주소 맨 위에 올렸습니다. 맨 위에 두는 `pages_root/sw.js`가 그때 남은 옛 서비스 워커와 옛 저장분을 지웁니다(공유 링크 쪽 저장분과 기록은 그대로). 옛 앱을 쓰던 브라우저는 다음에 맨 위 주소를 열 때 저장해 둔 옛 앱이 한 번 더 뜨고, 그다음부터 안내 화면이 나옵니다(iPhone 시뮬레이터 Safari에서 확인). 같은 브라우저 탭은 공유 링크에서도 기록이 그대로 보입니다. iPhone 홈 화면 앱은 옛 앱이 몇 초 보이다가 안내 화면으로 바뀌고(12월 15일 배포 때 확인) 저장소도 따로라서, 그 안의 기록을 옮기려면 배포 전에 옛 앱에서 백업 파일을 만들어 두어야 합니다([INSTALL.md](INSTALL.md)).


## 1. 처음 올리기

### 준비

- GitHub 계정과, 로그인한 `git` 또는 [GitHub CLI](https://cli.github.com/)(`gh`)
- 소스 폴더(저장소를 복제했거나 소스 ZIP을 푼 폴더)

GitHub 웹 화면의 "Upload files"는 한 번에 100개까지만 올릴 수 있어서, 파일이 270개가 넘는 이 프로젝트는 `git`이나 `gh`로 올리는 것을 권합니다.

### 방법 A: gh로 저장소 만들고 올리기

소스 폴더에서 실행합니다.

```bash
git init -b main
```

```bash
git add .
```

```bash
git commit -m "YenMate 1.1.0"
```

```bash
gh repo create YenMate --public --source . --push
```

### 방법 B: 웹에서 빈 저장소를 만들고 git으로 올리기

1. GitHub 오른쪽 위 **+** → **New repository** → 이름 `YenMate`, **Public**을 고릅니다. README·.gitignore·라이선스는 추가하지 않습니다(빈 저장소).
2. 소스 폴더에서 방법 A의 `git init`·`git add`·`git commit`까지 한 뒤, 저장소 주소를 연결해 올립니다.

```bash
git remote add origin https://github.com/newjeanshani/YenMate.git
```

```bash
git push -u origin main
```

> 무료 계정에서 GitHub Pages를 쓰려면 저장소가 공개(Public)여야 합니다.
> 올리기 전에 `git status`로 `build/`, `dist/`, 설치 파일(APK), `.env`, 키 파일이 목록에 없는지 확인합니다(`.gitignore`가 막아 둠).

## 2. GitHub Pages 켜기(처음 한 번)

1. 저장소 **Settings** → 왼쪽 **Pages**
2. **Build and deployment** → **Source**를 **GitHub Actions**로 바꿉니다.

`gh`로 할 때는 다음 한 줄입니다.

```bash
gh api -X POST repos/newjeanshani/YenMate/pages -f build_type=workflow
```

### 공유 경로 넣기(처음 한 번)

공유 경로는 영어 소문자와 숫자 16~64자입니다. 아래처럼 무작위로 만들어 Actions 비밀값으로 넣습니다. 값이 없거나 형식이 틀리면 `main` 배포가 웹 빌드 단계에서 멈춥니다(앱이 짐작하기 쉬운 주소에 올라가지 않게).

```bash
python3 -c "import secrets; print(secrets.token_hex(12))" > pages_app_dir.txt
```

```bash
gh secret set PAGES_APP_DIR --repo newjeanshani/YenMate < pages_app_dir.txt
```

웹 화면에서는 저장소 **Settings** → **Secrets and variables** → **Actions** → **New repository secret**에서 이름 `PAGES_APP_DIR`, 값에 만든 문자열을 넣습니다.

- 공유 링크는 `https://newjeanshani.github.io/YenMate/<만든 값>/`입니다(끝의 `/`까지).
- GitHub에 넣은 비밀값은 다시 볼 수 없습니다. 링크는 비밀번호 관리자처럼 안전한 곳에 따로 적어 두고, `pages_app_dir.txt`는 지웁니다(`.gitignore`가 이 이름을 막아 두었지만 저장소 폴더에 두지 않는 편이 안전합니다).

Pages를 켜기 전에 push했다면 첫 실행은 "Pages 경로 확인" 단계에서 실패합니다. 켠 뒤 **Actions** 탭 → 실패한 실행 → **Re-run all jobs**를 누르거나, 아래 명령으로 다시 돌립니다.

```bash
gh workflow run web.yml --ref main
```

## 3. 배포 확인

1. **Actions** 탭에서 "Web (GitHub Pages)" 실행이 초록색으로 끝났는지 봅니다. 검사·테스트·빌드에 몇 분 걸립니다.
2. 실행 화면의 `deploy` 작업에 나온 주소(<https://newjeanshani.github.io/YenMate/>)는 안내 화면입니다. 앱은 공유 링크(`…/YenMate/<공유 경로>/`)로 엽니다. 첫 배포 직후에는 몇 분 동안 404가 보일 수 있습니다.
3. 휴대폰에서 공유 링크를 열어 시작 화면이 뜨는지, 홈 화면에 추가되는지 봅니다([INSTALL.md](INSTALL.md)).
4. 실행 화면 아래 **Artifacts**에 `github-pages`가 남아 있지 않은지 봅니다(배포 작업이 지움).

`gh`로 볼 때:

```bash
gh run list --workflow web.yml --limit 3
```

```bash
gh run watch --exit-status
```

## 4. 고친 판 올리기

1. 코드를 고치고 로컬에서 확인합니다.

```bash
dart format -l 120 lib test tool
```

```bash
flutter analyze
```

```bash
flutter test
```

2. `main`에 commit·push하면 자동으로 다시 배포됩니다. 공유 링크는 그대로입니다. 풀 리퀘스트를 열면 검사·테스트·빌드까지만 하고 배포하지 않습니다(공유 경로 대신 무작위 값으로 빌드). 문서만 고쳤으면 커밋 메시지에 `[skip ci]`를 넣어 다시 배포하지 않게 합니다. 앱을 바꾸지 않아도 다시 배포하면 빌드마다 버전 값이 달라져, 쓰는 사람에게 "새 버전이 준비됐어요"가 한 번 뜹니다.
3. 이미 쓰고 있는 사람은 앱으로 돌아올 때(10분에 한 번) 또는 열어 둔 동안(1시간마다) 새 버전을 확인하고, 화면 맨 위의 "새 버전이 준비됐어요" → **지금 적용**으로 바꿉니다. 기록은 그대로 남습니다.
4. 사용자에게 보이는 변경이면 `pubspec.yaml`의 `version`을 올리고 [CHANGELOG.md](../CHANGELOG.md)에 적습니다.

## 5. 공유 링크 바꾸기(링크가 퍼졌을 때)

1. 2장의 두 명령으로 새 값을 만들어 `PAGES_APP_DIR`을 덮어씁니다.
2. 다시 배포합니다.

```bash
gh workflow run web.yml --ref main
```

3. 새 링크를 쓸 사람에게만 알립니다. 예전 링크는 404가 됩니다.

- 같은 브라우저(탭)에서는 주소의 사이트(`newjeanshani.github.io`)가 같아서 새 링크에서도 기록이 그대로 보입니다. iPhone 홈 화면 앱은 앱마다 저장소가 따로라서, 예전 앱에서 백업 파일을 만들고 새 링크로 추가한 앱에서 복원합니다.
- 예전 링크를 이미 열어 본 브라우저에는 저장된 옛 앱이 남아 한동안 열릴 수 있습니다(새 버전은 받지 못함). 처음 오는 사람은 예전 링크로 들어올 수 없습니다.

## 6. 되돌리기

- **문제 있는 커밋을 되돌려 다시 배포:** `git revert <커밋>` 후 `main`에 push합니다. 새 커밋으로 이전 상태가 배포됩니다.
- **예전 배포를 다시 실행:** Actions에서 예전에 성공한 실행 → **Re-run all jobs**. 그 실행의 커밋으로 다시 빌드해 배포합니다. 빌드 묶음은 배포 뒤 지워지므로 배포 작업만 다시 돌리는 **Re-run failed jobs**는 실패합니다.
- 공유 링크 구조를 들이기 전(2026년 12월 14일)의 커밋을 다시 배포하면 앱이 저장소 주소 맨 위에 다시 공개되니 주의합니다.
- **주의:** 사용자 기록의 DB 구조(코드 기준 지금 v6)를 올린 버전은 되돌리지 않습니다. 옛 버전은 새 구조의 DB를 열지 못할 수 있습니다. 1.0.0~1.2.0은 모두 v5이고, 잔액 미입력 구분(아직 배포 전)부터 v6입니다. v6을 배포한 뒤에는 1.2.0 이하 커밋을 다시 배포하지 않습니다. 이미 v6으로 올라간 브라우저 기록을 열지 못할 수 있습니다.

## 7. 다른 호스팅에 올리기

GitHub Pages를 쓸 수 없을 때는 Cloudflare Pages, Vercel, Netlify 같은 정적 호스팅에 올릴 수 있습니다. 이 저장소에서는 GitHub Pages만 실제로 배포해 봤고, 아래는 따라야 할 조건입니다.

1. 사이트 맨 위(`/`)에 올릴 빌드를 만듭니다. 결과는 `build/web`입니다.

```bash
tool/build_web.sh
```

2. `build/web` 폴더를 통째로 올립니다(Netlify는 끌어다 놓기, Cloudflare Pages는 Direct Upload, Vercel은 정적 폴더 배포). Flutter가 그 서비스의 빌드 서버에 없으므로, 빌드는 로컬이나 GitHub Actions에서 하고 결과 폴더만 올리는 편이 간단합니다.
3. 서버 설정 조건:
   - **HTTPS**: 서비스 워커는 HTTPS(또는 localhost)에서만 동작합니다.
   - **COOP/COEP 헤더를 넣지 않습니다**(`Cross-Origin-Opener-Policy`, `Cross-Origin-Embedder-Policy`). 넣으면 브라우저에 따라 저장소를 여는 데 30초가 걸립니다.
   - `sw.js`는 길게 캐시하지 않게 합니다(`Cache-Control: no-cache` 권장). 페이지 스크립트가 `updateViaCache: 'none'`으로 등록하므로 대부분의 브라우저는 그대로 둬도 새 버전을 알아챕니다.
   - `.wasm` 파일은 `application/wasm`으로 보냅니다(주요 호스팅은 기본값).
   - 앱 안의 화면 이동은 주소의 `#` 뒤만 바꾸므로 "모든 주소를 index.html로" 같은 다시 쓰기 규칙은 필요 없습니다.
4. 공유 경로 구조는 GitHub Pages용입니다. 다른 호스팅에서도 같은 효과를 내려면 `tool/assemble_pages.py`로 만든 `build/pages`를 올리거나, 그 서비스의 접근 제어(비밀번호·로그인)를 씁니다.
5. **주소가 바뀌면 기록이 옮겨지지 않습니다.** 브라우저 저장소는 사이트 주소마다 따로라서, `github.io`에서 쓰던 사람은 예전 주소에서 백업 파일을 만들어 새 주소에서 복원해야 합니다. 주소를 옮기기 전에 사용자에게 알립니다.

## 8. GitHub Pages 사용 조건(2026년 12월 GitHub 문서 기준)

- 무료 플랜은 공개 저장소에서만 Pages를 쓸 수 있습니다. 공개 저장소를 비공개로 바꾸면 게시된 사이트가 자동으로 내려갑니다. 비공개 저장소의 Pages는 GitHub Pro·Team 등 유료 플랜이 필요하고, 그래도 사이트 자체는 주소를 아는 누구나 열 수 있습니다. 방문자를 제한하는 비공개 사이트는 GitHub Enterprise Cloud 조직에서만 됩니다.
- 게시하는 사이트는 1GB 이하, 저장소는 1GB 이하 권장. YenMate 웹 빌드는 약 28MB입니다.
- 한 달 대역폭은 100GB가 기준(soft limit)입니다. 처음 방문에 약 16~18MB를 받으므로 대략 한 달에 신규 방문 수천 명 수준입니다.
- 배포는 10분 안에 끝나야 합니다.
- 온라인 사업·상거래·상업용 SaaS를 위한 무료 호스팅이 아니고, 비밀번호·카드 번호 같은 민감한 거래에 쓰지 말라고 안내합니다. YenMate는 비상업 개인 프로젝트이고 서버로 개인 정보를 보내지 않습니다.
- GitHub는 방문자 IP 주소를 기록합니다([PRIVACY.md](PRIVACY.md)).
- 같은 계정의 프로젝트 사이트들은 `https://newjeanshani.github.io` 주소를 함께 씁니다. 브라우저 저장소가 주소 단위라서, 이 계정에 다른 Pages 사이트를 올리면 그 사이트의 스크립트도 YenMate 기록에 접근할 수 있습니다. 다른 사이트를 함께 둘 계획이면 YenMate를 자체 도메인으로 옮기는 것을 검토합니다.

## 9. 문제 해결

| 증상 | 원인과 해결 |
| --- | --- |
| Actions의 "패키지 받기" 실패 | `pubspec.lock`이 `pubspec.yaml`과 맞지 않음. 로컬에서 `flutter pub get` 후 `pubspec.lock`을 함께 commit |
| "코드 형식" 실패 | `dart format -l 120 lib test tool`로 고친 뒤 commit |
| "Pages 경로 확인" 실패 | Pages가 꺼져 있거나 Source가 GitHub Actions가 아님. 2장대로 켠 뒤 다시 실행 |
| 배포 단계에서 환경 보호 규칙 오류 | Settings → Environments → `github-pages`의 배포 허용 브랜치에 `main`이 있는지 확인 |
| 웹 빌드 단계에서 "공유 경로는 영어 소문자·숫자 16~64자여야 합니다" | `PAGES_APP_DIR` 비밀값이 없거나 형식이 틀림. 2장대로 넣고 다시 실행 |
| 저장소 주소(`…/YenMate/`)를 열면 안내 화면만 나옴 | 정상입니다. 앱은 공유 링크(`…/YenMate/<공유 경로>/`)로 엽니다 |
| 공유 링크가 404 | 첫 배포 직후 몇 분 기다림. 공유 경로의 글자(소문자)와 끝의 `/` 확인. 공유 경로를 바꿨다면 새 링크인지 확인 |
| 예전 배포를 다시 돌렸더니 실패 | 배포 작업만 다시 돌리면 지워진 빌드 묶음을 찾지 못함. **Re-run all jobs**로 다시 실행 |
| 새 버전이 안 보임 | 앱으로 다시 돌아오거나(10분에 한 번 확인) 앱을 모두 닫았다 다시 엶. 그래도 안 되면 브라우저에서 새로 고침 |
| 흰 화면이 30초쯤 이어짐 | 서버가 COOP/COEP 헤더를 보내는지 확인(7장) |
| 웹에서 백업 파일을 골라도 "파일을 열지 못했어요" | CSP `connect-src`에 `blob:`이 빠졌는지 확인. 웹의 파일 고르기는 고른 파일을 `blob:` 주소로 읽습니다(1.1.0 개발 중 실제로 겪은 문제, `test/web/web_files_test.dart`가 막음) |
| "이 브라우저에서는 기록이 저장되지 않아요" | 비공개(시크릿) 창이거나 브라우저가 사이트 저장소를 막음. 일반 창에서 열기 |
