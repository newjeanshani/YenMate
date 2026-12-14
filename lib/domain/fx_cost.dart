import 'money.dart';
import 'rational.dart';

/// 같은 통화 계정의 외화 보유분과 JPY 장부원가(이동평균).
class FxHolding {
  const FxHolding(this.currency, this.foreignMinor, this.costJpy);

  const FxHolding.empty(this.currency) : foreignMinor = 0, costJpy = 0;

  final Currency currency;
  final int foreignMinor;
  final int costJpy;

  /// 취득: 보유량과 원가를 더한다.
  FxHolding acquire(int foreignMinor, int costJpy) {
    if (foreignMinor <= 0 || costJpy < 0) {
      throw ArgumentError('취득 수량은 양수, 원가는 0 이상이어야 합니다');
    }
    return FxHolding(currency, this.foreignMinor + foreignMinor, this.costJpy + costJpy);
  }

  /// 처분: 이동평균 원가를 덜어내고 실현손익을 계산한다.
  /// 전량 처분이면 남은 원가 전부를 배분해 반올림 잔여를 없앤다.
  /// 보유량보다 많이 처분하면(음수 외화 잔고) 거부한다.
  FxDisposal dispose(int foreignMinor, int proceedsJpy) {
    if (foreignMinor <= 0) throw ArgumentError('처분 수량은 양수여야 합니다');
    if (foreignMinor > this.foreignMinor) {
      throw StateError('보유량보다 많이 처분할 수 없습니다(음수 외화 잔고 차단)');
    }
    final int relieved;
    if (foreignMinor == this.foreignMinor) {
      relieved = costJpy;
    } else {
      relieved = (Rational.of(costJpy).timesInt(foreignMinor) / Rational.fromInt(this.foreignMinor))
          .roundHalfAwayFromZero()
          .toInt();
    }
    return FxDisposal(
      after: FxHolding(currency, this.foreignMinor - foreignMinor, costJpy - relieved),
      costRelieved: relieved,
      realizedGain: proceedsJpy - relieved,
    );
  }

  /// [jpyPerUnit](외화 1단위당 엔) 기준 평가액, 엔 미만 반올림.
  int valuation(Rational jpyPerUnit) =>
      (Rational.of(foreignMinor, currency.minorPerMajor) * jpyPerUnit).roundHalfAwayFromZero().toInt();

  int unrealizedGain(Rational jpyPerUnit) => valuation(jpyPerUnit) - costJpy;
}

class FxDisposal {
  const FxDisposal({required this.after, required this.costRelieved, required this.realizedGain});

  final FxHolding after;
  final int costRelieved;
  final int realizedGain;
}
