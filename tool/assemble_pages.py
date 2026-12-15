#!/usr/bin/env python3
"""GitHub Pages에 올릴 사이트 폴더를 만든다. 맨 위에는 안내 화면만 두고, 앱은 공유 링크 경로에만 둔다.

    python3 tool/assemble_pages.py --app-dir <공유 경로> --check-only
    python3 tool/assemble_pages.py build/web build/pages --app-dir <공유 경로>

결과 폴더(build/pages):
    index.html, 404.html, sw.js   pages_root/에서 그대로 복사한다(공유 경로를 적지 않은 파일).
    .nojekyll
    <공유 경로>/                    앱. tool/build_web.sh에 '/<저장소>/<공유 경로>/'를 줘서 만든 build/web.

공유 경로는 링크를 받은 사람만 앱을 열게 하려는 값이다. 저장소에는 적지 않고 GitHub Actions 비밀값
(PAGES_APP_DIR)으로만 넘긴다. 이 스크립트는 그 값을 출력하지 않고, 맨 위 파일에 그 값이 들어가지 않았는지
확인한다. 표준 라이브러리만 쓴다(python3 3.8 이상).
"""

from __future__ import annotations

import argparse
import re
import shutil
import sys
from pathlib import Path

ROOT_SOURCE = Path(__file__).resolve().parent.parent / "pages_root"
ROOT_FILES = ["index.html", "404.html", "sw.js"]
# 사이트 맨 위에서만 뜻이 있는 파일. 앱 폴더에는 넣지 않는다(build/web의 404.html에는 공유 경로가 들어 있다).
APP_SKIP = {"404.html", ".nojekyll"}
# 짐작하기 어렵게 16자 이상. 대소문자를 헷갈리지 않게 소문자와 숫자만 쓴다.
APP_DIR = re.compile(r"[a-z0-9]{16,64}")


def check_app_dir(name: str) -> None:
    if not APP_DIR.fullmatch(name):
        # 잘못된 값도 비밀값일 수 있으므로 내용은 출력하지 않는다.
        sys.exit(
            "공유 경로는 영어 소문자·숫자 16~64자여야 합니다. "
            "GitHub에서는 저장소 Settings → Secrets and variables → Actions의 PAGES_APP_DIR을 확인하세요."
        )


def assemble(build: Path, out: Path, app_dir: str) -> int:
    index = build / "index.html"
    if not index.is_file():
        sys.exit(f"{index}가 없습니다. 먼저 tool/build_web.sh로 빌드하세요.")
    base = re.search(r'<base href="([^"]*)"', index.read_text(encoding="utf-8"))
    if not base or not base.group(1).endswith(f"/{app_dir}/"):
        sys.exit("앱 빌드의 <base href>가 공유 경로로 끝나지 않습니다. tool/build_web.sh '/<저장소>/<공유 경로>/'로 다시 빌드하세요.")
    if out.resolve() == build.resolve() or build.resolve() in out.resolve().parents:
        sys.exit("결과 폴더는 빌드 폴더와 다른 곳이어야 합니다.")

    if out.exists():
        shutil.rmtree(out)
    out.mkdir(parents=True)
    for name in ROOT_FILES:
        shutil.copyfile(ROOT_SOURCE / name, out / name)
    # GitHub Pages가 Jekyll로 다시 빌드하지 않게 한다(브랜치에서 바로 올릴 때만 필요, Actions 배포는 무관).
    (out / ".nojekyll").write_text("", encoding="utf-8")

    top = build.resolve()
    shutil.copytree(
        build,
        out / app_dir,
        ignore=lambda folder, names: [n for n in names if Path(folder).resolve() == top and n in APP_SKIP],
    )

    # 맨 위 파일에 공유 경로가 들어가면 누구나 알 수 있으므로 멈춘다.
    needle = app_dir.encode("utf-8")
    for path in sorted(out.iterdir()):
        if path.is_file() and needle in path.read_bytes():
            sys.exit(f"{path.name}에 공유 경로가 들어 있습니다. 사이트 맨 위 파일에는 적으면 안 됩니다.")
    return sum(1 for path in (out / app_dir).rglob("*") if path.is_file())


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("build_dir", nargs="?", default="build/web", help="tool/build_web.sh 결과 폴더")
    parser.add_argument("out_dir", nargs="?", default="build/pages", help="GitHub Pages에 올릴 폴더(있으면 지우고 새로 만든다)")
    parser.add_argument("--app-dir", required=True, help="공유 경로. 영어 소문자·숫자 16~64자. 출력하지 않는다")
    parser.add_argument("--check-only", action="store_true", help="공유 경로 형식만 확인하고 끝낸다")
    args = parser.parse_args()

    check_app_dir(args.app_dir)
    if args.check_only:
        print("공유 경로 형식: 맞음")
        return
    count = assemble(Path(args.build_dir), Path(args.out_dir), args.app_dir)
    print(f"사이트 맨 위: {', '.join(ROOT_FILES)}, .nojekyll (공유 경로가 들어 있지 않음을 확인)")
    print(f"앱 파일 {count}개를 공유 경로 폴더에 넣음(경로는 출력하지 않음)")


if __name__ == "__main__":
    main()
