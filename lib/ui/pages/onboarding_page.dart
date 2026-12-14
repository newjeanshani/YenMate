import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/ledger_repository.dart';
import '../../data/plan_repository.dart';
import '../../data/settings_repository.dart';
import '../../domain/ledger.dart';
import '../../domain/local_date.dart';
import '../../domain/money.dart';
import '../../state/providers.dart';
import '../i18n.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/fields.dart';
import '../widgets/storage_notice.dart';
import 'backup_page.dart';

/// 시작: 어떻게 쓰는지 고르기 →
/// 유학: 첫 지갑과 잔액(엔·원) → 학비 목표 → 홈
/// 여행: 여행 일정·예산 → 엔화 지갑 → 여행 홈. 모두 나중에 입력할 수 있다.
class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key});

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  int _step = 0;
  AppMode _mode = AppMode.student;
  final _sessionKey = newId();
  final _jpyName = TextEditingController(text: tr('엔화 지갑'));
  final _jpyAmount = TextEditingController();
  bool _withKrw = false;
  final _krwName = TextEditingController(text: tr('원화 지갑'));
  final _krwAmount = TextEditingController();
  final _tuitionAmount = TextEditingController();
  LocalDate? _tuitionDate;
  final _tripTitle = TextEditingController(text: tr('일본 여행'));
  final _tripBudget = TextEditingController();
  LocalDate? _tripStart;
  LocalDate? _tripEnd;
  String? _error;
  bool _busy = false;

  bool get _travel => _mode == AppMode.traveler;

  @override
  void dispose() {
    for (final c in [_jpyName, _jpyAmount, _krwName, _krwAmount, _tuitionAmount, _tripTitle, _tripBudget]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _chooseLanguage(Lang lang) async {
    await changeLanguage(ref, lang);
    if (!mounted) return;
    // 아직 손대지 않은 기본 이름은 새 언어로 바꾼다.
    _chooseMode(_mode);
    setState(() => _tripTitle.text = tr('일본 여행'));
  }

  void _chooseMode(AppMode mode) => setState(() {
    _mode = mode;
    _jpyName.text = mode == AppMode.traveler ? tr('엔화 현금') : tr('엔화 지갑');
    _krwName.text = mode == AppMode.traveler ? tr('원화 통장') : tr('원화 지갑');
  });

  Future<void> _saveWallets() async {
    int? jpy;
    int? krw;
    if (_jpyAmount.text.trim().isNotEmpty) {
      final p = parseAmountInput(_jpyAmount.text, Currency.jpy);
      if (!p.isOk) return setState(() => _error = p.error!);
      jpy = p.minor;
    }
    if (_withKrw && _krwAmount.text.trim().isNotEmpty) {
      final p = parseAmountInput(_krwAmount.text, Currency.krw);
      if (!p.isOk) return setState(() => _error = p.error!);
      krw = p.minor;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final ledger = ref.read(ledgerRepoProvider);
    final results = [
      await ledger.createWallet(
        name: _jpyName.text.trim().isEmpty ? tr('엔화 지갑') : _jpyName.text,
        type: _travel ? AccountType.cash : AccountType.bank,
        currency: Currency.jpy,
        openingMinor: jpy ?? 0,
        key: '$_sessionKey:jpy',
      ),
      if (_withKrw)
        await ledger.createWallet(
          name: _krwName.text.trim().isEmpty ? tr('원화 지갑') : _krwName.text,
          type: AccountType.bank,
          currency: Currency.krw,
          openingMinor: krw ?? 0,
          key: '$_sessionKey:krw',
        ),
    ];
    if (!mounted) return;
    setState(() => _busy = false);
    final failed = results.whereType<PostInvalid>().firstOrNull;
    if (failed != null) return setState(() => _error = failed.errors.map(tr).join('\n'));
    if (_travel) {
      await _finish();
    } else {
      setState(() => _step = 2);
    }
  }

  Future<void> _saveTuition() async {
    if (_tuitionAmount.text.trim().isNotEmpty) {
      final p = parseAmountInput(_tuitionAmount.text, Currency.jpy);
      if (!p.isOk) return setState(() => _error = p.error!);
      if (_tuitionDate == null) return setState(() => _error = tr('납부일을 골라 주세요'));
      setState(() => _busy = true);
      final r = await ref
          .read(planRepoProvider)
          .addPlan(
            kind: PlanKind.tuition,
            title: tr('학비'),
            amount: p.minor!,
            dueDate: _tuitionDate!,
            key: '$_sessionKey:tuition',
          );
      if (r is PostInvalid) {
        return setState(() {
          _busy = false;
          _error = r.errors.map(tr).join('\n');
        });
      }
    }
    await _finish();
  }

  Future<void> _saveTrip(LocalDate today) async {
    int? budget;
    if (_tripBudget.text.trim().isNotEmpty) {
      final p = parseAmountInput(_tripBudget.text, Currency.jpy);
      if (!p.isOk) return setState(() => _error = p.error!);
      budget = p.minor;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final (trip, errors) = await ref
        .read(tripRepoProvider)
        .addTrip(
          title: _tripTitle.text,
          start: _tripStart ?? today,
          end: _tripEnd ?? today.addDays(4),
          budgetJpy: budget,
          key: '$_sessionKey:trip',
        );
    if (trip != null) {
      await ref.read(settingsRepoProvider).setAll({
        SettingKey.mode: AppMode.traveler.name,
        SettingKey.activeTrip: trip.id,
      });
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (errors.isNotEmpty) {
        _error = errors.map(tr).join('\n');
      } else {
        _step = 2;
      }
    });
  }

  Future<void> _finish() async {
    await ref.read(settingsRepoProvider).set(SettingKey.mode, _mode.name);
    await ref.read(ledgerRepoProvider).markOnboarded();
    ref.read(tabIndexProvider.notifier).go(0);
    ref.read(dataVersionProvider.notifier).bump();
  }

  Widget _errorNote() => _error == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: Space.m),
          child: StatusNote(tone: Tone.warn, icon: Icons.error_outline, title: tr('다시 확인해 주세요'), body: _error),
        );

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final theme = Theme.of(context);
    final c = context.colors;
    final intro = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Space.l),
        Align(
          alignment: Alignment.centerRight,
          child: SegmentedButton<Lang>(
            key: const ValueKey('onboarding-lang'),
            showSelectedIcon: false,
            segments: [
              for (final l in Lang.values)
                ButtonSegment(
                  value: l,
                  label: Text(l.nativeName, key: ValueKey('onboarding-lang-${l.name}')),
                ),
            ],
            selected: {currentLang},
            onSelectionChanged: (s) => _chooseLanguage(s.first),
          ),
        ),
        const SizedBox(height: Space.l),
        Row(
          children: [
            ExcludeSemantics(
              child: Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: c.brand, borderRadius: BorderRadius.circular(Radii.control)),
                child: Text(
                  '¥',
                  style: theme.textTheme.titleLarge?.copyWith(color: c.onBrand, fontWeight: FontWeight.w800, height: 1),
                ),
              ),
            ),
            const SizedBox(width: Space.sm),
            Text('YenMate', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          ],
        ),
        const SizedBox(height: Space.l),
        Text(
          tr('일본에서 쓸 돈,\n미리 계산해 드려요.'),
          style: theme.textTheme.headlineSmall?.copyWith(fontSize: 26, height: 1.35, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: Space.xl),
        // 제목만 한 칸으로(위 소개 글과 섞여 읽히지 않게).
        Semantics(container: true, header: true, child: Text(tr('어떻게 쓰실 건가요?'), style: theme.textTheme.titleMedium)),
        const SizedBox(height: Space.sm),
        _ModeCard(
          key: const ValueKey('onboarding-mode-student'),
          selected: !_travel,
          icon: Icons.school_outlined,
          title: tr('일본에서 공부하며 지내요'),
          body: tr('학비 내는 날 돈이 모자라지 않은지, 알바 시간과 세금까지 챙겨요.'),
          onTap: () => _chooseMode(AppMode.student),
        ),
        const SizedBox(height: Space.s),
        _ModeCard(
          key: const ValueKey('onboarding-mode-travel'),
          selected: _travel,
          icon: Icons.luggage_outlined,
          title: tr('일본을 여행해요'),
          body: tr('하루에 얼마 써도 되는지, 환전과 면세까지 챙겨요.'),
          onTap: () => _chooseMode(AppMode.traveler),
        ),
        const SizedBox(height: Space.l),
        if (showWebStorageNotes)
          StatusNote(
            key: const ValueKey('onboarding-web-storage'),
            icon: Icons.lock_outline,
            title: tr('가입 없이 이 브라우저에만 저장돼요'),
            body: tr(
              '잔액·급여·학비는 이 브라우저 안에만 두고, 환율을 받을 때도 통화와 날짜만 보내요. 사이트 데이터를 지우면 기록도 지워지고 다른 기기와 맞춰지지 않으니, 가끔 백업해 두세요.',
            ),
          )
        else
          StatusNote(
            icon: Icons.lock_outline,
            title: tr('가입 없이 이 기기에만 저장돼요'),
            body: tr('잔액·급여·학비는 기기 안에만 두고, 환율을 받을 때도 통화와 날짜만 보내요.'),
          ),
        const SizedBox(height: Space.xl),
        AppButton(
          key: const ValueKey('onboarding-start'),
          label: tr('시작하기'),
          expand: true,
          onPressed: () => setState(() {
            _error = null;
            _step = 1;
          }),
        ),
        const SizedBox(height: Space.s),
        AppButton(
          key: const ValueKey('onboarding-restore'),
          label: tr('백업 파일로 이어서 쓰기'),
          kind: AppButtonKind.text,
          expand: true,
          onPressed: () => openBackupPage(context),
        ),
      ],
    );

    final walletStep = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(_travel ? tr('엔화는 어디에 두나요?') : tr('첫 지갑과 지금 잔액'), style: theme.textTheme.headlineSmall),
        const SizedBox(height: Space.s),
        Text(
          _travel ? tr('지금 가진 엔화를 넣어 두면 쓸 때마다 줄어드는 게 보여요. 모르면 비워 두세요.') : tr('잔액을 모르면 비워 두세요. 앱이 예시 금액을 넣지 않아요.'),
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: Space.l),
        Semantics(
          container: true,
          child: TextField(
            controller: _jpyName,
            decoration: InputDecoration(labelText: tr('엔화 지갑 이름')),
          ),
        ),
        const SizedBox(height: Space.m),
        AmountField(
          fieldKey: const ValueKey('onboarding-jpy'),
          controller: _jpyAmount,
          currency: Currency.jpy,
          label: tr('엔화 잔액'),
        ),
        SwitchListTile(
          key: const ValueKey('onboarding-krw-switch'),
          contentPadding: EdgeInsets.zero,
          title: Text(tr('원화 지갑도 만들기')),
          subtitle: Text(_travel ? tr('원화에서 엔화로 바꾼 기록을 남기려면 켜세요') : tr('한국 계좌 잔액(엔화 예측에는 넣지 않아요)')),
          value: _withKrw,
          onChanged: (v) => setState(() => _withKrw = v),
        ),
        if (_withKrw) ...[
          Semantics(
            container: true,
            child: TextField(
              controller: _krwName,
              decoration: InputDecoration(labelText: tr('원화 지갑 이름')),
            ),
          ),
          const SizedBox(height: Space.m),
          AmountField(
            fieldKey: const ValueKey('onboarding-krw'),
            controller: _krwAmount,
            currency: Currency.krw,
            label: tr('원화 잔액'),
          ),
        ],
        _errorNote(),
        const SizedBox(height: Space.l),
        SaveButton(
          key: ValueKey(_travel ? 'onboarding-travel-finish' : 'onboarding-wallet-next'),
          label: _travel ? tr('여행 시작') : tr('다음'),
          busy: _busy,
          onPressed: _saveWallets,
        ),
        const SizedBox(height: Space.xs),
        AppButton(label: tr('지갑 없이 둘러보기'), kind: AppButtonKind.text, expand: true, onPressed: _finish),
      ],
    );

    final steps = <Widget>[
      intro,
      if (_travel) ...[
        // 여행 1. 일정과 예산
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('여행 일정'), style: theme.textTheme.headlineSmall),
            const SizedBox(height: Space.s),
            Text(tr('일본에 있는 날짜와 그동안 쓸 예산을 넣어요. 예산은 나중에 넣어도 돼요.'), style: theme.textTheme.bodyMedium),
            const SizedBox(height: Space.l),
            Semantics(
              container: true,
              child: TextField(
                key: const ValueKey('onboarding-trip-title'),
                controller: _tripTitle,
                maxLength: 40,
                decoration: InputDecoration(labelText: tr('여행 이름')),
              ),
            ),
            DateField(
              label: tr('출발일(일본 도착)'),
              value: _tripStart ?? today,
              onChanged: (d) => setState(() {
                _tripStart = d;
                if ((_tripEnd ?? today.addDays(4)).isBefore(d)) _tripEnd = d;
              }),
            ),
            const SizedBox(height: Space.m),
            DateField(
              label: tr('돌아오는 날(일본 출국)'),
              value: _tripEnd ?? today.addDays(4),
              first: _tripStart ?? today,
              onChanged: (d) => setState(() => _tripEnd = d),
            ),
            const SizedBox(height: Space.m),
            AmountField(
              fieldKey: const ValueKey('onboarding-trip-budget'),
              controller: _tripBudget,
              currency: Currency.jpy,
              label: tr('일본에서 쓸 예산(선택)'),
              helperText: tr('항공권·미리 낸 숙소비는 빼고, 일본에서 쓸 돈만 넣어요.'),
            ),
            _errorNote(),
            const SizedBox(height: Space.l),
            SaveButton(
              key: const ValueKey('onboarding-trip-next'),
              label: tr('다음'),
              busy: _busy,
              onPressed: () => _saveTrip(today),
            ),
          ],
        ),
        // 여행 2. 엔화 지갑
        walletStep,
      ] else ...[
        // 유학 1. 첫 지갑
        walletStep,
        // 유학 2. 학비 목표
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('다음 학비'), style: theme.textTheme.headlineSmall),
            const SizedBox(height: Space.s),
            Text(tr('납부일과 금액을 넣으면 그날 남는 돈과 모자란 돈을 계산해요.'), style: theme.textTheme.bodyMedium),
            const SizedBox(height: Space.l),
            AmountField(
              fieldKey: const ValueKey('onboarding-tuition'),
              controller: _tuitionAmount,
              currency: Currency.jpy,
              label: tr('학비'),
            ),
            const SizedBox(height: Space.m),
            DateField(
              label: tr('납부일'),
              value: _tuitionDate ?? today.addDays(30),
              today: today,
              first: today,
              onChanged: (d) => setState(() => _tuitionDate = d),
            ),
            _errorNote(),
            const SizedBox(height: Space.l),
            SaveButton(
              key: const ValueKey('onboarding-finish'),
              label: tr('홈으로'),
              busy: _busy,
              onPressed: () {
                _tuitionDate ??= today.addDays(30);
                _saveTuition();
              },
            ),
            const SizedBox(height: Space.xs),
            AppButton(label: tr('나중에 입력'), kind: AppButtonKind.text, expand: true, onPressed: _finish),
          ],
        ),
      ],
    ];
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(Space.side, Space.l, Space.side, Space.xl),
        children: [
          if (_step > 0)
            Row(
              children: [
                // 저장하기 전 단계(방식 고르기)로만 돌아간다. 저장한 뒤에는 각 화면에서 고친다.
                if (_step == 1)
                  IconButton(
                    key: const ValueKey('onboarding-back'),
                    tooltip: tr('뒤로'),
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            _error = null;
                            _step = 0;
                          }),
                    icon: const Icon(Icons.arrow_back),
                  ),
                Expanded(
                  child: Semantics(
                    container: true,
                    label: tr('{total}단계 중 {step}단계', {'total': '${steps.length}', 'step': '${_step + 1}'}),
                    child: ExcludeSemantics(
                      child: Row(
                        children: [
                          Expanded(child: AppProgressBar(value: (_step + 1) / steps.length, height: 4)),
                          const SizedBox(width: Space.sm),
                          Text('${_step + 1} / ${steps.length}', style: theme.textTheme.bodySmall?.merge(numberStyle)),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          if (_step > 0) const SizedBox(height: Space.l),
          steps[_step],
        ],
      ),
    );
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({
    super.key,
    required this.selected,
    required this.icon,
    required this.title,
    required this.body,
    required this.onTap,
  });

  final bool selected;
  final IconData icon;
  final String title;
  final String body;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = context.textStyles;
    return Semantics(
      container: true,
      inMutuallyExclusiveGroup: true,
      checked: selected,
      button: true,
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.fast),
        curve: Motion.curve,
        decoration: BoxDecoration(
          color: selected ? c.brandSoft : c.paper,
          borderRadius: BorderRadius.circular(Radii.card),
          border: Border.all(color: selected ? c.brand : c.line, width: selected ? 2 : 1),
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(Radii.card),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              // 테두리가 두꺼워져도 글자가 밀리지 않게 안쪽 여백을 맞춘다.
              padding: EdgeInsets.all(selected ? 15 : 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconBadge(icon, size: 40, tone: selected ? Tone.ok : null),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                        const SizedBox(height: Space.xs),
                        Text(body, style: text.bodyMedium?.copyWith(color: c.subInk, height: 1.4)),
                      ],
                    ),
                  ),
                  const SizedBox(width: Space.s),
                  Icon(
                    selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                    color: selected ? c.brand : c.subInk,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
