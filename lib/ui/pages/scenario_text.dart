import '../../domain/forecast.dart';
import '../../domain/ledger.dart';
import '../../domain/local_date.dart';
import '../../domain/money.dart';
import '../../domain/rational.dart';
import '../../domain/scenario.dart';
import '../../domain/worktime.dart';
import '../../i18n/i18n.dart';
import '../format.dart';

/// "4월 20일에 학비를 내면 3만 엔이 부족해요." [amount]는 이미 글자로 바꾼 금액(숨김 포함).
/// 재무계획 첫 카드와 '이런 일이 생기면'이 같은 문장을 쓴다.
String shortfallSentence({required String date, required String amount, String? cause, CashEventSource? source}) {
  final args = {'date': date, 'amount': amount, 'josa2': josa(amount, '이', '가')};
  if (cause == null) return tr('{date}에 {amount}{josa2} 부족해져요.', args);
  if (source == CashEventSource.tuition) {
    return tr('{date}에 {cause}{josa} 내면 {amount}{josa2} 부족해요.', {
      ...args,
      'cause': cause,
      'josa': josa(cause, '을', '를'),
    });
  }
  return tr('{date}에 {cause}{josa} 나가면 {amount}{josa2} 부족해요.', {
    ...args,
    'cause': cause,
    'josa': josa(cause, '이', '가'),
  });
}

/// '이런 일이 생기면'의 조건 종류(화면에서 고르는 단위).
enum ScenarioKind {
  fx,
  shift,
  income,
  expense,
  pause,
  cost,
  tuition;

  static ScenarioKind of(ScenarioCondition c) => switch (c) {
    FxCondition() => fx,
    ShiftCondition() => shift,
    IncomeCondition() => income,
    ExpenseCondition() => expense,
    PauseCondition() => pause,
    CostCondition() => cost,
    TuitionCondition() => tuition,
  };

  String get title => switch (this) {
    fx => tr('환율이 바뀌면'),
    shift => tr('알바를 하루 더·덜 하면'),
    income => tr('장학금·지원금이 바뀌면'),
    expense => tr('큰 지출이 생기면'),
    pause => tr('알바를 쉬면'),
    cost => tr('월세·생활비가 바뀌면'),
    tuition => tr('학비 일정이 바뀌면'),
  };
}

/// '이런 일이 생기면' 화면의 문장. 계산은 하지 않고 도메인 결과를 읽기 쉬운 말로 옮긴다.
class ScenarioWords {
  const ScenarioWords({required this.input, required this.today, required this.hidden});

  final ScenarioInput input;
  final LocalDate today;

  /// 금액 숨김이 켜져 있으면 금액 자리를 가린다(날짜·환율은 보인다).
  final bool hidden;

  String money(int v, [Currency c = Currency.jpy]) => hidden ? maskedMoney(c) : formatMoneyWords(v, c);
  String day(LocalDate d) => fmtDate(d, today: today, weekday: false);
  String month(LocalDate m) => m.year == today.year ? fmtMonthName(m) : fmtMonth(m);

  String jobName(String id) => input.job(id)?.name ?? tr('지운 근무처');
  String flowTitle(String id) => input.flow(id)?.title ?? tr('처리했거나 뺀 예정');

  /// 조건 제목. 알바는 더·덜을 나눠 말한다.
  String title(ScenarioCondition c) => switch (c) {
    ShiftCondition(more: true) => tr('알바를 하루 더 하면'),
    ShiftCondition() => tr('알바를 하루 덜 하면'),
    _ => ScenarioKind.of(c).title,
  };

  /// "5% 내려감"·"5% 오름".
  String change(Rational percent) => percent.isZero
      ? tr('그대로')
      : percent.isNegative
      ? tr('{p}% 내려감', {'p': fmtPercentNumber(percent)})
      : tr('{p}% 오름', {'p': fmtPercentNumber(percent)});

  /// 조건 한 줄 요약(넣은 값 그대로).
  String summary(ScenarioCondition c) => switch (c) {
    FxCondition() => _fx(c),
    ShiftCondition(:final jobId, :final date, :final minutes) => tr('{job} · {date} · {hours}', {
      'job': jobName(jobId),
      'date': day(date),
      'hours': formatMinutes(minutes),
    }),
    PauseCondition(:final jobId, :final start, :final end) => tr('{job} · {from} ~ {to}', {
      'job': jobName(jobId),
      'from': day(start),
      'to': day(end),
    }),
    CostCondition() => _cost(c),
    IncomeCondition() => _income(c),
    TuitionCondition() => _tuition(c),
    ExpenseCondition(:final name, :final amount, :final currency, :final date) => tr('{name} · {amount} · {date}', {
      'name': name,
      'amount': money(amount, currency),
      'date': day(date),
    }),
  };

  String _fx(FxCondition c) {
    final base = input.basePer100;
    if (base == null) {
      final what = c.percent != null
          ? tr('환율 {change}', {'change': change(c.percent!)})
          : tr('100엔 {rate}', {'rate': fmtRate(c.targetPer100!)});
      return tr('{what} · {date}부터', {'what': what, 'date': day(c.from)});
    }
    return tr('100엔 {from} → {to} ({change}) · {date}부터', {
      'from': fmtRate(base),
      'to': fmtRate(c.assumedPer100(base)),
      'change': change(c.percentFrom(base)),
      'date': day(c.from),
    });
  }

  String _cost(CostCondition c) {
    final up = c.amount != null ? c.amount! > 0 : c.percent!.isPositive;
    final value = c.amount != null ? money(c.amount!.abs()) : '${fmtPercentNumber(c.percent!)}%';
    final when = c.monthly
        ? tr('{month}부터 매달', {'month': month(c.month)})
        : tr('{month} 한 번', {'month': month(c.month)});
    final args = {'category': c.category.label, 'value': value, 'when': when};
    return up ? tr('{category} {value} 늘어요 · {when}', args) : tr('{category} {value} 줄어요 · {when}', args);
  }

  String _income(IncomeCondition c) => [
    flowTitle(c.occurrenceId),
    if (c.cut case final cut?) tr('{amount} 줄어요', {'amount': money(cut, c.cutCurrency)}),
    if (c.delayTo case final to?) tr('{date}에 들어와요', {'date': day(to)}),
  ].join(' · ');

  String _tuition(TuitionCondition c) {
    final f = input.flow(c.occurrenceId);
    return [
      flowTitle(c.occurrenceId),
      if (c.dueDate case final d?) f == null ? tr('{date}에 내요', {'date': day(d)}) : '${day(f.date)} → ${day(d)}',
      if (c.amount case final a?) f == null ? money(a) : '${money(f.remaining)} → ${money(a)}',
    ].join(' · ');
  }

  /// 계산에 넣은 뒤 이 조건 때문에 달라진 것(엔진 결과 그대로). 할 말이 없으면 null.
  String? effect(ConditionResult r) {
    if (!r.applied || r.changes.isEmpty) return null;
    final c = r.condition;
    switch (c) {
      case ShiftCondition(:final more):
        final args = {'pay': money(r.net.abs()), 'date': day(r.payDate!)};
        return more ? tr('{pay} 더 · {date} 급여에 들어와요', args) : tr('{pay} 덜 · {date} 급여에서 빠져요', args);
      case PauseCondition():
        final dates = {for (final x in r.changes) x.afterDate}.toList()..sort((a, b) => a.compareTo(b));
        return tr('기본급 {pay} 덜 · {dates} 급여에서 빠져요', {'pay': money(r.net.abs()), 'dates': dates.map(day).join(', ')});
      case CostCondition():
        final net = r.net;
        if (net == 0) return null;
        return net < 0
            ? tr('모두 {amount} 더 나가요', {'amount': money(-net)})
            : tr('모두 {amount} 덜 나가요', {'amount': money(net)});
      case IncomeCondition():
        final x = r.changes.first;
        if (x.before == x.after) return null;
        return '${money(x.before)} → ${money(x.after)}';
      case ExpenseCondition(:final currency):
        if (currency == Currency.jpy) return null;
        return tr('엔화로 {amount}', {'amount': money(-r.changes.first.after)});
      case FxCondition() || TuitionCondition():
        return null;
    }
  }

  /// 계산에 넣지 못한 까닭과 할 일.
  String missing(ConditionResult r) {
    final c = r.condition;
    final job = switch (c) {
      ShiftCondition(:final jobId) || PauseCondition(:final jobId) => jobName(jobId),
      _ => '',
    };
    return switch (r.missing!) {
      ScenarioMissing.fxRate => tr('환율이 없어서 계산하지 못했어요. 환율을 불러오거나 직접 넣어 주세요.'),
      ScenarioMissing.job => tr('이 근무처를 지워서 계산하지 못했어요. 다른 근무처를 고르거나 조건을 지워 주세요.'),
      ScenarioMissing.wage => tr('{job}에 시급이 없어요. 시급을 넣으면 계산해요.', {'job': job}),
      ScenarioMissing.payDay => tr('{job}에 급여일이 없어요. 급여일을 넣으면 언제 들어오는지 계산해요.', {'job': job}),
      ScenarioMissing.salaryPlan => tr('{date}에 줄일 {job} 급여 예정이 없어요. 급여 예정을 먼저 넣어 주세요.', {
        'date': day(r.missingDate!),
        'job': job,
      }),
      ScenarioMissing.noShifts => tr('이 기간에 넣어 둔 {job} 근무가 없어요. 근무를 먼저 넣으면 빠지는 급여를 계산해요.', {'job': job}),
      ScenarioMissing.costPlan => tr('그때 {category} 예정 지출이 없어요. 늘어나는 금액으로 넣거나, 예정 지출을 먼저 넣어 주세요.', {
        'category': (c as CostCondition).category.label,
      }),
      ScenarioMissing.target => tr('고른 예정을 이미 처리했거나 뺐어요. 다시 고르거나 조건을 지워 주세요.'),
    };
  }

  /// 두 조건이 같은 것을 바꿀 때: 나중에 넣은 조건을 고치라고 알려 준다.
  String conflict(ScenarioConflict x) {
    final t = x.target;
    final detail = summary(x.second);
    final what = switch (t.kind) {
      ScenarioTargetKind.fx => null,
      ScenarioTargetKind.work => tr('{date} {job} 근무', {'date': day(t.date!), 'job': jobName(t.ref!)}),
      ScenarioTargetKind.cost => tr('{month} {category}', {
        'month': month(t.date!),
        'category': Category.values.where((c) => c.code == t.ref).firstOrNull?.label ?? '',
      }),
      ScenarioTargetKind.plan => tr('{title} 예정', {'title': flowTitle(t.ref!)}),
    };
    if (what == null) {
      return tr('환율 조건이 두 개라 계산을 멈췄어요. 나중에 넣은 조건({detail})을 고치거나 꺼 주세요.', {'detail': detail});
    }
    return tr('두 조건이 모두 {what}{josa} 바꿔서 계산을 멈췄어요. 나중에 넣은 조건({detail})을 고치거나 꺼 주세요.', {
      'what': what,
      'josa': josa(what, '을', '를'),
      'detail': detail,
    });
  }

  /// 결과 첫 줄: 가장 크게 달라지는 것.
  String headline(ScenarioOutcome o) {
    if (o.conflicts.isNotEmpty) return tr('조건이 겹쳐서 계산하지 않았어요.');
    if (!o.conditions.any((c) => c.on)) return tr('켠 조건이 없어요. 원래 계획 그대로예요.');
    if (!o.results.any((r) => r.applied)) return tr('넣은 조건을 계산할 수 없어요. 조건 아래 안내를 확인해 주세요.');
    return switch (o.headline) {
      ShortfallAppears h => _appears(h),
      ShortfallGone(:final lowest) => tr('부족한 날이 없어져요. 가장 적을 때도 {amount}{josa} 남아요.', {
        'amount': money(lowest),
        'josa': josa(money(lowest), '이', '가'),
      }),
      ShortfallChanges(:final before, :final after) => _shortfall(before, after),
      KrwChanges h => _krw(h),
      FxNoEffect h =>
        h.enoughYen
            ? tr('환율이 바뀌어도 이 계획은 그대로예요. 가진 엔화로 충분해서 원화를 새로 바꿀 일이 없어요.')
            : tr('환율이 바뀌어도 원화로 준비할 돈은 그대로예요. 돈이 모자라는 날이 {date}보다 앞이에요.', {'date': day(h.from)}),
      FocusChanges h => _focus(h, o.before.focus),
      LaterThanFocus h => _later(h),
      NoChange() => tr('켠 조건으로는 달라지는 게 없어요.'),
    };
  }

  String _appears(ShortfallAppears h) =>
      shortfallSentence(date: day(h.date), amount: money(h.deficit), cause: h.cause, source: h.causeSource);

  String _shortfall(int before, int after) {
    final args = {'before': money(before), 'after': money(after), 'josa': josa(money(after), '으로', '로')};
    return after < before
        ? tr('모자라는 돈이 {before}에서 {after}{josa} 줄어요.', args)
        : tr('모자라는 돈이 {before}에서 {after}{josa} 늘어요.', args);
  }

  String _krw(KrwChanges h) {
    final yen = money(h.yen);
    final what = h.cause != null && h.causeAmount == h.yen
        ? tr('{cause} {yen}{josa}', {'cause': h.cause, 'yen': yen, 'josa': josa(yen, '을', '를')})
        : tr('모자라는 {yen}{josa}', {'yen': yen, 'josa': josa(yen, '을', '를')});
    final to = fmtRate(h.toPer100);
    final args = {
      'from': fmtRate(h.fromPer100),
      'to': to,
      'josa': josa(to, '이', '가'),
      'what': what,
      'krw': money((h.after - h.before).abs(), Currency.krw),
    };
    return h.after < h.before
        ? tr('100엔이 {from}에서 {to}{josa} 되면, {what} 준비하는 데 원화가 {krw} 덜 들어요.', args)
        : tr('100엔이 {from}에서 {to}{josa} 되면, {what} 준비하는 데 원화가 {krw} 더 들어요.', args);
  }

  String _focus(FocusChanges h, FocusPayment? before) {
    final f = h.focus;
    final left = h.after >= 0
        ? tr('{amount} 남아요', {'amount': money(h.after)})
        : tr('{amount} 모자라요', {'amount': money(-h.after)});
    if (before != null && before.date != f.date) {
      final date = day(f.date);
      return tr('{label} 내는 날이 {date}{josa} 바뀌어요. 내고 나면 {left}.', {
        'label': f.label,
        'date': date,
        'josa': josa(date, '으로', '로'),
        'left': left,
      });
    }
    final diff = h.after - h.before;
    final args = {'date': day(f.date), 'label': f.label, 'amount': money(diff.abs())};
    return diff > 0
        ? tr('{date} {label} 내고 나면 {amount} 더 남아요.', args)
        : tr('{date} {label} 내고 나면 {amount} 덜 남아요.', args);
  }

  String _later(LaterThanFocus h) {
    final a = money(h.amount);
    final obj = {'amount': a, 'josa': josa(a, '을', '를')};
    final subj = {'amount': a, 'josa': josa(a, '이', '가')};
    final what = switch (h.kind) {
      LaterKind.earnMore => tr('{amount}{josa} 더 벌어요.', obj),
      LaterKind.earnLess => tr('{amount}{josa} 덜 벌어요.', obj),
      LaterKind.receiveMore => tr('{amount}{josa} 더 받아요.', obj),
      LaterKind.receiveLess => tr('{amount}{josa} 덜 받아요.', obj),
      LaterKind.spendMore => tr('{amount}{josa} 더 나가요.', subj),
      LaterKind.spendLess => tr('{amount}{josa} 덜 나가요.', subj),
      LaterKind.moved => tr('날짜만 바뀌어요.'),
    };
    final date = day(h.date);
    final dateJosa = josa(date, '이라', '라'); // i18n-ok: 조사
    final args = {'date': date, 'josa': dateJosa, 'focus': day(h.focus.date), 'label': h.focus.label};
    final why = switch ((h.kind, h.focusShort)) {
      (LaterKind.earnMore || LaterKind.earnLess, true) => tr('급여일이 {date}{josa} {focus} {label} 부족액은 그대로예요.', args),
      (LaterKind.earnMore || LaterKind.earnLess, false) => tr(
        '급여일이 {date}{josa} {focus} {label} 낸 뒤 남는 돈은 그대로예요.',
        args,
      ),
      (LaterKind.receiveMore || LaterKind.receiveLess, true) => tr(
        '입금일이 {date}{josa} {focus} {label} 부족액은 그대로예요.',
        args,
      ),
      (LaterKind.receiveMore || LaterKind.receiveLess, false) => tr(
        '입금일이 {date}{josa} {focus} {label} 낸 뒤 남는 돈은 그대로예요.',
        args,
      ),
      (LaterKind.spendMore || LaterKind.spendLess, true) => tr('나가는 날이 {date}{josa} {focus} {label} 부족액은 그대로예요.', args),
      (LaterKind.spendMore || LaterKind.spendLess, false) => tr(
        '나가는 날이 {date}{josa} {focus} {label} 낸 뒤 남는 돈은 그대로예요.',
        args,
      ),
      (LaterKind.moved, true) => tr('바뀐 날짜가 {date}{josa} {focus} {label} 부족액은 그대로예요.', args),
      (LaterKind.moved, false) => tr('바뀐 날짜가 {date}{josa} {focus} {label} 낸 뒤 남는 돈은 그대로예요.', args),
    };
    return '$what $why';
  }
}
