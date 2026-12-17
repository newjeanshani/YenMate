import 'package:material_ui/material_ui.dart';

import '../../domain/local_date.dart';
import '../../domain/money.dart';
import '../../domain/worktime.dart';
import '../../i18n/i18n.dart';
import '../format.dart';
import '../layout.dart';
import '../theme.dart';
import 'common.dart';

/// 큰 금액 입력칸. 통화 정밀도에 맞는 키패드·쉼표를 쓴다.
class AmountField extends StatelessWidget {
  const AmountField({
    super.key,
    required this.controller,
    required this.currency,
    this.label,
    this.errorText,
    this.helperText,
    this.autofocus = false,
    this.large = false,
    this.onChanged,
    this.fieldKey,
  });

  final TextEditingController controller;
  final Currency currency;

  /// 거래 입력처럼 금액이 화면의 주인공일 때: 더 크게.
  final bool large;

  /// 비우면 '금액'.
  final String? label;
  final String? errorText;
  final String? helperText;
  final bool autofocus;
  final ValueChanged<String>? onChanged;
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) {
    // container: 입력칸이 하나뿐인 묶음에서는 Flutter가 둘레 제목·설명을 입력칸 이름에 합친다.
    // 따로 두어야 화면 읽기가 '학비, 입력칸'처럼 칸 이름만 읽는다.
    return Semantics(container: true, child: _field(context));
  }

  Widget _field(BuildContext context) {
    return TextField(
      key: fieldKey,
      controller: controller,
      autofocus: autofocus,
      onChanged: onChanged,
      keyboardType: TextInputType.numberWithOptions(decimal: currency.minorDigits > 0),
      inputFormatters: amountFormatters(currency),
      style: amountStyle.copyWith(fontSize: large ? 34 : 28, color: Theme.of(context).colorScheme.onSurface),
      decoration: InputDecoration(
        labelText: label ?? tr('금액'),
        hintText: large ? '0' : null,
        contentPadding: large ? const EdgeInsets.fromLTRB(16, 20, 16, 16) : null,
        suffixText: unitName(currency),
        suffixStyle: large ? Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w500) : null,
        errorText: errorText,
        helperText: helperText,
        helperMaxLines: 3,
        errorMaxLines: 3,
      ),
    );
  }
}

/// 날짜 선택 칸.
class DateField extends StatelessWidget {
  const DateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.first,
    this.last,
    this.today,
  });

  final String label;
  final LocalDate value;
  final ValueChanged<LocalDate> onChanged;
  final LocalDate? first;
  final LocalDate? last;
  final LocalDate? today;

  @override
  Widget build(BuildContext context) {
    return _PickerBox(
      label: label,
      text: fmtDate(value, today: today),
      icon: Icons.calendar_today_outlined,
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: DateTime(value.year, value.month, value.day),
          firstDate: first == null ? DateTime(2000) : DateTime(first!.year, first!.month, first!.day),
          lastDate: last == null ? DateTime(2100) : DateTime(last!.year, last!.month, last!.day),
        );
        if (picked != null) onChanged(LocalDate(picked.year, picked.month, picked.day));
      },
    );
  }
}

/// 24시간제 시각 선택 칸(분 단위, 0~1439).
class TimeField extends StatelessWidget {
  const TimeField({super.key, required this.label, required this.minuteOfDay, required this.onChanged, this.suffix});

  final String label;
  final int minuteOfDay;
  final ValueChanged<int> onChanged;
  final String? suffix;

  @override
  Widget build(BuildContext context) {
    final text = formatClock(minuteOfDay);
    return _PickerBox(
      label: label,
      text: suffix == null ? text : '$text $suffix',
      icon: Icons.schedule_outlined,
      onTap: () async {
        final picked = await showTimePicker(
          context: context,
          initialTime: TimeOfDay(hour: minuteOfDay ~/ 60, minute: minuteOfDay % 60),
          builder: (context, child) =>
              MediaQuery(data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!),
        );
        if (picked != null) onChanged(picked.hour * 60 + picked.minute);
      },
    );
  }
}

class _PickerBox extends StatelessWidget {
  const _PickerBox({required this.label, required this.text, required this.icon, required this.onTap});

  final String label;
  final String text;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // container: 둘레의 제목·입력칸과 한 칸으로 합쳐지지 않게 따로 둔다.
    // onTap: 안쪽 InkWell은 화면 읽기에서 가리므로 누르기 동작을 여기서 준다.
    return Semantics(
      container: true,
      button: true,
      label: '$label, $text',
      onTap: onTap,
      child: ExcludeSemantics(
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.control),
          onTap: onTap,
          child: InputDecorator(
            decoration: InputDecoration(labelText: label, suffixIcon: Icon(icon)),
            child: Text(text, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500).merge(numberStyle)),
          ),
        ),
      ),
    );
  }
}

/// 글자 입력칸(이름·메모 등). 금액은 [AmountField].
class AppTextField extends StatelessWidget {
  const AppTextField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.helperText,
    this.errorText,
    this.maxLines = 1,
    this.maxLength,
    this.keyboardType,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
    this.autofocus = false,
    this.fieldKey,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final String? helperText;
  final String? errorText;
  final int maxLines;
  final int? maxLength;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      child: TextField(
        key: fieldKey,
        controller: controller,
        autofocus: autofocus,
        maxLines: maxLines,
        minLines: 1,
        maxLength: maxLength,
        keyboardType: keyboardType,
        textInputAction: textInputAction,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        decoration: InputDecoration(labelText: label, hintText: hint, helperText: helperText, errorText: errorText),
      ),
    );
  }
}

/// 목록 검색칸: 옅은 바탕, 돋보기, 지우기 단추.
class SearchField extends StatelessWidget {
  const SearchField({super.key, required this.controller, required this.hint, required this.onChanged, this.fieldKey});

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final none = OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.control), borderSide: BorderSide.none);
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) => TextField(
        key: fieldKey,
        controller: controller,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: hint,
          fillColor: c.sunken,
          prefixIcon: const Icon(Icons.search),
          suffixIcon: value.text.isEmpty
              ? null
              : IconButton(
                  tooltip: tr('검색어 지우기'),
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                ),
          border: none,
          enabledBorder: none,
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(Radii.control),
            borderSide: BorderSide(color: c.brand, width: 2),
          ),
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
        ),
      ),
    );
  }
}

/// 선택 목록(드롭다운). 값이 바뀌면 다시 그려지도록 key에 값을 넣는다.
class Picker<T> extends StatelessWidget {
  const Picker({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.errorText,
    this.helperText,
  });

  final String label;
  final T? value;
  final List<(T, String)> items;
  final ValueChanged<T?> onChanged;
  final String? errorText;
  final String? helperText;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<T>(
      key: ValueKey('$label:$value:${items.length}'),
      initialValue: items.any((i) => i.$1 == value) ? value : null,
      isExpanded: true,
      decoration: InputDecoration(labelText: label, errorText: errorText, helperText: helperText, helperMaxLines: 3),
      items: [
        for (final (v, text) in items)
          DropdownMenuItem<T>(
            value: v,
            child: Text(text, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

/// 양식 하단의 저장 버튼(저장 중 중복 탭 잠금).
class SaveButton extends StatelessWidget {
  const SaveButton({super.key, required this.label, required this.onPressed, this.busy = false});

  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) => AppButton(label: label, onPressed: onPressed, busy: busy, expand: true);
}

/// 양식 페이지 공통 틀: 스크롤 본문 + 하단 고정 저장 버튼.
/// 열릴 때 이전 화면의 안내 메시지를 닫아 저장 버튼을 가리지 않게 한다.
class FormScaffold extends StatefulWidget {
  const FormScaffold({super.key, required this.title, required this.children, required this.bottom});

  final String title;
  final List<Widget> children;
  final Widget bottom;

  @override
  State<FormScaffold> createState() => _FormScaffoldState();
}

class _FormScaffoldState extends State<FormScaffold> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
        // 입력 양식은 넓은 창에서도 가운데 최대 520. 저장 버튼도 같은 폭에 맞춘다.
        child: LayoutBuilder(
          builder: (context, box) {
            final side = framePadding(box.maxWidth, Frame.form);
            return Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: side.copyWith(top: Space.s, bottom: Space.l),
                    children: [
                      for (final c in widget.children) ...[c, const SizedBox(height: Space.m)],
                    ],
                  ),
                ),
                Padding(
                  padding: side.copyWith(top: Space.s, bottom: Space.m),
                  child: widget.bottom,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
