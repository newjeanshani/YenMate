import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yenmate/data/frankfurter_client.dart';

/// web/ 아래 PWA 설정 파일이 서로, 그리고 앱 코드와 맞는지 확인한다(빌드 없이 읽기만).
void main() {
  final index = File('web/index.html').readAsStringSync();
  final sw = File('web/sw.js').readAsStringSync();
  final pwa = File('web/pwa.js').readAsStringSync();
  final manifest = jsonDecode(File('web/manifest.json').readAsStringSync()) as Map<String, Object?>;

  String csp() {
    final match = RegExp(r'http-equiv="Content-Security-Policy" content="([^"]+)"').firstMatch(index);
    expect(match, isNotNull, reason: 'index.html에 CSP가 있어야 한다');
    return match!.group(1)!;
  }

  Map<String, List<String>> directives() => {
    for (final part in csp().split(';').map((p) => p.trim()).where((p) => p.isNotEmpty))
      part.split(RegExp(r'\s+')).first: part.split(RegExp(r'\s+')).skip(1).toList(),
  };

  test('CSP: 바깥으로는 환율 API만 열고, 스크립트는 같은 사이트 것만 쓴다', () {
    final d = directives();
    final host = FrankfurterClient(MockClient((_) async => http.Response('', 404))).host;
    // blob:은 고른 백업 파일 읽기용이다. 웹의 파일 고르기(file_selector_web)는 고른 파일을 blob: 주소로 넘기고,
    // XFile.readAsBytes()가 그 주소를 XMLHttpRequest로 읽는다. 빠지면 웹에서 복원이 "파일을 열지 못했어요"로 끝난다.
    expect(d['connect-src'], ["'self'", 'blob:', 'https://$host']);
    expect(d['script-src'], ["'self'", "'wasm-unsafe-eval'"]);
    expect(d['script-src'], isNot(contains("'unsafe-inline'")));
    expect(d['script-src'], isNot(contains("'unsafe-eval'")));
    expect(d['object-src'], ["'none'"]);
    expect(d['base-uri'], ["'self'"]);
  });

  test('index.html: 인라인 스크립트가 없고, pwa.js를 Flutter보다 먼저 부른다', () {
    final scripts = RegExp(r'<script([^>]*)>').allMatches(index).map((m) => m.group(1)!).toList();
    expect(scripts, everyElement(contains('src=')));
    expect(index.indexOf('src="pwa.js"'), lessThan(index.indexOf('src="flutter_bootstrap.js"')));
    expect(index, contains('viewport-fit=cover'));
    expect(index, contains(r'<base href="$FLUTTER_BASE_HREF">'));
    expect(index, contains('rel="manifest" href="manifest.json"'));
    expect(index, contains('rel="apple-touch-icon"'));
  });

  test('manifest: 설치할 수 있는 앱의 필수 항목이 있고, 경로는 모두 상대 경로다', () {
    expect(manifest['name'], isNotEmpty);
    expect(manifest['short_name'], 'YenMate');
    expect(manifest['display'], 'standalone');
    for (final key in ['id', 'start_url', 'scope']) {
      expect(manifest[key], './', reason: '$key는 GitHub Pages 하위 경로에서도 맞도록 상대 경로');
    }
    final icons = (manifest['icons']! as List).cast<Map<String, Object?>>();
    for (final size in ['192x192', '512x512']) {
      expect(icons.where((i) => i['sizes'] == size && i['purpose'] == 'any'), hasLength(1));
      expect(icons.where((i) => i['sizes'] == size && i['purpose'] == 'maskable'), hasLength(1));
    }
    for (final icon in icons) {
      expect(File('web/${icon['src']}').existsSync(), isTrue, reason: '${icon['src']}');
    }
  });

  test('서비스 워커: 빌드 목록 자리가 한 번 있고, 다른 사이트 요청은 건드리지 않는다', () {
    expect('/*__YENMATE_BUILD__*/ null'.allMatches(sw), hasLength(1));
    expect(sw, contains("'SKIP_WAITING'"));
    expect(sw, contains("'CACHE_URLS'"));
    expect(sw, contains('url.origin !== SCOPE.origin'));
    expect(pwa, contains("register('sw.js'"));
    expect(pwa, contains("type: 'SKIP_WAITING'"));
    expect(pwa, contains("type: 'CACHE_URLS'"));
    expect(pwa, contains('window.yenmatePwa'));
  });

  test('빌드 뒷정리: 필수 파일 목록에 PWA 파일이 들어 있다', () {
    final postbuild = File('tool/web_postbuild.py').readAsStringSync();
    for (final name in ['index.html', 'pwa.js', 'sw.js', 'manifest.json', 'sqlite3.wasm', 'drift_worker.js']) {
      expect(postbuild, contains('"$name"'));
    }
    expect(postbuild, contains('/*__YENMATE_BUILD__*/ null'));
  });
}
