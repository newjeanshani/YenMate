import '../i18n/i18n.dart';
import 'sources.dart';

/// 법규 규칙 레지스트리(04_Rules 2026.12-r2).
///
/// 규칙은 공식 자료를 직접 대조하고(sourceChecked), 자료의 표·예시에서 손으로 옮긴
/// 기대값 테스트를 통과해야(goldenPassed) 켠다. 세무사·노무사 같은 전문가 검토
/// (approved)는 아직 받지 않았으므로 화면에는 모두 "추정"으로 표시한다.
/// 켜지 않은 규칙의 결과는 0이 아니라 null이다.
enum RuleReviewState { draft, sourceChecked, goldenPassed, approved, retired }

enum RuleArea {
  immigration('체류·근무허가'),
  labor('노동시간'),
  pay('급여 가산'),
  tax('세금'),
  insurance('사회보험'),
  travel('여행·면세'),
  living('생활비');

  const RuleArea(this.koLabel);

  final String koLabel;
  String get label => tr(koLabel);
}

class RuleInfo {
  const RuleInfo(
    this.id,
    this.area,
    this.koTitle, {
    required this.state,
    this.sourceIds = const [],
    this.koScope = '',
    this.shipping = false,
  });

  final String id;
  final RuleArea area;
  final String koTitle;
  String get title => tr(koTitle);
  final RuleReviewState state;

  /// [officialSources]의 id.
  final List<String> sourceIds;

  /// 계산하는 범위와 빼 둔 부분.
  final String koScope;
  String get scope => koScope.isEmpty ? '' : tr(koScope);
  final bool shipping;

  RuleReviewState get reviewState => state;
  String get version => rulePackVersion;

  /// 손 계산 기대값 테스트까지 통과하고 배포 표시가 된 규칙만 계산에 쓴다.
  bool get enabled => shipping && (state == RuleReviewState.goldenPassed || state == RuleReviewState.approved);

  /// 전문가 검토 전이라 결과를 "추정"으로 보여야 하는지.
  bool get estimateOnly => state != RuleReviewState.approved;

  List<OfficialSource> get sources => [for (final id in sourceIds) sourceById(id)];

  /// 자료를 확인한 날(여러 개면 가장 이른 날).
  String? get checkedOn {
    final dates = [for (final s in sources) s.checkedOn]..sort();
    return dates.isEmpty ? null : dates.first;
  }
}

const String rulePackVersion = '2026.12-r2';

const List<RuleInfo> ruleRegistry = [
  RuleInfo(
    'IM01',
    RuleArea.immigration,
    '학기 중 연속 7일 28시간',
    state: RuleReviewState.goldenPassed,
    sourceIds: ['IM-1', 'IM-2'],
    koScope: '유학 포괄허가. 어느 요일부터 세어도 7일 합계 28시간 이내. 자정을 넘긴 근무는 날짜별로 나눠 센다.',
    shipping: true,
  ),
  RuleInfo(
    'IM02',
    RuleArea.immigration,
    '방학 중 하루 8시간',
    state: RuleReviewState.goldenPassed,
    sourceIds: ['IM-1'],
    koScope: '학교가 정한 장기휴업 기간만. 학기와 방학이 섞인 7일은 남은 시간을 계산하지 않는다.',
    shipping: true,
  ),
  RuleInfo(
    'IM03',
    RuleArea.immigration,
    '근무허가 유무',
    state: RuleReviewState.goldenPassed,
    sourceIds: ['IM-1', 'IM-3'],
    koScope: '사용자가 고른 허가 상태만 본다. 업종(풍속영업 등)은 판단하지 않는다.',
    shipping: true,
  ),
  RuleInfo('IM04', RuleArea.immigration, '워킹홀리데이 지정 조건', state: RuleReviewState.draft),
  RuleInfo(
    'LB01',
    RuleArea.labor,
    '하루 8시간(같은 근무처)',
    state: RuleReviewState.goldenPassed,
    sourceIds: ['LB-1'],
    koScope: '근무를 시작한 날 기준. 주 40시간 초과·변형근로시간제는 계산하지 않는다.',
    shipping: true,
  ),
  RuleInfo(
    'LB02',
    RuleArea.labor,
    '휴게 45분·60분',
    state: RuleReviewState.goldenPassed,
    sourceIds: ['LB-1'],
    koScope: '실근로 6시간 초과 45분, 8시간 초과 60분.',
    shipping: true,
  ),
  RuleInfo('LB03', RuleArea.labor, '36협정·시간외 상한', state: RuleReviewState.draft),
  RuleInfo(
    'LB04',
    RuleArea.labor,
    '여러 근무처 시간 통산',
    state: RuleReviewState.sourceChecked,
    sourceIds: ['LB-1'],
    koScope: '합계 시간만 보여 주고, 어느 회사가 가산을 줄지는 판단하지 않는다.',
  ),
  RuleInfo(
    'PY01',
    RuleArea.pay,
    '시간외·법정휴일·심야 가산',
    state: RuleReviewState.goldenPassed,
    sourceIds: ['LB-1', 'LB-2'],
    koScope: '시간외 25%, 법정휴일 35%, 심야(22~5시) 25%. 법정휴일은 사용자가 표시한 근무만.',
    shipping: true,
  ),
  RuleInfo(
    'PY02',
    RuleArea.pay,
    '월 60시간 넘는 시간외 50%',
    state: RuleReviewState.goldenPassed,
    sourceIds: ['LB-1'],
    koScope: '같은 근무처의 그달 시간외 합계 기준.',
    shipping: true,
  ),
  RuleInfo(
    'PY03',
    RuleArea.pay,
    '지역 최저임금 비교',
    state: RuleReviewState.goldenPassed,
    sourceIds: ['PY-3'],
    koScope: '令和8年度 47개 도도부현 금액과 발효일. 특정(산업별) 최저임금은 제외.',
    shipping: true,
  ),
  RuleInfo(
    'TX01',
    RuleArea.tax,
    '거주자·비거주자 구분',
    state: RuleReviewState.goldenPassed,
    sourceIds: ['TX-9'],
    koScope: '사용자가 고른 구분만 쓴다. 국적·비자·입국일로 추측하지 않는다.',
    shipping: true,
  ),
  RuleInfo(
    'TX02',
    RuleArea.tax,
    '급여소득공제·기초공제(2026년분)',
    state: RuleReviewState.goldenPassed,
    sourceIds: ['TX-1', 'TX-3', 'TX-4'],
    koScope: '급여소득만, 연 850만 엔 이하. 소득금액조정공제 제외.',
    shipping: true,
  ),
  RuleInfo(
    'TX03',
    RuleArea.tax,
    '근로학생공제',
    state: RuleReviewState.goldenPassed,
    sourceIds: ['TX-5'],
    koScope: '합계소득 89만 엔 이하, 근로 외 소득 10만 엔 이하. 학생 여부는 사용자가 고른다.',
    shipping: true,
  ),
  RuleInfo(
    'TX04',
    RuleArea.tax,
    '세율·연말정산(2026년분)',
    state: RuleReviewState.goldenPassed,
    sourceIds: ['TX-2', 'TX-4'],
    koScope: '속산표 × 102.1%, 100엔 미만 버림. 부양가족·보험료공제는 직접 입력한 것만.',
    shipping: true,
  ),
  RuleInfo(
    'TX05',
    RuleArea.tax,
    '월급 원천징수 월액표(2026·2027년)',
    state: RuleReviewState.goldenPassed,
    sourceIds: ['TX-6', 'TX-7'],
    koScope: '甲·乙 월액표, 월 74만 엔까지. 일급(丙)·상여 표는 넣지 않았다.',
    shipping: true,
  ),
  RuleInfo(
    'TX06',
    RuleArea.tax,
    '비거주자 20.42%',
    state: RuleReviewState.goldenPassed,
    sourceIds: ['TX-8'],
    koScope: '2026년 지급분. 조약 감면은 자동으로 넣지 않는다.',
    shipping: true,
  ),
  RuleInfo(
    'TX07',
    RuleArea.tax,
    '한일 조세조약 제20조(학생)',
    state: RuleReviewState.goldenPassed,
    sourceIds: ['TX-10'],
    koScope: '일본 회사 급여는 면제 아님을 알려 준다. 세금을 자동으로 줄이지 않는다.',
    shipping: true,
  ),
  RuleInfo(
    'TX08',
    RuleArea.tax,
    '주민세(도쿄 23구)',
    state: RuleReviewState.goldenPassed,
    sourceIds: ['RT-1', 'RT-2', 'RT-3', 'RT-4'],
    koScope: '1월 1일에 23구에 사는 1인 가구, 급여 소득. 부양가족은 계산하지 않는다.',
    shipping: true,
  ),
  RuleInfo('SI01', RuleArea.insurance, '직장 건강보험·후생연금 가입', state: RuleReviewState.draft),
  RuleInfo(
    'SI02',
    RuleArea.insurance,
    '국민연금·학생납부특례',
    state: RuleReviewState.goldenPassed,
    sourceIds: ['SI-3', 'SI-4'],
    koScope: '2026년 4월~2027년 3월분 17,920엔. 특례 승인 달은 면제가 아니라 유예.',
    shipping: true,
  ),
  RuleInfo(
    'SI03',
    RuleArea.insurance,
    '국민건강보험(세타가야구)',
    state: RuleReviewState.goldenPassed,
    sourceIds: ['SI-1', 'SI-2'],
    koScope: '2026년도, 1인 세대. 다른 구는 고지서 금액을 그대로 쓴다.',
    shipping: true,
  ),
  RuleInfo('SI04', RuleArea.insurance, '고용보험', state: RuleReviewState.draft),
  RuleInfo(
    'TF01',
    RuleArea.travel,
    '면세 최소 금액(같은 가게·같은 날 5,000엔)',
    state: RuleReviewState.goldenPassed,
    sourceIds: ['TF-1'],
    koScope: '세금 뺀 금액으로 본다. 공동 면세 카운터에서 여러 가게를 합치는 경우는 계산하지 않는다.',
    shipping: true,
  ),
  RuleInfo(
    'TF02',
    RuleArea.travel,
    '돌려받을 세금(10%·8%)',
    state: RuleReviewState.goldenPassed,
    sourceIds: ['TF-1', 'TF-3'],
    koScope: '세금 포함 가격 안의 소비세. 가게·대행사 수수료는 공식 안내에 없어 빼지 않는다.',
    shipping: true,
  ),
  RuleInfo(
    'TF03',
    RuleArea.travel,
    '출국 기한(구매일부터 90일)·대상자 안내',
    state: RuleReviewState.goldenPassed,
    sourceIds: ['TF-1', 'TF-2'],
    koScope: '구매한 날을 1일째로 넉넉하게 센다. 대상자 여부(TF-2)는 판단하지 않고 안내만 한다.',
    shipping: true,
  ),
  RuleInfo(
    'LC01',
    RuleArea.living,
    '지역 유학생 평균 생활비를 지금 물가로',
    state: RuleReviewState.goldenPassed,
    sourceIds: ['LC-1', 'LC-2'],
    koScope:
        'JASSO 2023년도 조사(2023년 11월~2024년 3월) 지역별 월평균에 소비자물가지수 분류별 변화'
        '(2026년 10월 ÷ 2023·2024년 평균의 중간)를 곱한다. 학습연구비(학비·교재)와 남은 돈은 뺀다.',
    shipping: true,
  ),
  RuleInfo(
    'LC02',
    RuleArea.living,
    '내 지출로 본 1년 뒤 생활비',
    state: RuleReviewState.goldenPassed,
    sourceIds: ['LC-1'],
    koScope:
        '최근 꽉 찬 달(최대 3개월) 엔화 지출 월평균에 분류별 2026년 10월 전년동월비를 곱한다. '
        '학비·보험·연금·세금은 물가와 따로 정해져 뺀다.',
    shipping: true,
  ),
];

RuleInfo ruleById(String id) => ruleRegistry.firstWhere((r) => r.id == id);

List<RuleInfo> rulesIn(RuleArea area) => ruleRegistry.where((r) => r.area == area).toList();

enum RuleOutcomeStatus { disabled, unknown, evaluated }

/// 규칙 평가 결과. 꺼져 있거나 입력이 모자라면 value는 반드시 null(0으로 채우지 않음).
class RuleOutcome {
  const RuleOutcome._(this.ruleId, this.status, this.value, this.message);

  factory RuleOutcome.disabled(String ruleId) =>
      RuleOutcome._(ruleId, RuleOutcomeStatus.disabled, null, '아직 확인하지 않은 규칙이라 계산하지 않아요');

  factory RuleOutcome.unknown(String ruleId, String message) =>
      RuleOutcome._(ruleId, RuleOutcomeStatus.unknown, null, message);

  factory RuleOutcome.value(String ruleId, int value) => RuleOutcome._(ruleId, RuleOutcomeStatus.evaluated, value, '');

  final String ruleId;
  final RuleOutcomeStatus status;
  final int? value;
  final String message;
}

/// 꺼진 규칙은 계산하지 않는다. 켜진 규칙은 [compute]가 null이면 "입력 필요"로 둔다.
RuleOutcome evaluateRule(String ruleId, {int? Function()? compute}) {
  final rule = ruleById(ruleId);
  if (!rule.enabled) return RuleOutcome.disabled(ruleId);
  final value = compute?.call();
  if (value == null) return RuleOutcome.unknown(ruleId, '입력이 더 필요해요');
  return RuleOutcome.value(ruleId, value);
}
