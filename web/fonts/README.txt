YenMate 웹판 글꼴

Flutter 웹 엔진(3.50.2)이 Google 서버에 요청하던 Noto 글꼴을 같은 경로로 이 폴더에 넣었다.
web/flutter_bootstrap.js가 fontFallbackBaseUrl을 "fonts/"로 바꿔서, 글꼴 요청이 앱과 같은 곳으로만 간다.

- notosanskr, notosansjp: 한글·일본어 전체 글꼴. 앱이 시작할 때 lib/ui/web_fonts.dart가 등록한다.
- notocoloremoji(10조각), notosans, notosanssymbols, notosansmath: 엔진이 이모지·기호를 그릴 때 받아 간다.

출처: https://fonts.gstatic.com/s/<이 폴더 아래 경로> (Google Fonts)
허가: SIL Open Font License 1.1. 글꼴별 허가문은 LICENSES/에 있다(github.com/google/fonts의 ofl/<글꼴>/OFL.txt).

Flutter를 올리면 엔진이 요청하는 경로가 바뀔 수 있다. test/web_fonts_test.dart가 이 폴더의 파일이
지금 엔진의 목록(font_fallback_data.dart)에 있는지 확인한다. 실패하면 새 경로의 파일을 같은 출처에서 받는다.
