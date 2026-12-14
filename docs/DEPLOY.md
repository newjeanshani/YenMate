# GitHub 업로드와 웹 배포 안내

YenMate 소스를 GitHub에 올리고, 웹판(PWA)을 GitHub Pages로 배포·갱신·되돌리는 방법입니다.

| 항목 | 값 |
| --- | --- |
| 저장소 | <https://github.com/newjeanshani/YenMate> (공개) |
| 웹앱 주소 | <https://newjeanshani.github.io/YenMate/> |
| 배포 방식 | `main` 브랜치에 push → GitHub Actions(`.github/workflows/web.yml`) → GitHub Pages |
| 필요한 비밀값 | 없음(환율 API는 키가 필요 없음) |

다른 계정이나 다른 저장소 이름으로 올릴 때는 아래의 `newjeanshani`와 `YenMate`를 바꿔 읽으면 됩니다. 워크플로는 저장소 이름에 맞는 경로(`/<저장소>/`)를 스스로 알아내므로 고칠 곳이 없습니다.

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

Pages를 켜기 전에 push했다면 첫 실행은 "Pages 경로 확인" 단계에서 실패합니다. 켠 뒤 **Actions** 탭 → 실패한 실행 → **Re-run all jobs**를 누르거나, 아래 명령으로 다시 돌립니다.

```bash
gh workflow run web.yml --ref main
```

## 3. 배포 확인

1. **Actions** 탭에서 "Web (GitHub Pages)" 실행이 초록색으로 끝났는지 봅니다. 검사·테스트·빌드에 몇 분 걸립니다.
2. 실행 화면의 `deploy` 작업에 나온 주소(<https://newjeanshani.github.io/YenMate/>)를 엽니다. 첫 배포 직후에는 몇 분 동안 404가 보일 수 있습니다.
3. 휴대폰에서 열어 시작 화면이 뜨는지, 홈 화면에 추가되는지 봅니다([INSTALL.md](INSTALL.md)).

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

2. `main`에 commit·push하면 자동으로 다시 배포됩니다. 풀 리퀘스트를 열면 검사·테스트·빌드까지만 하고 배포하지 않습니다.
3. 이미 쓰고 있는 사람은 앱으로 돌아올 때(10분에 한 번) 또는 열어 둔 동안(1시간마다) 새 버전을 확인하고, 화면 맨 위의 "새 버전이 준비됐어요" → **지금 적용**으로 바꿉니다. 기록은 그대로 남습니다.
4. 사용자에게 보이는 변경이면 `pubspec.yaml`의 `version`을 올리고 [CHANGELOG.md](../CHANGELOG.md)에 적습니다.

## 5. 되돌리기

- **문제 있는 커밋을 되돌려 다시 배포:** `git revert <커밋>` 후 `main`에 push합니다. 새 커밋으로 이전 상태가 배포됩니다.
- **예전 배포를 다시 실행:** Actions에서 예전에 성공한 실행 → **Re-run all jobs**. 그 실행의 커밋으로 다시 빌드해 배포합니다.
- **주의:** 사용자 기록의 DB 구조(지금 v5)를 올린 버전은 되돌리지 않습니다. 옛 버전은 새 구조의 DB를 열지 못할 수 있습니다. 1.0.0~1.1.0은 모두 v5입니다.

## 6. 다른 호스팅에 올리기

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
4. **주소가 바뀌면 기록이 옮겨지지 않습니다.** 브라우저 저장소는 사이트 주소마다 따로라서, `github.io`에서 쓰던 사람은 예전 주소에서 백업 파일을 만들어 새 주소에서 복원해야 합니다. 주소를 옮기기 전에 사용자에게 알립니다.

## 7. GitHub Pages 사용 조건(2026년 12월 GitHub 문서 기준)

- 게시하는 사이트는 1GB 이하, 저장소는 1GB 이하 권장. YenMate 웹 빌드는 약 28MB입니다.
- 한 달 대역폭은 100GB가 기준(soft limit)입니다. 처음 방문에 약 16~18MB를 받으므로 대략 한 달에 신규 방문 수천 명 수준입니다.
- 배포는 10분 안에 끝나야 합니다.
- 온라인 사업·상거래·상업용 SaaS를 위한 무료 호스팅이 아니고, 비밀번호·카드 번호 같은 민감한 거래에 쓰지 말라고 안내합니다. YenMate는 비상업 개인 프로젝트이고 서버로 개인 정보를 보내지 않습니다.
- GitHub는 방문자 IP 주소를 기록합니다([PRIVACY.md](PRIVACY.md)).
- 같은 계정의 프로젝트 사이트들은 `https://newjeanshani.github.io` 주소를 함께 씁니다. 브라우저 저장소가 주소 단위라서, 이 계정에 다른 Pages 사이트를 올리면 그 사이트의 스크립트도 YenMate 기록에 접근할 수 있습니다. 다른 사이트를 함께 둘 계획이면 YenMate를 자체 도메인으로 옮기는 것을 검토합니다.

## 8. 문제 해결

| 증상 | 원인과 해결 |
| --- | --- |
| Actions의 "패키지 받기" 실패 | `pubspec.lock`이 `pubspec.yaml`과 맞지 않음. 로컬에서 `flutter pub get` 후 `pubspec.lock`을 함께 commit |
| "코드 형식" 실패 | `dart format -l 120 lib test tool`로 고친 뒤 commit |
| "Pages 경로 확인" 실패 | Pages가 꺼져 있거나 Source가 GitHub Actions가 아님. 2장대로 켠 뒤 다시 실행 |
| 배포 단계에서 환경 보호 규칙 오류 | Settings → Environments → `github-pages`의 배포 허용 브랜치에 `main`이 있는지 확인 |
| 주소가 404 | 첫 배포 직후 몇 분 기다림. 주소 끝 `/YenMate/` 확인 |
| 새 버전이 안 보임 | 앱으로 다시 돌아오거나(10분에 한 번 확인) 앱을 모두 닫았다 다시 엶. 그래도 안 되면 브라우저에서 새로 고침 |
| 흰 화면이 30초쯤 이어짐 | 서버가 COOP/COEP 헤더를 보내는지 확인(6장) |
| 웹에서 백업 파일을 골라도 "파일을 열지 못했어요" | CSP `connect-src`에 `blob:`이 빠졌는지 확인. 웹의 파일 고르기는 고른 파일을 `blob:` 주소로 읽습니다(1.1.0 개발 중 실제로 겪은 문제, `test/web/web_files_test.dart`가 막음) |
| "이 브라우저에서는 기록이 저장되지 않아요" | 비공개(시크릿) 창이거나 브라우저가 사이트 저장소를 막음. 일반 창에서 열기 |
