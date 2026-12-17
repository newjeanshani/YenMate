import 'ledger.dart';
import 'money.dart';

/// '지금 쓸 수 있는 돈'을 보여 줄 수 있는 상태. 홈과 재무계획이 같은 판정을 쓴다.
enum AvailableKind {
  /// 지갑이 하나도 없다. 0엔이 아니라 아직 계산할 수 없는 상태다.
  noWallet,

  /// 지갑은 있지만 바로 쓸 수 있는 엔화 지갑(은행·현금·전자지갑, 닫지 않은 것)이 없다(원화만 있을 때 등).
  needsJpyWallet,

  /// 엔화 지갑의 기록으로 합계를 낸다(0엔·음수 포함).
  ready,
}

/// 지금 쓸 수 있는 돈의 표시 모델.
///
/// 저장소는 '잔액을 아직 넣지 않음'과 '0엔'을 구분하지 않는다(기초잔액을 비우면 0으로 만든다).
/// 그래서 여기서도 짐작하지 않고, 엔화 지갑이 있으면 기록한 금액 그대로(0 포함) 보여 준다.
class AvailableStatus {
  const AvailableStatus._(this.kind, this.jpy, this.foreign);

  factory AvailableStatus.of(List<AccountBalance> wallets) {
    if (wallets.isEmpty) return const AvailableStatus._(AvailableKind.noWallet, 0, {});
    final summary = BalanceSummary(wallets);
    final foreign = {
      for (final e in summary.liquid.entries)
        if (e.key != Currency.jpy && e.value != 0) e.key: e.value,
    };
    final hasJpy = wallets.any((w) => w.currency == Currency.jpy && w.type.liquid && w.active);
    return AvailableStatus._(
      hasJpy ? AvailableKind.ready : AvailableKind.needsJpyWallet,
      summary.availableJpy,
      foreign,
    );
  }

  final AvailableKind kind;

  /// 바로 쓸 수 있는 엔화 합계. [kind]가 [AvailableKind.ready]일 때만 뜻이 있다.
  final int jpy;

  /// 엔화 예측에 넣지 않는 원화 등 외화(바로 쓸 수 있는 지갑, 0이 아닌 것).
  final Map<Currency, int> foreign;

  bool get ready => kind == AvailableKind.ready;
}
