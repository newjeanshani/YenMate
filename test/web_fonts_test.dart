// 웹판 글꼴: 화면 언어별 순서, 앱과 같은 곳에서 받기, 지금 Flutter 엔진이 찾는 경로와 같은지.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yenmate/i18n/i18n.dart';
import 'package:yenmate/ui/web_fonts.dart';

/// 설치된 Flutter SDK의 웹 엔진 대체 글꼴 목록(소스). 못 찾으면 null.
String? engineFallbackData() {
  final roots = [
    Platform.environment['FLUTTER_ROOT'],
    // flutter_tester: <SDK>/bin/cache/artifacts/engine/<플랫폼>/flutter_tester
    File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path,
  ];
  for (final root in roots.whereType<String>()) {
    final file = File('$root/engine/src/flutter/lib/web_ui/lib/src/engine/font_fallback_data.dart');
    if (file.existsSync()) return file.readAsStringSync();
  }
  return null;
}

void main() {
  test('글꼴 순서: 한국어·영어 화면은 한글 글꼴 먼저, 일본어 화면은 일본어 글꼴 먼저, 휴대폰 앱은 기기 글꼴', () {
    final ko = appFontsFor(Lang.ko, web: true);
    expect(ko.family, 'Noto Sans KR');
    expect(ko.fallback, ['Noto Sans JP']);
    final en = appFontsFor(Lang.en, web: true);
    expect(en.family, 'Noto Sans KR');
    expect(en.fallback, ['Noto Sans JP']);
    final ja = appFontsFor(Lang.ja, web: true);
    expect(ja.family, 'Noto Sans JP');
    expect(ja.fallback, ['Noto Sans KR']);
    final phone = appFontsFor(Lang.ja, web: false);
    expect((phone.family, phone.fallback), (null, null));
  });

  test('시작할 때 두 글꼴을 앱이 있는 곳에서 받아 등록하고, 받지 못한 글꼴은 건너뛴다', () async {
    final requested = <String>[];
    final registered = <String, int>{};
    final client = MockClient((request) async {
      requested.add(request.url.toString());
      return request.url.path.contains('notosansjp') ? http.Response('', 404) : http.Response.bytes([1, 2, 3], 200);
    });
    await loadWebFonts(
      client: client,
      base: Uri.parse('https://yenmate.example/app/#/'),
      register: (bytes, family) async => registered[family] = bytes.length,
    );
    expect(
      requested,
      unorderedEquals([
        'https://yenmate.example/app/fonts/notosanskr/v39/PbyxFmXiEBPT4ITbgNA5Cgms3VYcOA-vvnIzzuoyeLHq8H4hfeE.woff2',
        'https://yenmate.example/app/fonts/notosansjp/v56/-F6jfjtqLzI2JPCgQBnw7HFyzSD-AsregP8VFBEj757Y0rw-oME.woff2',
      ]),
    );
    expect(registered, {'Noto Sans KR': 3});
  });

  test('첫 화면 전에는 한국어 글꼴만 기다리고, 브라우저 언어가 일본어면 일본어 글꼴도 기다린다', () async {
    expect(webFontsBeforeFirstFrame('ko'), ['Noto Sans KR']);
    expect(webFontsBeforeFirstFrame('en'), ['Noto Sans KR']);
    expect(webFontsBeforeFirstFrame('ja'), ['Noto Sans KR', 'Noto Sans JP']);

    final requested = <String>[];
    final client = MockClient((request) async {
      requested.add(request.url.pathSegments[1]);
      return http.Response.bytes([1], 200);
    });
    final registered = <String>[];
    await loadWebFonts(
      families: ['Noto Sans KR'],
      client: client,
      base: Uri.parse('https://yenmate.example/'),
      register: (_, family) async => registered.add(family),
    );
    expect(requested, ['notosanskr']);
    expect(registered, ['Noto Sans KR']);
  });

  test('네트워크 오류가 나도 앱 시작을 막지 않는다', () async {
    final client = MockClient((_) async => throw http.ClientException('offline'));
    var calls = 0;
    await loadWebFonts(client: client, base: Uri.parse('http://localhost/'), register: (_, _) async => calls++);
    expect(calls, 0);
  });

  test('web/fonts의 글꼴 15개는 모두 woff2이고, 지금 Flutter 엔진이 찾는 경로와 같다', () {
    for (final path in webFontFiles.values) {
      expect(File('web/$path').existsSync(), isTrue, reason: path);
    }
    final files = Directory('web/fonts')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.woff2'))
        .toList();
    expect(files, hasLength(15));
    for (final file in files) {
      expect(file.openSync().readSync(4), 'wOF2'.codeUnits, reason: file.path);
    }
    final engine = engineFallbackData();
    if (engine == null) {
      markTestSkipped('Flutter SDK의 엔진 소스를 찾지 못해 경로 대조는 건너뜀');
      return;
    }
    for (final file in files) {
      final relative = file.path.substring('web/fonts/'.length);
      expect(engine, contains("'$relative'"), reason: '엔진 목록에 없는 경로(Flutter를 올렸다면 새 파일을 받아야 함): $relative');
    }
  });

  test('index.html은 앱을 받는 동안 도는 표시를 보이고, 첫 화면이 그려지면 pwa.js가 지운다', () {
    final html = File('web/index.html').readAsStringSync();
    expect(html, contains('<div id="yenmate-loading"'));
    expect(
      html.indexOf('id="yenmate-loading"'),
      lessThan(html.indexOf('<script src="flutter_bootstrap.js"')),
      reason: '앱 스크립트보다 먼저 보여야 한다',
    );
    // CSP가 인라인 스크립트를 막으므로, 지우는 코드는 index.html이 Flutter보다 먼저 부르는 pwa.js에 있다.
    expect(html.indexOf('<script src="pwa.js"'), lessThan(html.indexOf('<script src="flutter_bootstrap.js"')));
    final pwa = File('web/pwa.js').readAsStringSync();
    expect(pwa, matches(RegExp(r"addEventListener\(\s*'flutter-first-frame'")));
    expect(pwa, contains("getElementById('yenmate-loading')"));
    expect(pwa, contains('.remove()'));
  });

  test('부트스트랩은 글꼴을 같은 곳(fonts/)에서 받게 하고, 글꼴마다 허가문(OFL 1.1)이 있다', () {
    expect(File('web/flutter_bootstrap.js').readAsStringSync(), contains('fontFallbackBaseUrl: "fonts/"'));
    final families = Directory('web/fonts')
        .listSync()
        .whereType<Directory>()
        .map((d) => d.uri.pathSegments.reversed.skip(1).first)
        .where((name) => name != 'LICENSES')
        .toSet();
    expect(families, {'notosanskr', 'notosansjp', 'notocoloremoji', 'notosans', 'notosanssymbols', 'notosansmath'});
    for (final family in families) {
      expect(
        File('web/fonts/LICENSES/$family-OFL.txt').readAsStringSync(),
        contains('SIL Open Font License, Version 1.1'),
        reason: family,
      );
    }
  });

  test('웹판 글꼴 허가문 파일이 web/ 아래에 모두 있다', () {
    for (final MapEntry(key: family, value: path) in webFontLicenseFiles.entries) {
      final file = File('web/$path');
      expect(file.existsSync(), isTrue, reason: '$family: ${file.path}');
      expect(file.readAsStringSync(), contains('SIL OPEN FONT LICENSE'), reason: family);
    }
  });

  test('라이선스 화면용 글꼴 허가문은 앱이 있는 곳에서 받고, 받지 못한 파일은 건너뛴다', () async {
    final requested = <String>[];
    final client = MockClient((request) async {
      requested.add(request.url.toString());
      if (request.url.path.endsWith('notosansmath-OFL.txt')) return http.Response('', 404);
      if (request.url.path.endsWith('notocoloremoji-OFL.txt')) throw http.ClientException('offline');
      return http.Response.bytes(utf8.encode('Copyright 2022 The Noto Project Authors\nSIL OPEN FONT LICENSE'), 200);
    });
    final entries = await webFontLicenses(client: client, base: Uri.parse('https://yenmate.example/app/#/')).toList();
    expect(requested, [for (final path in webFontLicenseFiles.values) 'https://yenmate.example/app/$path']);
    expect(entries.map((e) => e.packages.single), ['Noto Sans KR', 'Noto Sans JP', 'Noto Sans', 'Noto Sans Symbols']);
    expect(entries.first.paragraphs.map((p) => p.text).join('\n'), contains('SIL OPEN FONT LICENSE'));
  });
}
