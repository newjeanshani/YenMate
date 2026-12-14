#!/usr/bin/env bash
# YenMate 웹판(PWA) 빌드. 로컬과 GitHub Actions가 같은 순서로 만든다.
#
#   tool/build_web.sh              사이트 맨 위(/)에 올릴 빌드(Cloudflare Pages, Vercel, 자체 도메인)
#   tool/build_web.sh /YenMate/    https://<사용자>.github.io/YenMate/ 에 올릴 빌드
#
# 결과는 build/web. 그대로 정적 호스팅에 올리면 된다(서버 코드·API 키 없음).
set -euo pipefail
cd "$(dirname "$0")/.."

base_href="${1:-/}"
case "$base_href" in
  /*/ | /) ;;
  *) echo "base href는 /로 시작하고 끝나야 합니다: $base_href" >&2; exit 64 ;;
esac

# --no-web-resources-cdn: 그래픽 엔진(CanvasKit)을 Google CDN이 아니라 앱과 같은 곳에서 받는다
# (오프라인에서도 열리고, CSP를 같은 사이트로만 좁힐 수 있다).
flutter build web --release --no-web-resources-cdn --base-href "$base_href"
python3 tool/web_postbuild.py build/web
