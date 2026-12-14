{{flutter_js}}
{{flutter_build_config}}

// 글꼴(이모지·기호 포함)을 Google 서버가 아니라 이 앱과 같은 곳(fonts/)에서 받는다.
// Flutter의 옛 서비스 워커는 등록하지 않는다. 오프라인 실행과 새 버전 알림은 이 앱의 sw.js가 맡는다(pwa.js).
_flutter.loader.load({
  config: {
    fontFallbackBaseUrl: "fonts/",
  },
});
