import '../i18n/i18n.dart';
import 'ledger.dart';
import 'local_date.dart';
import 'rational.dart';

/// 총무성 소비자물가지수(2025년=100, 전국) 10대 비목에서 쓰는 분류(LC-1).
///
/// 지수는 0.1 단위 정수(103.1 → 1031). [yoyTenths]는 2026년 10월 전년동월비(0.1% 단위).
enum CpiGroup {
  all('総合', '종합', now: 1031, avg2023: 943, avg2024: 969, yoyTenths: 23),
  food('食料', '식료품', now: 1043, avg2023: 897, avg2024: 936, yoyTenths: 27),
  housing('住居', '주거', now: 1014, avg2023: 984, avg2024: 991, yoyTenths: 11),
  utilities('光熱・水道', '광열·수도', now: 1004, avg2023: 928, avg2024: 966, yoyTenths: 34),
  household('家具・家事用品', '가구·가사용품', now: 1075, avg2023: 936, avg2024: 974, yoyTenths: 60),
  medical('保健医療', '보건의료', now: 1036, avg2023: 970, avg2024: 986, yoyTenths: 29),
  transport('交通・通信', '교통·통신', now: 1039, avg2023: 958, avg2024: 974, yoyTenths: 24),
  recreation('教養娯楽', '교양오락', now: 1055, avg2023: 927, avg2024: 976, yoyTenths: 41);

  const CpiGroup(
    this.japanese,
    this.koLabel, {
    required this.now,
    required this.avg2023,
    required this.avg2024,
    required this.yoyTenths,
  });

  /// 총무성 표의 이름.
  final String japanese;
  final String koLabel;
  String get label => tr(koLabel);
  final int now;
  final int avg2023;
  final int avg2024;
  final int yoyTenths;

  /// 조사 때(2023년 11월~2024년 3월) 물가 → 지금 물가. 조사 시기의 가운데가 2024년 1월
  /// 무렵이라 2023년 평균과 2024년 평균의 중간을 그때 물가로 잡는다.
  Rational get sinceSurvey => Rational.of(2 * now, avg2023 + avg2024);

  /// 최근 1년 오름폭이 1년 더 이어질 때.
  Rational get nextYear => Rational.of(1000 + yoyTenths, 1000);
}

/// 물가 자료 기준월(2026년 11월 20일 공표).
final LocalDate cpiMonth = LocalDate(2026, 10, 1);

/// JASSO 조사 지역(LC-2). 도쿄는 간토 안에서 따로 집계한 값.
enum LivingRegion {
  hokkaido('北海道'),
  tohoku('東北'),
  kanto('関東'),
  chubu('中部'),
  kinki('近畿'),
  chugoku('中国'),
  shikoku('四国'),
  kyushu('九州'),
  tokyo('東京'),
  national('全国平均');

  const LivingRegion(this.japanese);

  final String japanese;

  static LivingRegion? fromCode(String? code) => values.where((r) => r.name == code).firstOrNull;
}

/// 조사표의 지출 항목. 학습연구비(학비·교재)와 남은 돈은 생활비가 아니라 뺐다.
enum SurveyItem {
  commute('통학비', CpiGroup.transport),
  food('식비', CpiGroup.food),
  housing('주거비', CpiGroup.housing),
  utilities('전기·가스·수도', CpiGroup.utilities),
  medical('보험·의료비', CpiGroup.medical),
  leisure('취미·오락비', CpiGroup.recreation),
  other('그 밖의 생활비', CpiGroup.all);

  const SurveyItem(this.koLabel, this.group);

  final String koLabel;
  String get label => tr(koLabel);
  final CpiGroup group;
}

/// 令和5年度 私費外国人留学生生活実態調査 第7-4表(천 엔, 월평균).
/// 순서: 北海道 東北 関東 中部 近畿 中国 四国 九州 東京 全国平均.
const Map<SurveyItem, List<int>> _survey = {
  SurveyItem.commute: [3, 2, 6, 3, 4, 2, 1, 3, 6, 4],
  SurveyItem.food: [29, 27, 36, 30, 32, 29, 28, 27, 37, 32],
  SurveyItem.housing: [34, 26, 51, 30, 40, 26, 27, 29, 57, 41],
  SurveyItem.utilities: [10, 9, 8, 8, 7, 9, 8, 7, 7, 8],
  SurveyItem.medical: [3, 3, 3, 4, 3, 3, 3, 3, 3, 3],
  SurveyItem.leisure: [7, 6, 10, 6, 7, 6, 5, 5, 10, 8],
  SurveyItem.other: [8, 9, 9, 8, 8, 9, 8, 8, 10, 9],
};

class LivingCostLine<T> {
  const LivingCostLine(this.item, this.group, this.before, this.after);

  final T item;
  final CpiGroup group;

  /// 바꾸기 전 금액(조사값 또는 내 월평균).
  final int before;

  /// 물가를 반영한 금액(엔, 반올림).
  final int after;
}

class LivingCostEstimate<T> {
  const LivingCostEstimate(this.lines);

  final List<LivingCostLine<T>> lines;

  int get before => lines.fold(0, (s, l) => s + l.before);

  /// 줄마다 반올림한 값의 합(화면의 줄 합계와 같다).
  int get after => lines.fold(0, (s, l) => s + l.after);
}

int _apply(int amount, Rational factor) => (Rational.fromInt(amount) * factor).roundHalfAwayFromZero().toInt();

/// 지역 유학생 평균(2023년 조사)을 지금 물가로 바꾼 한 달 생활비(학비 제외).
LivingCostEstimate<SurveyItem> surveyEstimate(LivingRegion region) => LivingCostEstimate([
  for (final e in _survey.entries)
    LivingCostLine(
      e.key,
      e.key.group,
      e.value[region.index] * 1000,
      _apply(e.value[region.index] * 1000, e.key.group.sinceSurvey),
    ),
]);

/// 가계부 분류 → 물가 분류. 보험·연금·세금·학비는 물가가 아니라 제도로 정해져 뺀다(null).
CpiGroup? cpiGroupFor(Category c) => switch (c) {
  Category.food => CpiGroup.food,
  Category.housing => CpiGroup.housing,
  Category.utilities => CpiGroup.utilities,
  Category.transport || Category.phone => CpiGroup.transport,
  Category.medical => CpiGroup.medical,
  Category.leisure || Category.lodging || Category.sightseeing => CpiGroup.recreation,
  Category.daily => CpiGroup.household,
  Category.study || Category.fee || Category.shopping || Category.otherExpense => CpiGroup.all,
  Category.tuition || Category.insurance || Category.tax => null,
  _ => null, // 수입 분류
};

/// 내 기록으로 볼 달: 처음 지출을 적은 달이 1일부터가 아니면 그 달은 빼고,
/// 이번 달 전까지의 꽉 찬 달 가운데 최근 [max]개. 없으면 빈 목록.
List<LocalDate> historyMonths({required LocalDate today, required LocalDate? firstExpense, int max = 3}) {
  if (firstExpense == null) return const [];
  var start = firstExpense.firstOfMonth;
  if (firstExpense.day != 1) start = start.addMonthsClamped(1);
  final thisMonth = today.firstOfMonth;
  final months = <LocalDate>[];
  for (var m = thisMonth.addMonthsClamped(-1); !m.isBefore(start) && months.length < max; m = m.addMonthsClamped(-1)) {
    months.add(m);
  }
  return months.reversed.toList();
}

/// 내 월평균 지출(엔)에 분류별 최근 1년 물가 오름폭을 곱한 1년 뒤 한 달 생활비.
/// [totals]는 [months]개월 동안의 분류별 엔화 지출 합계.
LivingCostEstimate<Category>? historyEstimate(Map<Category, int> totals, int months) {
  if (months <= 0) return null;
  final lines = <LivingCostLine<Category>>[];
  for (final c in Category.values) {
    final group = cpiGroupFor(c);
    final total = totals[c];
    if (group == null || total == null || total <= 0) continue;
    final avg = Rational.of(total, months).roundHalfAwayFromZero().toInt();
    lines.add(LivingCostLine(c, group, avg, _apply(avg, group.nextYear)));
  }
  return lines.isEmpty ? null : LivingCostEstimate(lines);
}
