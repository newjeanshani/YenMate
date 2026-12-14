import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../i18n/i18n.dart';

/// 웹판 한글·일본어 글꼴. 휴대폰 앱은 기기 글꼴을 쓴다
/// (디자인 시안의 `-apple-system, BlinkMacSystemFont, "Noto Sans KR"` 순서와 같다).
const webKoreanFont = 'Noto Sans KR';
const webJapaneseFont = 'Noto Sans JP';

/// web/ 아래 경로. 엔진이 대체 글꼴로 받을 때와 같은 파일이다(web/fonts/README.txt).
const webFontFiles = {
  webKoreanFont: 'fonts/notosanskr/v39/PbyxFmXiEBPT4ITbgNA5Cgms3VYcOA-vvnIzzuoyeLHq8H4hfeE.woff2',
  webJapaneseFont: 'fonts/notosansjp/v56/-F6jfjtqLzI2JPCgQBnw7HFyzSD-AsregP8VFBEj757Y0rw-oME.woff2',
};

typedef AppFonts = ({String? family, List<String>? fallback});

/// 화면 테스트에서 웹판 글꼴 설정으로 띄워, 글꼴이 빠진 글자(웹에서 □로 깨짐)를 찾을 때 켠다.
@visibleForTesting
bool debugForceWebFonts = false;

/// 첫 화면 전에 기다릴 글꼴. 한국어 글꼴에 한글·가나·한자 대부분이 들어 있어 이것만 기다리고,
/// 일본어 글꼴(약 2.2MB)은 화면을 띄운 뒤 받는다. 브라우저 언어가 일본어면 일본어 글자 모양이
/// 처음부터 맞도록 둘 다 기다린다.
List<String> webFontsBeforeFirstFrame(String languageCode) =>
    languageCode == 'ja' ? const [webKoreanFont, webJapaneseFont] : const [webKoreanFont];

/// 화면 언어에 맞는 글꼴 순서. 일본어 화면은 일본어 글자 모양을 먼저 쓴다.
/// 휴대폰 앱([web]이 false)은 기기 글꼴을 쓰므로 둘 다 null.
AppFonts appFontsFor(Lang lang, {bool? web}) {
  if (!(web ?? (kIsWeb || debugForceWebFonts))) return (family: null, fallback: null);
  return lang == Lang.ja
      ? (family: webJapaneseFont, fallback: const [webKoreanFont])
      : (family: webKoreanFont, fallback: const [webJapaneseFont]);
}

typedef FontRegistrar = Future<void> Function(Uint8List bytes, String family);

Future<void> _register(Uint8List bytes, String family) => ui.loadFontFromList(bytes, fontFamily: family);

/// [families] 글꼴을 앱과 같은 곳(web/fonts)에서 받아 등록한다.
/// 하나를 못 받아도 앱은 뜬다. 그때는 엔진이 같은 폴더에서 대체 글꼴을 다시 찾는다.
Future<void> loadWebFonts({
  Iterable<String>? families,
  http.Client? client,
  FontRegistrar register = _register,
  Uri? base,
}) async {
  final http.Client c = client ?? http.Client();
  final root = base ?? Uri.base;
  try {
    await Future.wait([
      for (final family in families ?? webFontFiles.keys)
        _loadOne(c, root.resolve(webFontFiles[family]!), family, register),
    ]);
  } finally {
    if (client == null) c.close();
  }
}

Future<void> _loadOne(http.Client client, Uri url, String family, FontRegistrar register) async {
  try {
    final response = await client.get(url);
    if (response.statusCode != 200) {
      debugPrint('글꼴 $family을 받지 못했어요: HTTP ${response.statusCode}'); // i18n-ok: 개발자용 로그
      return;
    }
    await register(response.bodyBytes, family);
  } on Object catch (error) {
    debugPrint('글꼴 $family을 받지 못했어요: $error'); // i18n-ok: 개발자용 로그
  }
}

/// 웹판에 같이 내보내는 Noto 글꼴(SIL Open Font License 1.1)의 허가문. web/ 아래 경로.
const webFontLicenseFiles = {
  'Noto Sans KR': 'fonts/LICENSES/notosanskr-OFL.txt',
  'Noto Sans JP': 'fonts/LICENSES/notosansjp-OFL.txt',
  'Noto Sans': 'fonts/LICENSES/notosans-OFL.txt',
  'Noto Sans Symbols': 'fonts/LICENSES/notosanssymbols-OFL.txt',
  'Noto Sans Math': 'fonts/LICENSES/notosansmath-OFL.txt',
  'Noto Color Emoji': 'fonts/LICENSES/notocoloremoji-OFL.txt',
};

/// 웹판 라이선스 화면에 글꼴 허가문을 더한다. 라이선스 화면을 열 때 앱과 같은 곳에서 받아 온다.
/// 휴대폰 앱은 기기 글꼴을 쓰므로 부르지 않는다.
void registerWebFontLicenses({http.Client? client, Uri? base}) {
  LicenseRegistry.addLicense(() => webFontLicenses(client: client, base: base));
}

/// [webFontLicenseFiles]를 받아 라이선스 항목으로 내보낸다. 받지 못한 파일은 건너뛴다.
Stream<LicenseEntry> webFontLicenses({http.Client? client, Uri? base}) async* {
  final http.Client c = client ?? http.Client();
  final root = base ?? Uri.base;
  try {
    for (final MapEntry(key: family, value: path) in webFontLicenseFiles.entries) {
      final text = await _fetchLicense(c, root.resolve(path), family);
      if (text != null) yield LicenseEntryWithLineBreaks([family], text);
    }
  } finally {
    if (client == null) c.close();
  }
}

Future<String?> _fetchLicense(http.Client client, Uri url, String family) async {
  try {
    final response = await client.get(url);
    if (response.statusCode == 200) return utf8.decode(response.bodyBytes);
    debugPrint('글꼴 $family 허가문을 받지 못했어요: HTTP ${response.statusCode}'); // i18n-ok: 개발자용 로그
  } on Object catch (error) {
    debugPrint('글꼴 $family 허가문을 받지 못했어요: $error'); // i18n-ok: 개발자용 로그
  }
  return null;
}
