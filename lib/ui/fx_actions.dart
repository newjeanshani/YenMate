import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/fx_repository.dart';
import '../data/settings_repository.dart';
import '../domain/money.dart';
import '../domain/rational.dart';
import '../i18n/i18n.dart';
import '../state/providers.dart';
import 'format.dart';
import 'widgets/common.dart';

// 환율 화면·홈·'이런 일이 생기면'이 같이 쓰는 환율 불러오기와 직접 입력.
// 통화를 말하지 않으면 원화('이런 일이 생기면'은 언제나 원화).

/// 환율을 다시 불러오고 결과를 아래쪽 알림으로 알려 준다.
Future<void> refreshFxRate(BuildContext context, WidgetRef ref, {Currency quote = Currency.krw}) async {
  final repo = ref.read(fxRepoProvider);
  final outcome = await repo.refresh(force: true, quote: quote);
  final latest = (await repo.view(quote: quote)).latest;
  if (!context.mounted) return;
  ref.read(dataVersionProvider.notifier).bump();
  final kept = latest == null
      ? tr('인터넷 연결을 확인하고 다시 불러오거나, 환율을 직접 넣어 주세요.')
      : tr('지금은 {date} 환율로 계산했어요.', {'date': fmtDate(latest.rateDate, weekday: false)});
  showMessage(context, switch (outcome.status) {
    FxRefreshStatus.updated => tr('새 환율을 불러왔어요'),
    FxRefreshStatus.skippedFresh => tr('이미 최신 환율이에요'),
    FxRefreshStatus.rateLimited => tr('조금 뒤에 다시 불러올 수 있어요. {kept}', {'kept': kept}),
    FxRefreshStatus.failed => tr('새 환율을 불러오지 못했어요. {kept}', {'kept': kept}),
    FxRefreshStatus.rejected => tr('받은 환율이 평소와 너무 달라서 쓰지 않았어요. {kept}', {'kept': kept}),
  });
}

/// 100엔당 [quote](기본 원화)를 직접 넣는다. 저장했으면 true.
Future<bool> enterFxRate(BuildContext context, WidgetRef ref, {Currency quote = Currency.krw}) async {
  String? error;
  final value = await showDialog<Rational>(
    context: context,
    builder: (context) => DialogTextController(
      builder: (context, controller) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(tr('환율 직접 입력')),
          content: TextField(
            key: const ValueKey('fx-manual-rate'),
            controller: controller,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: tr('100엔 ='),
              suffixText: unitName(quote),
              hintText: tr('예) {rate}', {'rate': _example(quote)}),
              errorText: error,
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('닫기'))),
            FilledButton(
              onPressed: () {
                final r = Rational.tryParseDecimal(controller.text.replaceAll(',', '').trim());
                if (r == null || !r.isPositive) return setState(() => error = tr('0보다 큰 숫자를 넣어 주세요'));
                Navigator.pop(context, r / Rational.fromInt(100));
              },
              child: Text(tr('저장')),
            ),
          ],
        ),
      ),
    ),
  );
  if (value == null) return false;
  await ref.read(fxRepoProvider).saveManual(rate: value, date: ref.read(todayProvider), quote: quote);
  ref.read(dataVersionProvider.notifier).bump();
  return true;
}

/// 입력 예시. 자릿수를 보여 주려는 것이라 요즘 환율과 비슷한 값이면 된다(100엔당).
String _example(Currency quote) => switch (quote) {
  Currency.krw => '905.12',
  Currency.cny => '4.6521',
  Currency.usd => '0.6521',
  Currency.aud => '0.9821',
  Currency.eur => '0.5621',
  Currency.twd => '20.521',
  Currency.jpy => '100',
};

/// 환율 화면에서 엔화와 견줄 통화를 바꾼다. 그 통화 환율을 받은 지 12시간이 지났으면 새로 받는다.
/// 받지 못해도 고른 통화는 남고, 화면에는 '아직 없음'과 직접 입력이 보인다.
/// 화면을 닫아도 끝까지 받아 두고 홈에 알린다.
Future<void> changeFxQuote(WidgetRef ref, Currency quote) async {
  final settings = ref.read(settingsRepoProvider);
  final repo = ref.read(fxRepoProvider);
  final version = ref.read(dataVersionProvider.notifier);
  await settings.set(SettingKey.fxQuote, quote.code);
  version.bump();
  final outcome = await repo.refresh(quote: quote);
  if (outcome.status != FxRefreshStatus.skippedFresh) version.bump();
}
