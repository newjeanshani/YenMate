#!/usr/bin/env python3
"""웹판(PWA) 빌드 뒷정리. `flutter build web` 다음에 부른다(tool/build_web.sh).

1. 이 앱이 쓰지 않는 엔진 파일을 지운다(skwasm·wimp·webparagraph 변형, 디버그 기호, 소스 맵,
   Flutter의 옛 서비스 워커).
2. 서비스 워커(sw.js)에 앱 파일 목록과 SHA-256을 넣는다. 파일이 하나라도 바뀌면 버전이 바뀌어,
   설치된 앱이 새 버전을 받아 두고 화면에 알린다.
3. 사이트 맨 위에 바로 올릴 때 쓰는 404.html(앱 첫 화면으로 보냄)과 .nojekyll을 만든다.
   GitHub Pages에는 tool/assemble_pages.py가 이 둘을 빼고, pages_root/의 파일을 사이트 맨 위에 둔다.

환경 변수 YENMATE_HIDE_BASE=1이면 base href를 출력하지 않는다(공유 경로를 로그에 남기지 않게).
표준 라이브러리만 쓴다(macOS·Linux의 python3 3.8 이상).
"""

from __future__ import annotations

import argparse
import hashlib
import html
import json
import os
import re
import shutil
import sys
from pathlib import Path

# 이 앱은 CanvasKit(dart2js)으로만 빌드한다. 아래는 --wasm 빌드나 실험용 설정에서만 쓰는 파일이다.
# (flutter.js는 webparagraph를 preferWebParagraph를 켰을 때만, skwasm·wimp는 wasm 빌드에서만 고른다.)
PRUNE_GLOBS = [
    "canvaskit/skwasm*",
    "canvaskit/wimp*",
    "canvaskit/*.symbols",
    "canvaskit/*/*.symbols",
    "flutter.js.map",
    ".last_build_id",
    # Flutter가 함께 내보내는 옛 서비스 워커(스스로 등록을 지우는 파일). 이 앱은 sw.js를 쓴다.
    "flutter_service_worker.js",
]
PRUNE_DIRS = ["canvaskit/webparagraph"]

# 목록에 넣지 않는 파일: 서비스 워커 자신과 GitHub Pages 설정 파일.
EXCLUDE = {"sw.js", "404.html", ".nojekyll"}

# 처음 설치할 때 받지 않고, 이 브라우저가 실제로 쓸 때 저장하는 파일.
# - canvaskit/: 브라우저마다 둘 중 하나(크롬 계열은 chromium/, 사파리·파이어폭스는 기본)만 쓴다.
# - 대체 글꼴(이모지·수학·기호·라틴): 그 글자가 화면에 나올 때만 받는다.
# - NOTICES: 오픈소스 라이선스 화면을 열 때만 읽는다.
LAZY_PREFIXES = (
    "canvaskit/",
    "fonts/notocoloremoji/",
    "fonts/notosansmath/",
    "fonts/notosanssymbols/",
    "fonts/notosans/",
    "fonts/LICENSES/",
)
LAZY_FILES = {"assets/NOTICES", "fonts/README.txt", "version.json"}

# 첫 화면에 꼭 있어야 하는 파일. 하나라도 없으면 빌드가 잘못된 것이다.
REQUIRED = [
    "index.html",
    "flutter_bootstrap.js",
    "flutter.js",
    "main.dart.js",
    "manifest.json",
    "pwa.js",
    "sw.js",
    "sqlite3.wasm",
    "drift_worker.js",
    "canvaskit/canvaskit.wasm",
    "canvaskit/chromium/canvaskit.wasm",
]

BUILD_TOKEN = "/*__YENMATE_BUILD__*/ null"


def prune(root: Path) -> list[str]:
    removed = []
    for pattern in PRUNE_GLOBS:
        for path in sorted(root.glob(pattern)):
            if path.is_file():
                removed.append(path.relative_to(root).as_posix())
                path.unlink()
    for name in PRUNE_DIRS:
        path = root / name
        if path.is_dir():
            removed.append(name + "/")
            shutil.rmtree(path)
    return removed


def sha256_of(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def is_lazy(path: str) -> bool:
    return path in LAZY_FILES or path.startswith(LAZY_PREFIXES)


def collect(root: Path) -> list[dict]:
    files = []
    for path in sorted(p for p in root.rglob("*") if p.is_file()):
        rel = path.relative_to(root).as_posix()
        if rel in EXCLUDE or path.name == ".DS_Store":
            continue
        files.append({"path": rel, "sha256": sha256_of(path), "size": path.stat().st_size, "core": not is_lazy(rel)})
    return files


def base_href(root: Path) -> str:
    match = re.search(r'<base href="([^"]*)"', (root / "index.html").read_text(encoding="utf-8"))
    if not match or not match.group(1).startswith("/") or not match.group(1).endswith("/"):
        sys.exit("index.html의 <base href>가 '/'로 시작하고 끝나야 합니다(flutter build web --base-href).")
    return match.group(1)


def write_service_worker(root: Path, files: list[dict]) -> str:
    listing = "".join(f"{f['path']}\0{f['sha256']}\n" for f in files)
    version = hashlib.sha256(listing.encode("utf-8")).hexdigest()[:16]
    build = {"version": version, "files": files}
    sw = root / "sw.js"
    source = sw.read_text(encoding="utf-8")
    if source.count(BUILD_TOKEN) != 1:
        sys.exit(f"sw.js에 {BUILD_TOKEN!r} 자리가 한 번 있어야 합니다(이미 채운 빌드에 다시 돌렸나요?).")
    sw.write_text(source.replace(BUILD_TOKEN, json.dumps(build, separators=(",", ":"))), encoding="utf-8")
    return version


def write_pages_files(root: Path, base: str) -> None:
    href = html.escape(base, quote=True)
    (root / "404.html").write_text(
        f"""<!DOCTYPE html>
<html lang="ko">
<head>
  <meta charset="utf-8">
  <meta name="robots" content="noindex">
  <meta http-equiv="refresh" content="0; url={href}">
  <title>YenMate</title>
</head>
<body>
  <p>없는 주소예요. <a href="{href}">YenMate 첫 화면으로 가기</a></p>
</body>
</html>
""",
        encoding="utf-8",
    )
    # GitHub Pages가 Jekyll로 다시 빌드하지 않게 한다(브랜치에서 바로 올릴 때만 필요, Actions 배포는 무관).
    (root / ".nojekyll").write_text("", encoding="utf-8")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("build_dir", nargs="?", default="build/web", help="flutter build web 결과 폴더")
    root = Path(parser.parse_args().build_dir)

    missing = [name for name in REQUIRED if not (root / name).is_file()]
    if missing:
        sys.exit(f"{root}에 없는 파일: {', '.join(missing)}")
    json.loads((root / "manifest.json").read_text(encoding="utf-8"))  # 깨진 매니페스트면 여기서 멈춘다.

    removed = prune(root)
    base = base_href(root)
    files = collect(root)
    version = write_service_worker(root, files)
    write_pages_files(root, base)

    core = sum(f["size"] for f in files if f["core"])
    lazy = sum(f["size"] for f in files if not f["core"])
    print(f"지운 파일: {', '.join(removed) if removed else '없음'}")
    hidden = os.environ.get("YENMATE_HIDE_BASE") == "1"
    print(f"base href: {'(공유 경로가 들어 있어 출력하지 않음)' if hidden else base}")
    print(f"서비스 워커 버전: {version}")
    print(f"파일 {len(files)}개: 설치 때 받는 것 {core / 1e6:.1f}MB, 쓸 때 받는 것 {lazy / 1e6:.1f}MB")


if __name__ == "__main__":
    main()
