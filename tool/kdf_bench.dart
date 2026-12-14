// 백업 암호화가 웹(dart2js)에서 얼마나 걸리는지, 그동안 화면이 몇 번 다시 그려지는지 재는 측정용 페이지.
// 앱과 같은 키 유도 코드를 쓴다.
//   flutter build web -t tool/kdf_bench.dart -o build/bench --release --no-web-resources-cdn
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:yenmate/data/backup.dart';

void main() => runApp(const _Bench());

/// 화면 프레임(틱) 수와 가장 긴 간격.
class _FrameCounter {
  _FrameCounter() {
    _ticker = Ticker((elapsed) {
      frames++;
      final previous = _last;
      if (previous != null && elapsed - previous > longestGap) longestGap = elapsed - previous;
      _last = elapsed;
    })..start();
  }

  late final Ticker _ticker;
  int frames = 0;
  Duration longestGap = Duration.zero;
  Duration? _last;

  void stop() => _ticker.dispose();
}

class _Bench extends StatefulWidget {
  const _Bench();

  @override
  State<_Bench> createState() => _BenchState();
}

class _BenchState extends State<_Bench> {
  final _lines = <String>['running...'];

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    final random = Random.secure();
    final salt = [for (var i = 0; i < 16; i++) random.nextInt(256)];
    final results = <String>[];
    // 비교 기준: 아무 계산 없이 1초 동안 그려지는 프레임 수(에뮬레이터·창 상태에 따라 다르다).
    final idle = _FrameCounter();
    await Future<void>.delayed(const Duration(seconds: 1));
    idle.stop();
    results.add('idle 1000ms: frames ${idle.frames}, longest gap ${idle.longestGap.inMilliseconds}ms');
    // ignore: avoid_print
    print('KDF_BENCH ${results.last}');
    for (var i = 0; i < 3; i++) {
      // 키를 만드는 동안 화면 프레임이 몇 번 돌았는지, 가장 오래 멈춘 간격은 얼마인지 센다.
      final counter = _FrameCounter();
      final watch = Stopwatch()..start();
      final key = await BackupService.deriveKey('correct horse battery', salt, const KdfParams());
      final kdfMs = watch.elapsedMilliseconds;
      counter.stop();
      final frames = counter.frames;
      final longestGap = counter.longestGap;
      final payload = List<int>.generate(200 * 1024, (i) => i % 251);
      final box = await Xchacha20.poly1305Aead().encrypt(payload, secretKey: key);
      results.add(
        'run ${i + 1}: argon2id ${kdfMs}ms, frames $frames, longest gap ${longestGap.inMilliseconds}ms, '
        'total with 200KB encrypt ${watch.elapsedMilliseconds}ms (${box.cipherText.length} bytes)',
      );
      setState(
        () => _lines
          ..clear()
          ..addAll(results),
      );
      // ignore: avoid_print
      print('KDF_BENCH ${results.last}');
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: ColoredBox(
      color: const Color(0xFFFFFFFF),
      child: Center(
        child: Text(
          _lines.join('\n'),
          style: const TextStyle(color: Color(0xFF000000), fontSize: 18, fontFamily: 'Roboto'),
        ),
      ),
    ),
  );
}
