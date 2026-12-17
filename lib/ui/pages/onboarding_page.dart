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
import '../layout.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/fields.dart';
import '../widgets/storage_notice.dart';
import 'backup_page.dart';

/// 시작: 어떻게 지내는지 고르기(가운데 최대 520) →
/// 유학: 지금 몇 엔이 있는지(큰 금액 먼저, 지갑 이름은 기본값) → 학비 목표 → 홈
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
    // 비워 두면 '잔액 미입력' 지갑으로 만든다(0엔과 다르다). 0엔도 넣을 수 있다.
    if (_jpyAmount.text.trim().isNotEmpty) {
      final p = parseAmountInput(_jpyAmount.text, Currency.jpy, allowZero: true);
      if (!p.isOk) return setState(() => _error = p.error!);
      jpy = p.minor;
    }
    if (_withKrw && _krwAmount.text.trim().isNotEmpty) {
      final p = parseAmountInput(_krwAmount.text, Currency.krw, allowZero: true);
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
        openingMinor: jpy,
        key: '$_sessionKey:jpy',
      ),
      if (_withKrw)
        await ledger.createWallet(
          name: _krwName.text.trim().isEmpty ? tr('원화 지갑') : _krwName.text,
          type: AccountType.bank,
          currency: Currency.krw,
          openingMinor: krw,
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
    final text = theme.textTheme;
    Widget heading(String title) =>
        Semantics(container: true, header: true, child: Text(title, style: text.headlineMedium));

    final intro = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: FittedBox(fit: BoxFit.scaleDown, child: YenLogo()),
              ),
            ),
            _LanguageButton(onChanged: _chooseLanguage),
          ],
        ),
        const SizedBox(height: 28),
        heading(tr('일본에서 어떻게 지내세요?')),
        const SizedBox(height: Space.ml),
        _ModeCard(
          key: const ValueKey('onboarding-mode-student'),
          selected: !_travel,
          icon: Icons.school_outlined,
          title: tr('유학·생활'),
          body: tr('생활비와 학비, 알바 급여를 관리해요.'),
          onTap: () => _chooseMode(AppMode.student),
        ),
        const SizedBox(height: Space.sm),
        _ModeCard(
          key: const ValueKey('onboarding-mode-travel'),
          selected: _travel,
          icon: Icons.flight_outlined,
          title: tr('여행'),
          body: tr('하루 예산과 환전 금액을 확인해요.'),
          onTap: () => _chooseMode(AppMode.traveler),
        ),
        const SizedBox(height: Space.l),
        // 웹판은 브라우저 저장소의 한계를, 앱은 기기 저장을 한 줄로 알리고 자세한 내용은 접어 둔다.
        Text(
          showWebStorageNotes ? tr('이 브라우저에만 저장돼요. 사이트 데이터를 지우면 기록도 사라져요.') : tr('이 기기에만 저장돼요. 앱을 지우면 기록도 사라져요.'),
          key: ValueKey(showWebStorageNotes ? 'onboarding-web-storage' : 'onboarding-device-storage'),
          style: text.bodySmall,
        ),
        Disclosure(
          title: tr('저장 방식 보기'),
          toggleKey: const ValueKey('onboarding-storage-more'),
          children: [
            Text(tr('가입 없이 쓰고, 다른 기기와 자동으로 맞춰지지 않아요. 가끔 백업해 주세요. 환율을 받을 때는 통화와 날짜만 보내요.'), style: text.bodySmall),
          ],
        ),
        const SizedBox(height: Space.l),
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
          kind: AppButtonKind.neutral,
          expand: true,
          onPressed: () => openBackupPage(context),
        ),
      ],
    );

    // 지갑 단계: 큰 엔화 금액을 먼저, 지갑 이름은 기본값으로 채워 두고 고칠 수 있게.
    final walletStep = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading(tr('지금 몇 엔이 있나요?')),
        const SizedBox(height: Space.s),
        Text(tr('몰라도 괜찮아요. 나중에 입력할 수 있어요.'), style: text.bodySmall),
        const SizedBox(height: Space.ml),
        AmountField(
          fieldKey: const ValueKey('onboarding-jpy'),
          controller: _jpyAmount,
          currency: Currency.jpy,
          large: true,
          label: tr('지금 잔액'),
        ),
        const SizedBox(height: Space.m),
        Semantics(
          container: true,
          child: TextField(
            key: const ValueKey('onboarding-jpy-name'),
            controller: _jpyName,
            decoration: InputDecoration(labelText: tr('지갑 이름')),
          ),
        ),
        const SizedBox(height: Space.s),
        SwitchListTile(
          key: const ValueKey('onboarding-krw-switch'),
          contentPadding: EdgeInsets.zero,
          title: Text(tr('원화 지갑도 만들기')),
          subtitle: Text(_travel ? tr('원화에서 엔화로 바꾼 기록을 남기려면 켜세요') : tr('엔화 예상 잔액에는 포함되지 않아요')),
          value: _withKrw,
          onChanged: (v) => setState(() => _withKrw = v),
        ),
        if (_withKrw) ...[
          AmountField(
            fieldKey: const ValueKey('onboarding-krw'),
            controller: _krwAmount,
            currency: Currency.krw,
            label: tr('원화 잔액'),
          ),
          const SizedBox(height: Space.m),
          Semantics(
            container: true,
            child: TextField(
              controller: _krwName,
              decoration: InputDecoration(labelText: tr('원화 지갑 이름')),
            ),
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
        AppButton(
          key: const ValueKey('onboarding-skip-wallet'),
          label: tr('지갑 없이 둘러보기'),
          kind: AppButtonKind.text,
          expand: true,
          onPressed: _finish,
        ),
      ],
    );

    final steps = <Widget>[
      intro,
      if (_travel) ...[
        // 여행 1. 일정과 예산
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading(tr('여행 일정')),
            const SizedBox(height: Space.s),
            Text(tr('일본에 있는 날짜와 그동안 쓸 예산을 넣어요. 예산은 나중에 넣어도 돼요.'), style: text.bodySmall),
            const SizedBox(height: Space.ml),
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
            heading(tr('다음 학비')),
            const SizedBox(height: Space.s),
            Text(tr('납부일과 금액을 넣으면 그날 남는 돈과 모자란 돈을 계산해요.'), style: text.bodySmall),
            const SizedBox(height: Space.ml),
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
      child: LayoutBuilder(
        builder: (context, box) => ListView(
          // 온보딩과 입력 양식은 가운데 최대 520.
          padding: framePadding(box.maxWidth, Frame.form, top: Space.m, bottom: Space.xl),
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
                            Text('${_step + 1} / ${steps.length}', style: text.bodySmall?.merge(numberStyle)),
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
      ),
    );
  }
}

/// 첫 화면 오른쪽 위 언어 고르기: '한국어 ⌄'를 누르면 한국어·日本語·English.
class _LanguageButton extends StatelessWidget {
  const _LanguageButton({required this.onChanged});

  final ValueChanged<Lang> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return PopupMenuButton<Lang>(
      key: const ValueKey('onboarding-lang'),
      tooltip: tr('언어'),
      initialValue: currentLang,
      onSelected: onChanged,
      position: PopupMenuPosition.under,
      itemBuilder: (context) => [
        for (final l in Lang.values)
          CheckedPopupMenuItem<Lang>(
            key: ValueKey('onboarding-lang-${l.name}'),
            value: l,
            checked: l == currentLang,
            child: Text(l.nativeName),
          ),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: minTouch, minWidth: minTouch),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.s),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(currentLang.nativeName, style: context.textStyles.bodyMedium?.copyWith(color: c.subInk)),
              Icon(Icons.expand_more, size: 20, color: c.subInk),
            ],
          ),
        ),
      ),
    );
  }
}

/// 쓰는 방식 고르기. 고른 쪽은 파란 테두리·옅은 파란 바탕과 오른쪽 체크.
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
    // 고른 카드의 바탕: brandSoft보다 한 단계 옅은 파랑(#F1F7FF 근처). 어두운 화면은 brandSoft 그대로.
    final selectedBg = Theme.of(context).brightness == Brightness.light
        ? Color.lerp(c.brandSoft, c.paper, 0.4)!
        : c.brandSoft;
    return Semantics(
      container: true,
      inMutuallyExclusiveGroup: true,
      checked: selected,
      button: true,
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.fast),
        curve: Motion.curve,
        decoration: BoxDecoration(
          color: selected ? selectedBg : c.paper,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: selected ? c.brand : c.paper, width: 2),
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  ExcludeSemantics(child: Icon(icon, size: 24, color: c.subInk)),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        Text(body, style: text.bodySmall),
                      ],
                    ),
                  ),
                  const SizedBox(width: Space.s),
                  // 고르지 않은 카드는 자리만 둔다(카드 높이가 바뀌지 않게).
                  ExcludeSemantics(
                    child: Opacity(
                      opacity: selected ? 1 : 0,
                      child: Icon(Icons.check, color: c.brand),
                    ),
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
