import 'en.dart';
import 'ja.dart';

/// 화면 언어. 한국어 문장을 그대로 키로 쓰고, 일본어·영어 사전에서 찾는다.
/// 사전에 없으면 한국어를 그대로 보여 준다(test/i18n_test.dart가 빠진 번역을 잡는다).
///
/// 순수 Dart라 도메인·저장소의 안내 문구도 같은 사전을 쓴다. 저장하는 값(계정 이름 등)은
/// 언제나 한국어 원문으로 두고, 보여 줄 때만 번역한다.
enum Lang {
  ko('한국어'),
  ja('日本語'),
  en('English');

  const Lang(this.nativeName);

  final String nativeName;

  static Lang fromCode(String? code) => switch (code) {
    'ja' => ja,
    'en' => en,
    _ => ko,
  };
}

Lang _current = Lang.ko;

Lang get currentLang => _current;

/// 앱 최상단에서 설정값을 읽어 바꾼다. 바꾼 뒤에는 화면 전체를 다시 그린다.
void setLang(Lang lang) => _current = lang;

/// 번역. [args]의 {이름} 자리를 값으로 바꾼다.
String tr(String ko, [Map<String, Object?> args = const {}]) {
  var text = switch (_current) {
    Lang.ko => ko,
    Lang.ja => jaStrings[ko] ?? ko,
    Lang.en => enStrings[ko] ?? ko,
  };
  if (args.isNotEmpty) {
    args.forEach((key, value) => text = text.replaceAll('{$key}', '$value'));
  }
  return text;
}
