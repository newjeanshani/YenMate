import 'ledger.dart';
import 'money.dart';

/// '지금 쓸 수 있는 돈'을 보여 줄 수 있는 상태. 홈과 재무계획이 같은 판정을 쓴다.
enum AvailableKind {
  /// 지갑이 하나도 없다. 0엔이 아니라 아직 계산할 수 없는 상태다.
  noWallet,

  /// 지갑은 있지만 바로 쓸 수 있는 엔화 지갑(은행·현금·전자지갑, 닫지 않은 것)이 없다(원화만 있을 때 등).
  needsJpyWallet,

  /// 바로 쓸 수 있는 엔화 지갑 중 잔액을 아직 넣지 않은 지갑이 있다. 합계를 내지 않고 잔액을 먼저 묻는다.
  needsBalance,

  /// 엔화 지갑의 기록으로 합계를 낸다(0엔·음수 포함).
  ready,
}

/// 지금 쓸 수 있는 돈의 표시 모델.
///
/// 지갑을 만들 때 잔액 칸을 비우면 '잔액 미입력'으로 저장한다(스키마 v6). 그 전에 만든 지갑은 '안 넣음'과
/// '0엔'을 구분할 수 없어서 짐작하지 않고, 기록한 금액 그대로(0 포함) 보여 준다.
class AvailableStatus {
  const AvailableStatus._(this.kind, this.jpy, this.foreign, this.unset);

  factory AvailableStatus.of(List<AccountBalance> wallets) {
    if (wallets.isEmpty) return const AvailableStatus._(AvailableKind.noWallet, 0, {}, []);
    final summary = BalanceSummary(wallets);
    final foreign = {
      for (final e in summary.liquid.entries)
        if (e.key != Currency.jpy && e.value != 0) e.key: e.value,
    };
    final jpyWallets = wallets.where((w) => w.currency == Currency.jpy && w.type.liquid && w.active).toList();
    final unset = jpyWallets.where((w) => w.balanceUnset).toList();
    final kind = jpyWallets.isEmpty
        ? AvailableKind.needsJpyWallet
        : unset.isEmpty
        ? AvailableKind.ready
        : AvailableKind.needsBalance;
    return AvailableStatus._(kind, summary.availableJpy, foreign, unset);
  }

  final AvailableKind kind;

  /// 바로 쓸 수 있는 엔화 합계. [kind]가 [AvailableKind.ready]일 때만 뜻이 있다.
  final int jpy;

  /// 엔화 예측에 넣지 않는 원화 등 외화(바로 쓸 수 있는 지갑, 0이 아닌 것, 잔액을 넣은 것).
  final Map<Currency, int> foreign;

  /// 잔액을 아직 넣지 않은, 바로 쓸 수 있는 엔화 지갑. [AvailableKind.needsBalance]일 때 비어 있지 않다.
  final List<AccountBalance> unset;

  bool get ready => kind == AvailableKind.ready;
}
