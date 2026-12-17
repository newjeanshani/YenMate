import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../data/backup.dart';
import '../data/budget_repository.dart';
import '../data/database.dart';
import '../data/file_gateway.dart';
import '../data/frankfurter_client.dart';
import '../data/fx_repository.dart';
import '../data/ledger_repository.dart';
import '../data/plan_repository.dart';
import '../data/scenario_repository.dart';
import '../data/settings_repository.dart';
import '../data/tax_repository.dart';
import '../data/trip_repository.dart';
import '../data/work_repository.dart';
import '../domain/clock.dart';
import '../domain/fx.dart';
import '../i18n/i18n.dart';
import '../domain/ledger.dart';
import '../domain/living_cost.dart';
import '../domain/local_date.dart';
import '../domain/money.dart';
import '../domain/rational.dart';
import '../domain/report.dart';
import '../domain/scenario.dart';
import '../domain/travel.dart';
import '../domain/work_rules.dart';
import '../domain/worktime.dart';
import 'tax_overview.dart';

/// Riverpod은 화면 조합용이다. 회계 상태는 SQLite가 소유하고, 쓰기 뒤에는
/// [DataVersion]을 올려 조회 provider를 다시 계산한다.

final databaseProvider = Provider<AppDatabase>(
  (ref) => throw UnimplementedError('main()에서 databaseProvider를 override해야 합니다'), // i18n-ok: 개발자용 오류
);

final clockProvider = Provider<Clock>((ref) => const SystemClock());

final httpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

final ledgerRepoProvider = Provider<LedgerRepository>(
  (ref) => LedgerRepository(ref.watch(databaseProvider), clock: ref.watch(clockProvider)),
);

final planRepoProvider = Provider<PlanRepository>(
  (ref) => PlanRepository(ref.watch(databaseProvider), ref.watch(ledgerRepoProvider), clock: ref.watch(clockProvider)),
);

final workRepoProvider = Provider<WorkRepository>(
  (ref) => WorkRepository(ref.watch(databaseProvider), clock: ref.watch(clockProvider)),
);

final fxClientProvider = Provider<FrankfurterClient>((ref) => FrankfurterClient(ref.watch(httpClientProvider)));

final fxRepoProvider = Provider<FxRepository>(
  (ref) => FxRepository(ref.watch(databaseProvider), ref.watch(fxClientProvider), clock: ref.watch(clockProvider)),
);

final settingsRepoProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(ref.watch(databaseProvider), clock: ref.watch(clockProvider)),
);

final taxRepoProvider = Provider<TaxRepository>(
  (ref) => TaxRepository(ref.watch(databaseProvider), clock: ref.watch(clockProvider)),
);

final tripRepoProvider = Provider<TripRepository>(
  (ref) => TripRepository(ref.watch(databaseProvider), ref.watch(ledgerRepoProvider), clock: ref.watch(clockProvider)),
);

class DataVersion extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final dataVersionProvider = NotifierProvider<DataVersion, int>(DataVersion.new);

final todayProvider = Provider<LocalDate>((ref) {
  ref.watch(dataVersionProvider);
  return ref.watch(clockProvider).todayTokyo();
});

class TabIndex extends Notifier<int> {
  @override
  int build() => 0;

  void go(int index) => state = index;
}

final tabIndexProvider = NotifierProvider<TabIndex, int>(TabIndex.new);

/// 알바 탭에서 보고 있는 주의 월요일(null이면 이번 주). + 버튼도 같은 주를 쓴다.
class WorkMonday extends Notifier<LocalDate?> {
  @override
  LocalDate? build() => null;

  void set(LocalDate monday) => state = monday;
}

final workMondayProvider = NotifierProvider<WorkMonday, LocalDate?>(WorkMonday.new);

/// 가계부에서 보고 있는 달(1일). null이면 이번 달. 가계부 + 버튼이 그 달이 비었는지 보려고 같이 읽는다.
class LedgerMonth extends Notifier<LocalDate?> {
  @override
  LocalDate? build() => null;

  void set(LocalDate month) => state = month;
}

final ledgerMonthProvider = NotifierProvider<LedgerMonth, LocalDate?>(LedgerMonth.new);

class HideAmounts extends Notifier<bool> {
  @override
  bool build() => false;

  void toggle() => state = !state;
}

final hideAmountsProvider = NotifierProvider<HideAmounts, bool>(HideAmounts.new);

final onboardedProvider = FutureProvider<bool>((ref) async {
  ref.watch(dataVersionProvider);
  final ledger = ref.watch(ledgerRepoProvider);
  return await ledger.isOnboarded() || await ledger.hasAnyWallet();
});

final walletsProvider = FutureProvider<List<AccountBalance>>((ref) async {
  ref.watch(dataVersionProvider);
  return ref.watch(ledgerRepoProvider).walletBalances();
});

final overviewProvider = FutureProvider<PlanOverview>((ref) async {
  ref.watch(dataVersionProvider);
  return ref.watch(planRepoProvider).overview();
});

final monthLedgerProvider = FutureProvider.family<MonthLedger, LocalDate>((ref, month) async {
  ref.watch(dataVersionProvider);
  return ref.watch(ledgerRepoProvider).month(month);
});

final jobsProvider = FutureProvider<List<Job>>((ref) async {
  ref.watch(dataVersionProvider);
  return ref.watch(workRepoProvider).jobs();
});

class WorkWeek {
  const WorkWeek(this.monday, this.shifts, this.jobs, this.summary);

  final LocalDate monday;
  final List<Shift> shifts;
  final List<Job> jobs;
  final WorkWindowSummary summary;

  Job? job(String id) => jobs.where((j) => j.id == id).firstOrNull;
}

/// 월요일부터 7개 달력일(도쿄 기준).
final workWeekProvider = FutureProvider.family<WorkWeek, LocalDate>((ref, monday) async {
  ref.watch(dataVersionProvider);
  final repo = ref.watch(workRepoProvider);
  final end = monday.addDays(7);
  final shifts = await repo.shiftsBetween(monday, end);
  return WorkWeek(monday, shifts, await repo.jobs(), WorkWindowSummary(monday, end, shifts));
});

/// 엔→원 환율. 원화 지갑·재무계획·'이런 일이 생기면'·여행 환전 계산은 늘 이것을 쓴다.
final fxViewProvider = FutureProvider<FxView>((ref) async {
  ref.watch(dataVersionProvider);
  return ref.watch(fxRepoProvider).view();
});

/// 환율 화면에서 엔화와 견줄 통화(설정, 기본 원화). 설정을 읽기 전에는 원화.
final fxQuoteProvider = Provider<Currency>(
  (ref) => ref.watch(settingsProvider.select((s) => s.value?.fxQuote ?? Currency.krw)),
);

/// 환율 화면에서 고른 통화의 환율. 환율 화면과 홈의 환율 줄·환산이 쓴다.
final fxQuoteViewProvider = FutureProvider<FxView>((ref) async {
  ref.watch(dataVersionProvider);
  final settings = ref.watch(settingsRepoProvider);
  final repo = ref.watch(fxRepoProvider);
  return repo.view(quote: (await settings.load()).fxQuote);
});

final settingsProvider = FutureProvider<AppSettings>((ref) async {
  ref.watch(dataVersionProvider);
  return ref.watch(settingsRepoProvider).load();
});

/// 화면 언어. 설정을 읽기 전에는 한국어.
final languageProvider = Provider<Lang>(
  (ref) => Lang.fromCode(ref.watch(settingsProvider.select((s) => s.value?.language))),
);

/// 언어를 저장하고 모든 화면·계산 문구를 새 언어로 다시 만든다.
Future<void> changeLanguage(WidgetRef ref, Lang lang) async {
  setLang(lang);
  await ref.read(settingsRepoProvider).setLanguage(lang.name);
  ref.read(dataVersionProvider.notifier).bump();
}

/// 세금 탭에서 보고 있는 연도(기본: 1~3월이면 지난해).
class TaxYear extends Notifier<int?> {
  @override
  int? build() => null;

  void set(int year) => state = year;
}

final taxYearProvider = NotifierProvider<TaxYear, int?>(TaxYear.new);

final taxOverviewProvider = FutureProvider<TaxOverview>((ref) async {
  ref.watch(dataVersionProvider);
  final today = ref.watch(todayProvider);
  final year = ref.watch(taxYearProvider) ?? defaultTaxYear(today);
  return buildTaxOverview(
    year: year,
    today: today,
    settings: await ref.watch(settingsRepoProvider).load(),
    slips: await ref.watch(taxRepoProvider).year(year),
  );
});

final vacationsProvider = FutureProvider<List<Vacation>>((ref) async {
  ref.watch(dataVersionProvider);
  return ref.watch(workRepoProvider).vacations();
});

/// 알바 탭의 규칙 판정 묶음: 근무허가 28시간·방학 8시간, 이번 달 가산 포함 급여, 최저임금.
class WorkRulesView {
  const WorkRulesView({
    required this.today,
    required this.permit,
    required this.report,
    required this.vacations,
    required this.pay,
    required this.longDays,
  });

  final LocalDate today;
  final WorkPermit? permit;
  final PermitReport report;
  final List<Vacation> vacations;

  /// 시급을 넣은 근무처별 이번 달 실제 근무 급여.
  final List<(Job, PayEstimate)> pay;

  /// 여러 근무처를 합쳐 하루 8시간을 넘은 날(이번 달).
  final List<(LocalDate, int)> longDays;
}

final workRulesProvider = FutureProvider<WorkRulesView>((ref) async {
  ref.watch(dataVersionProvider);
  final today = ref.watch(todayProvider);
  final repo = ref.watch(workRepoProvider);
  // 28일 전부터 2주 뒤까지 끝나는 7일 창을 본다(창이 시작하는 6일 전 근무까지 읽음).
  final shifts = await repo.shiftsBetween(today.addDays(-35), today.addDays(15));
  final vacations = await repo.vacations();
  final jobs = await repo.jobs();
  final settings = await ref.watch(settingsRepoProvider).load();
  final month = today.firstOfMonth;
  final next = month.addMonthsClamped(1);
  final monthShifts = shifts.where((s) => !s.workDate.isBefore(month) && s.workDate.isBefore(next)).toList();
  return WorkRulesView(
    today: today,
    permit: settings.workPermit,
    report: permitReport(
      shifts: shifts,
      vacations: vacations,
      today: today,
      from: today.addDays(-27),
      to: today.addDays(14),
    ),
    vacations: vacations,
    pay: [
      for (final j in jobs)
        if (j.hourlyWage != null)
          (j, premiumPay(shifts: monthShifts.where((s) => s.jobId == j.id), hourlyWage: j.hourlyWage!)),
    ],
    longDays: multiJobLongDays(monthShifts),
  );
});

/// 여행자 화면 묶음. 여행이 없으면 [trip]이 null이고 나머지는 비어 있다.
class TravelView {
  const TravelView({
    required this.today,
    required this.trip,
    required this.budget,
    required this.marketRate,
    required this.lots,
    required this.categories,
    required this.unconverted,
    required this.taxFree,
  });

  final LocalDate today;
  final Trip? trip;
  final TripBudget? budget;

  /// 최근 기준환율 관측(100엔당 원은 [FxObservation.per100]).
  final FxObservation? marketRate;

  /// 여행 시작 90일 전부터 마지막 날까지의 원화 → 엔화 환전.
  final List<ExchangeLot> lots;

  /// 여행 기간 분류별 지출(통화별).
  final List<CategoryTotal> categories;

  /// 환율이 없어 엔화 예산에 넣지 못한 다른 통화 지출.
  final Map<Currency, int> unconverted;
  final TaxFreeSummary taxFree;

  /// 내가 실제로 바꾼 평균(100엔당 원).
  Rational? get averageRate => averageKrwPer100Jpy(lots);
}

final travelViewProvider = FutureProvider<TravelView>((ref) async {
  ref.watch(dataVersionProvider);
  final today = ref.watch(todayProvider);
  final repo = ref.watch(tripRepoProvider);
  final settings = await ref.watch(settingsRepoProvider).load();
  final fx = await ref.watch(fxRepoProvider).view();
  final trips = await repo.trips();
  final active = settings.activeTripId;
  final trip = trips.where((t) => t.id == active).firstOrNull ?? trips.firstOrNull;
  if (trip == null) {
    return TravelView(
      today: today,
      trip: null,
      budget: null,
      marketRate: fx.latest,
      lots: const [],
      categories: const [],
      unconverted: const {},
      taxFree: const TaxFreeSummary([]),
    );
  }
  final lots = await repo.krwToJpyLots(trip.start.addDays(-90), trip.end);
  final average = averageKrwPer100Jpy(lots);
  // 원화로 낸 지출은 기준환율(없으면 내가 바꾼 평균)로 엔화로 바꿔 예산에 넣는다.
  final krwRate = fx.latest?.per100 ?? average;
  final byDay = await repo.expensesByDay(trip.start, trip.end);
  final spentByDay = <LocalDate, int>{};
  final unconverted = <Currency, int>{};
  byDay.forEach((day, amounts) {
    amounts.forEach((currency, amount) {
      if (currency == Currency.jpy) {
        spentByDay[day] = (spentByDay[day] ?? 0) + amount;
      } else if (currency == Currency.krw && krwRate != null) {
        spentByDay[day] = (spentByDay[day] ?? 0) + krwToJpy(amount, krwRate);
      } else {
        unconverted[currency] = (unconverted[currency] ?? 0) + amount;
      }
    });
  });
  return TravelView(
    today: today,
    trip: trip,
    budget: tripBudget(trip: trip, today: today, spentByDay: spentByDay),
    marketRate: fx.latest,
    lots: lots,
    categories: await ref
        .watch(ledgerRepoProvider)
        .categoryTotals(from: trip.start, toExclusive: trip.end.addDays(1), income: false),
    unconverted: unconverted,
    taxFree: TaxFreeSummary(groupTaxFree(await repo.taxFreePurchases(trip.id))),
  );
});

/// 재무계획의 예상 생활비: 지역 평균(지금 물가)과 내 기록(1년 뒤).
class LivingCostView {
  const LivingCostView({
    required this.region,
    required this.regionChosen,
    required this.survey,
    required this.history,
    required this.months,
  });

  final LivingRegion region;

  /// 사용자가 지역을 직접 골랐는지(아니면 사는 곳으로 짐작한 기본값).
  final bool regionChosen;
  final LivingCostEstimate<SurveyItem> survey;
  final LivingCostEstimate<Category>? history;

  /// 내 기록에서 평균을 낸 달.
  final List<LocalDate> months;
}

final livingCostProvider = FutureProvider<LivingCostView>((ref) async {
  ref.watch(dataVersionProvider);
  final today = ref.watch(todayProvider);
  final settings = await ref.watch(settingsRepoProvider).load();
  final chosen = LivingRegion.fromCode(settings.livingRegion);
  // 고르지 않았으면 세금 기본 정보에서 고른 23구가 있으면 도쿄, 없으면 전국 평균.
  final region = chosen ?? (settings.wardNow != null ? LivingRegion.tokyo : LivingRegion.national);
  final ledger = ref.watch(ledgerRepoProvider);
  final months = historyMonths(today: today, firstExpense: await ledger.firstExpenseDate());
  final totals = months.isEmpty
      ? const <Category, int>{}
      : await ledger.expenseByCategory(from: months.first, toExclusive: months.last.addMonthsClamped(1));
  return LivingCostView(
    region: region,
    regionChosen: chosen != null,
    survey: surveyEstimate(region),
    history: historyEstimate(totals, months.length),
    months: months,
  );
});

final budgetRepoProvider = Provider<BudgetRepository>(
  (ref) => BudgetRepository(ref.watch(databaseProvider), clock: ref.watch(clockProvider)),
);

/// 파일 내보내기·가져오기(테스트에서는 가짜로 바꾼다).
final fileGatewayProvider = Provider<FileGateway>((ref) => const PlatformFileGateway());

final backupServiceProvider = Provider<BackupService>(
  (ref) => BackupService(
    ref.watch(databaseProvider),
    clock: ref.watch(clockProvider),
    ledgerHash: ref.watch(ledgerRepoProvider).ledgerHash,
  ),
);

final budgetsProvider = FutureProvider<Map<Category, int>>((ref) async {
  ref.watch(dataVersionProvider);
  return ref.watch(budgetRepoProvider).budgets();
});

/// 기간 [from, to) 보고서(엔화 합계·분류별 예산).
final periodReportProvider = FutureProvider.family<PeriodReport, (LocalDate, LocalDate)>((ref, range) async {
  ref.watch(dataVersionProvider);
  final budgets = await ref.watch(budgetsProvider.future);
  return ref.watch(ledgerRepoProvider).report(from: range.$1, toExclusive: range.$2, budgets: budgets);
});

final reportProvider = FutureProvider.family<PeriodReport, ReportRange>(
  (ref, range) async => ref.watch(periodReportProvider(range.bounds(ref.watch(todayProvider))).future),
);

/// 환율 기간 차트용 관측(엔→통화, [days]일 전부터 오늘까지). 받을 게 있으면 받아 두고,
/// 실패하면 저장된 관측만 보여 준다.
final fxHistoryProvider = FutureProvider.family<List<FxObservation>, (Currency, int)>((ref, arg) async {
  final (quote, days) = arg;
  ref.watch(dataVersionProvider);
  final repo = ref.watch(fxRepoProvider);
  final today = ref.watch(todayProvider);
  await repo.fetchHistory(days, quote: quote);
  return repo.history(today.addDays(-days), today, quote: quote);
});

final scenarioRepoProvider = Provider<ScenarioRepository>(
  (ref) => ScenarioRepository(
    ref.watch(databaseProvider),
    plans: ref.watch(planRepoProvider),
    work: ref.watch(workRepoProvider),
    fx: ref.watch(fxRepoProvider),
    settings: ref.watch(settingsRepoProvider),
    clock: ref.watch(clockProvider),
  ),
);

/// 재무계획 '이런 일이 생기면'에서 고치고 있는 조건. 바꿀 때마다 설정에 저장하고,
/// 가계부·근무·예정에는 아무것도 쓰지 않는다. 복원한 뒤에는 다시 읽는다(invalidate).
class ScenarioDraft extends AsyncNotifier<List<ScenarioCondition>> {
  @override
  Future<List<ScenarioCondition>> build() => ref.watch(scenarioRepoProvider).draft();

  List<ScenarioCondition> get _now => state.value ?? const [];

  Future<void> replace(List<ScenarioCondition> next) async {
    state = AsyncData(List.unmodifiable(next));
    await ref.read(scenarioRepoProvider).saveDraft(next);
  }

  /// 같은 id가 있으면 그 자리에서 바꾸고, 없으면 맨 뒤에 더한다.
  Future<void> put(ScenarioCondition c) {
    final list = [..._now];
    final i = list.indexWhere((x) => x.id == c.id);
    i < 0 ? list.add(c) : list[i] = c;
    return replace(list);
  }

  Future<void> toggle(String id, bool on) => replace([for (final c in _now) c.id == id ? c.withOn(on) : c]);

  Future<void> remove(String id) => replace([
    for (final c in _now)
      if (c.id != id) c,
  ]);
}

final scenarioDraftProvider = AsyncNotifierProvider<ScenarioDraft, List<ScenarioCondition>>(ScenarioDraft.new);

/// 시뮬레이션 입력(기본 예측·예정·근무처·넣어 둔 근무·지금 환율).
final scenarioInputProvider = FutureProvider<ScenarioInput>((ref) async {
  ref.watch(dataVersionProvider);
  final overview = await ref.watch(overviewProvider.future);
  return ref.watch(scenarioRepoProvider).input(overview: overview);
});

/// 원래 계획에 켠 조건을 씌운 결과. 원장에는 쓰지 않는다. 조건을 바꾸면 같은 프레임에서 다시
/// 계산하고, 입력을 다시 읽는 동안에는 이전 입력으로 계산한 값을 그대로 둔다. 아직 못 읽었으면 null.
final scenarioProvider = Provider<ScenarioOutcome?>((ref) {
  final input = ref.watch(scenarioInputProvider).value;
  final conditions = ref.watch(scenarioDraftProvider).value;
  if (input == null || conditions == null) return null;
  return simulate(input, conditions);
});

/// 이름을 붙여 저장한 상황(최근 것부터).
final savedScenariosProvider = FutureProvider<List<SavedScenario>>((ref) async {
  ref.watch(dataVersionProvider);
  return ref.watch(scenarioRepoProvider).saved();
});
