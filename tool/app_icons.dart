// YenMate 앱 아이콘(딥그린 바탕에 흰 ¥)을 한 곳에서 그려 Android·iOS·웹 파일을 모두 만든다.
// 모양을 바꾸면 아래 명령으로 다시 만든다(그림을 그리려면 Flutter 엔진이 필요해 flutter test로 돌린다).
//
//   flutter test tool/app_icons.dart
//
// 만드는 파일
//   android/app/src/main/res/drawable/ic_launcher_foreground.xml   적응형 아이콘 앞면(벡터)
//   android/app/src/main/res/values/ic_launcher_background.xml     적응형 아이콘 바탕색
//   android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml     Android 8 이상 적응형 아이콘
//   android/app/src/main/res/mipmap-*/ic_launcher.png              Android 7 이하용 그림
//   ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png             iOS(투명 채널 없음)
//   web/favicon.png, web/icons/*.png                                브라우저 탭·설치 아이콘
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

const background = Color(0xFF0B5748);
const ink = Color(0xFFFFFFFF);

/// 108×108 좌표(Android 적응형 아이콘 기준, 가운데 54,54)에서 그린 ¥.
/// 둥근 끝의 선 네 개: 두 팔(V), 기둥, 가로줄 두 개.
const strokeWidth = 6.0;
const strokes = <List<Offset>>[
  [Offset(42, 35), Offset(54, 52), Offset(66, 35)],
  [Offset(54, 52), Offset(54, 73)],
  [Offset(44, 56.5), Offset(64, 56.5)],
  [Offset(44, 66), Offset(64, 66)],
];

/// 아이콘 모양.
enum Shape {
  /// 네모 가득 채움(iOS·웹 maskable·애플 홈 화면). 모서리는 기기가 잘라 준다.
  square,

  /// 둥근 네모, 모서리 밖은 투명(웹 기본 아이콘·favicon).
  rounded,

  /// 원, 바깥은 투명(Android 7 이하).
  circle,
}

/// [view]: 그림 한 변에 들어갈 108 좌표의 폭. 72면 Android 적응형 아이콘이 보여 주는 범위와 같다.
Future<Uint8List> renderIcon(int size, {required Shape shape, double view = 72, bool keepAlpha = true}) async {
  final recorder = PictureRecorder();
  final canvas = Canvas(recorder);
  final s = size.toDouble();
  final bg = Paint()..color = background;
  switch (shape) {
    case Shape.square:
      canvas.drawRect(Rect.fromLTWH(0, 0, s, s), bg);
    case Shape.rounded:
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, s, s), Radius.circular(s * 0.22)), bg);
    case Shape.circle:
      canvas.drawCircle(Offset(s / 2, s / 2), s / 2, bg);
  }
  final unit = s / view;
  canvas.translate(s / 2, s / 2);
  canvas.scale(unit);
  canvas.translate(-54, -54);
  final pen = Paint()
    ..color = ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = strokeWidth
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  for (final line in strokes) {
    canvas.drawPath(Path()..addPolygon(line, false), pen);
  }
  final image = await recorder.endRecording().toImage(size, size);
  final pixels = (await image.toByteData(format: ImageByteFormat.rawStraightRgba))!.buffer.asUint8List();
  image.dispose();
  return encodePng(pixels, size, size, keepAlpha: keepAlpha);
}

/// 같은 ¥를 Android 벡터 그림으로. 선 굵기·끝 모양이 PNG와 같다.
String foregroundXml() {
  String n(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();
  final data = strokes
      .map((line) => line.indexed.map((p) => '${p.$1 == 0 ? 'M' : 'L'}${n(p.$2.dx)},${n(p.$2.dy)}').join(' '))
      .join(' ');
  return '''
<?xml version="1.0" encoding="utf-8"?>
<!-- tool/app_icons.dart가 만든 파일. 직접 고치지 말고 그 파일을 고친 뒤 다시 만든다. -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path
        android:pathData="$data"
        android:strokeColor="#FFFFFFFF"
        android:strokeWidth="${n(strokeWidth)}"
        android:strokeLineCap="round"
        android:strokeLineJoin="round" />
</vector>
''';
}

String backgroundXml() {
  final hex = background.toARGB32().toRadixString(16).substring(2).toUpperCase();
  return '''
<?xml version="1.0" encoding="utf-8"?>
<!-- tool/app_icons.dart가 만든 파일 -->
<resources>
    <color name="ic_launcher_background">#$hex</color>
</resources>
''';
}

const adaptiveXml = '''
<?xml version="1.0" encoding="utf-8"?>
<!-- tool/app_icons.dart가 만든 파일. monochrome은 Android 13 테마 아이콘용(같은 ¥ 모양만 씀) -->
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
    <monochrome android:drawable="@drawable/ic_launcher_foreground" />
</adaptive-icon>
''';

/// PNG 저장. iOS 앱 아이콘은 투명 채널이 있으면 App Store에서 받지 않아 RGB로 쓴다.
Uint8List encodePng(Uint8List rgba, int width, int height, {required bool keepAlpha}) {
  final channels = keepAlpha ? 4 : 3;
  final raw = Uint8List(height * (1 + width * channels));
  var o = 0;
  for (var y = 0; y < height; y++) {
    raw[o++] = 0; // 줄마다 필터 없음
    for (var x = 0; x < width; x++) {
      final i = (y * width + x) * 4;
      if (!keepAlpha && rgba[i + 3] != 255) {
        throw StateError('투명한 점이 있어 RGB로 저장할 수 없음 ($x,$y)');
      }
      for (var c = 0; c < channels; c++) {
        raw[o++] = rgba[i + c];
      }
    }
  }
  final header = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8) // 채널당 8비트
    ..setUint8(9, keepAlpha ? 6 : 2) // 6: RGBA, 2: RGB
    ..setUint8(10, 0)
    ..setUint8(11, 0)
    ..setUint8(12, 0);
  final out = BytesBuilder()..add(const [137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String type, List<int> data) {
    final body = [...ascii.encode(type), ...data];
    out
      ..add((ByteData(4)..setUint32(0, data.length)).buffer.asUint8List())
      ..add(body)
      ..add((ByteData(4)..setUint32(0, _crc32(body))).buffer.asUint8List());
  }

  chunk('IHDR', header.buffer.asUint8List());
  chunk('IDAT', ZLibCodec(level: 9).encode(raw));
  chunk('IEND', const []);
  return out.toBytes();
}

final _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1;
  }
  return c;
});

int _crc32(List<int> bytes) {
  var c = 0xFFFFFFFF;
  for (final b in bytes) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >>> 8);
  }
  return c ^ 0xFFFFFFFF;
}

void main() {
  test('앱 아이콘 파일 만들기', () async {
    Future<void> png(String path, int size, Shape shape, {double view = 72, bool keepAlpha = true}) async {
      File(path).writeAsBytesSync(await renderIcon(size, shape: shape, view: view, keepAlpha: keepAlpha));
      stdout.writeln('$path ${size}x$size');
    }

    const res = 'android/app/src/main/res';
    File('$res/drawable/ic_launcher_foreground.xml').writeAsStringSync(foregroundXml());
    File('$res/values/ic_launcher_background.xml').writeAsStringSync(backgroundXml());
    Directory('$res/mipmap-anydpi-v26').createSync();
    File('$res/mipmap-anydpi-v26/ic_launcher.xml').writeAsStringSync(adaptiveXml);
    // Android 7 이하: 48dp 원형. 원이 화면을 가득 채우면 다른 아이콘보다 커 보여 테두리 4%를 비운다.
    const legacy = {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192};
    for (final MapEntry(key: density, value: size) in legacy.entries) {
      await png('$res/mipmap-$density/ic_launcher.png', size, Shape.circle, view: 76);
    }

    // iOS: Contents.json에 적힌 파일 이름·크기 그대로. 네모 가득, 투명 채널 없음.
    const ios = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
    final images = (jsonDecode(File('$ios/Contents.json').readAsStringSync()) as Map)['images'] as List;
    final done = <String>{};
    for (final image in images.cast<Map<String, Object?>>()) {
      final name = image['filename']! as String;
      if (!done.add(name)) continue;
      final points = double.parse((image['size']! as String).split('x').first);
      final scale = int.parse((image['scale']! as String).replaceAll('x', ''));
      await png('$ios/$name', (points * scale).round(), Shape.square, keepAlpha: false);
    }

    // 웹: 탭 아이콘은 작게 보이니 ¥를 조금 크게(view 60), 설치 아이콘은 Android와 같은 비율.
    await png('web/favicon.png', 32, Shape.rounded, view: 60);
    await png('web/icons/Icon-192.png', 192, Shape.rounded, view: 66);
    await png('web/icons/Icon-512.png', 512, Shape.rounded, view: 66);
    await png('web/icons/Icon-maskable-192.png', 192, Shape.square);
    await png('web/icons/Icon-maskable-512.png', 512, Shape.square);
    await png('web/icons/apple-touch-icon.png', 180, Shape.square, keepAlpha: false);
  });
}
