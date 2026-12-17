import 'package:material_ui/material_ui.dart';

import 'web_fonts.dart';

// YenMate 디자인 기준(2판): 밝은 회청색 바탕, 흰 면은 화면의 주인공 영역에만, 채운 파란 버튼은 한 작업 영역에 하나,
// 입금·완료만 민트색. 화면마다 가장 먼저 읽히는 굵은 숫자 하나, 고정폭 숫자, 곡률이 이어지는 모서리.
// 색을 고른 이유와 대비 계산은 docs/design/DESIGN_SYSTEM.md에 있다.

/// 안내·표시의 성격. 색만으로 뜻을 전하지 않도록 늘 아이콘이나 글자와 함께 쓴다.
enum Tone {
  /// 괜찮음·완료.
  ok,

  /// 주의(한도에 가까움, 확인 필요).
  warn,

  /// 부족·초과·오류.
  danger,

  /// 참고 정보.
  info,

  /// 보통.
  neutral,

  /// 꺼짐·해당 없음.
  off,
}

/// 화면 색. 밝은 화면과 어두운 화면을 따로 골랐다(자동 반전이 아님).
/// 글자에 쓰는 색은 모두 page·paper·sunken 위에서 4.5:1 이상이다.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.page,
    required this.paper,
    required this.sunken,
    required this.ink,
    required this.subInk,
    required this.line,
    required this.lineStrong,
    required this.brand,
    required this.onBrand,
    required this.brandSoft,
    required this.onBrandSoft,
    required this.income,
    required this.incomeSoft,
    required this.danger,
    required this.dangerSoft,
    required this.warn,
    required this.warnInk,
    required this.warnSoft,
    required this.info,
    required this.infoSoft,
    required this.focus,
    required this.track,
  });

  /// 화면 바탕.
  final Color page;

  /// 카드·시트·입력칸.
  final Color paper;

  /// 들어간 면: 분할 버튼·칩 바탕, 진행 막대 바탕, 아이콘 동그라미.
  final Color sunken;

  /// 본문 글자. 지출 금액도 이 색이다(빨강은 부족·초과에만).
  final Color ink;

  /// 보조 글자: 날짜, 설명, 단위.
  final Color subInk;

  /// 꾸밈 선: 카드 안 구분선. 글자나 조작 테두리에는 쓰지 않는다. 카드에는 테두리를 두지 않는다.
  final Color line;

  /// 조작 테두리: 입력칸, 분할 버튼, 칩. 바탕과 3:1 이상.
  final Color lineStrong;

  /// 대표색: 주 버튼, 선택된 탭, 진행 막대.
  final Color brand;
  final Color onBrand;
  final Color brandSoft;
  final Color onBrandSoft;

  /// 수입(+).
  final Color income;
  final Color incomeSoft;

  /// 부족·초과·오류.
  final Color danger;
  final Color dangerSoft;

  /// 주의 표시용 막대·점·아이콘(글자가 아닌 것). 글자는 [warnInk].
  final Color warn;
  final Color warnInk;
  final Color warnSoft;

  final Color info;
  final Color infoSoft;

  /// 키보드 초점 표시.
  final Color focus;

  /// 진행 막대의 바탕(채운 부분은 [toneAccent]).
  final Color track;

  static const light = AppColors(
    page: Color(0xFFF4F7FB),
    paper: Color(0xFFFFFFFF),
    sunken: Color(0xFFEBF0F6),
    ink: Color(0xFF152238),
    subInk: Color(0xFF54657C),
    line: Color(0xFFE5EAF1),
    lineStrong: Color(0xFF7C8BA1),
    brand: Color(0xFF1860E6),
    onBrand: Color(0xFFFFFFFF),
    brandSoft: Color(0xFFEAF2FF),
    onBrandSoft: Color(0xFF1450C2),
    income: Color(0xFF087965),
    incomeSoft: Color(0xFFDEF8EF),
    danger: Color(0xFFBF3447),
    dangerSoft: Color(0xFFFBEAEC),
    warn: Color(0xFFB26800),
    warnInk: Color(0xFF955000),
    warnSoft: Color(0xFFFFF0DD),
    info: Color(0xFF2B5D9E),
    infoSoft: Color(0xFFE8F0FA),
    focus: Color(0xFF1860E6),
    track: Color(0xFFDCE7F9),
  );

  static const dark = AppColors(
    page: Color(0xFF0F1521),
    paper: Color(0xFF182131),
    sunken: Color(0xFF222D3F),
    ink: Color(0xFFE8EDF5),
    subInk: Color(0xFFA3AFC1),
    line: Color(0xFF263246),
    lineStrong: Color(0xFF6C7C94),
    brand: Color(0xFF82ACFF),
    onBrand: Color(0xFF0B1A38),
    brandSoft: Color(0xFF1C2D50),
    onBrandSoft: Color(0xFFD2E2FF),
    income: Color(0xFF4CCBAB),
    incomeSoft: Color(0xFF12302A),
    danger: Color(0xFFFF8F9D),
    dangerSoft: Color(0xFF3B1E26),
    warn: Color(0xFFE5A64C),
    warnInk: Color(0xFFEDB660),
    warnSoft: Color(0xFF352814),
    info: Color(0xFF9EC2F7),
    infoSoft: Color(0xFF1A2741),
    focus: Color(0xFFEDB660),
    track: Color(0xFF2A3A55),
  );

  static AppColors of(BuildContext context) => Theme.of(context).extension<AppColors>() ?? light;

  /// [tone]의 (바탕, 글자·아이콘) 색.
  (Color background, Color foreground) toneColors(Tone tone) => switch (tone) {
    Tone.ok => (incomeSoft, income),
    Tone.warn => (warnSoft, warnInk),
    Tone.danger => (dangerSoft, danger),
    Tone.info => (infoSoft, info),
    Tone.neutral => (sunken, ink),
    Tone.off => (sunken, subInk),
  };

  /// 막대·점처럼 글자가 아닌 표시에 쓰는 [tone]의 색.
  Color toneAccent(Tone tone) => switch (tone) {
    Tone.ok => brand,
    Tone.warn => warn,
    Tone.danger => danger,
    Tone.info => info,
    Tone.neutral => subInk,
    Tone.off => lineStrong,
  };

  @override
  AppColors copyWith({
    Color? page,
    Color? paper,
    Color? sunken,
    Color? ink,
    Color? subInk,
    Color? line,
    Color? lineStrong,
    Color? brand,
    Color? onBrand,
    Color? brandSoft,
    Color? onBrandSoft,
    Color? income,
    Color? incomeSoft,
    Color? danger,
    Color? dangerSoft,
    Color? warn,
    Color? warnInk,
    Color? warnSoft,
    Color? info,
    Color? infoSoft,
    Color? focus,
    Color? track,
  }) => AppColors(
    page: page ?? this.page,
    paper: paper ?? this.paper,
    sunken: sunken ?? this.sunken,
    ink: ink ?? this.ink,
    subInk: subInk ?? this.subInk,
    line: line ?? this.line,
    lineStrong: lineStrong ?? this.lineStrong,
    brand: brand ?? this.brand,
    onBrand: onBrand ?? this.onBrand,
    brandSoft: brandSoft ?? this.brandSoft,
    onBrandSoft: onBrandSoft ?? this.onBrandSoft,
    income: income ?? this.income,
    incomeSoft: incomeSoft ?? this.incomeSoft,
    danger: danger ?? this.danger,
    dangerSoft: dangerSoft ?? this.dangerSoft,
    warn: warn ?? this.warn,
    warnInk: warnInk ?? this.warnInk,
    warnSoft: warnSoft ?? this.warnSoft,
    info: info ?? this.info,
    infoSoft: infoSoft ?? this.infoSoft,
    focus: focus ?? this.focus,
    track: track ?? this.track,
  );

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      page: l(page, other.page),
      paper: l(paper, other.paper),
      sunken: l(sunken, other.sunken),
      ink: l(ink, other.ink),
      subInk: l(subInk, other.subInk),
      line: l(line, other.line),
      lineStrong: l(lineStrong, other.lineStrong),
      brand: l(brand, other.brand),
      onBrand: l(onBrand, other.onBrand),
      brandSoft: l(brandSoft, other.brandSoft),
      onBrandSoft: l(onBrandSoft, other.onBrandSoft),
      income: l(income, other.income),
      incomeSoft: l(incomeSoft, other.incomeSoft),
      danger: l(danger, other.danger),
      dangerSoft: l(dangerSoft, other.dangerSoft),
      warn: l(warn, other.warn),
      warnInk: l(warnInk, other.warnInk),
      warnSoft: l(warnSoft, other.warnSoft),
      info: l(info, other.info),
      infoSoft: l(infoSoft, other.infoSoft),
      focus: l(focus, other.focus),
      track: l(track, other.track),
    );
  }
}

extension AppThemeContext on BuildContext {
  AppColors get colors => AppColors.of(this);
  TextTheme get textStyles => Theme.of(this).textTheme;
}

/// 간격: 4·8·12·16·20·24·32만 쓴다(xxs·xxl은 예전 화면과 맞추는 예외).
abstract final class Space {
  static const xxs = 2.0;
  static const xs = 4.0;
  static const s = 8.0;
  static const sm = 12.0;
  static const m = 16.0;
  static const l = 24.0;
  static const xl = 32.0;
  static const xxl = 48.0;

  static const ml = 20.0;

  /// 화면 좌우 여백(휴대폰).
  static const side = 16.0;

  /// 흰 면 안쪽 여백.
  static const card = 20.0;

  /// 카드 모서리([Radii.card]와 같다).
  static const radius = Radii.card;
}

/// 모서리 둥글기. 카드·버튼·시트는 [smooth]로 곡률이 이어지는 모서리(초타원)를 쓴다.
abstract final class Radii {
  static const small = 8.0;

  /// 입력칸·버튼·분할 버튼.
  static const control = 14.0;

  /// 흰 면(대표 영역·카드).
  static const card = 18.0;

  /// 아래에서 올라오는 시트·대화상자.
  static const sheet = 24.0;
}

/// 곡률이 이어지는 모서리(초타원). iPhone 화면·앱 아이콘처럼 직선에서 곡선으로 끊김 없이 넘어간다.
RoundedSuperellipseBorder smooth(double radius, {BorderSide side = BorderSide.none}) =>
    RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(radius), side: side);

/// 누를 수 있는 것의 최소 크기.
const double minTouch = 48;

/// 움직임. 짧고 감속하는 곡선 하나만 쓴다. 기기에서 동작 줄이기를 켜면 움직이지 않는다.
abstract final class Motion {
  /// 눌림.
  static const fast = Duration(milliseconds: 120);

  /// 시트·화면 전환.
  static const standard = Duration(milliseconds: 200);
  static const slow = Duration(milliseconds: 250);
  static const curve = Curves.easeOutCubic;

  /// Android '애니메이션 삭제'와 iOS '동작 줄이기'.
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) == true || MediaQuery.maybeReduceMotionOf(context) == true;

  /// 동작 줄이기가 켜져 있으면 0.
  static Duration of(BuildContext context, [Duration duration = standard]) =>
      reduced(context) ? Duration.zero : duration;
}

const tabularFigures = [FontFeature.tabularFigures()];

/// 화면마다 하나뿐인 주인공 숫자(지금 쓸 수 있는 돈 등). 36–40, 굵기 750.
const TextStyle heroAmountStyle = TextStyle(
  fontSize: 40,
  fontWeight: FontWeight.w700,
  fontVariations: [FontVariation.weight(750)],
  letterSpacing: -1.6,
  height: 1.2,
  fontFeatures: tabularFigures,
);

/// 구역 안의 대표 금액(이번 달 지출 등).
const TextStyle amountStyle = TextStyle(
  fontSize: 26,
  fontWeight: FontWeight.w700,
  fontVariations: [FontVariation.weight(750)],
  letterSpacing: -1.0,
  height: 1.25,
  fontFeatures: tabularFigures,
);

/// 요약 줄의 금액(학비 납부 후 예상 등).
const TextStyle amountMediumStyle = TextStyle(
  fontSize: 21,
  fontWeight: FontWeight.w700,
  letterSpacing: -0.5,
  height: 1.3,
  fontFeatures: tabularFigures,
);

/// 목록 행의 금액.
const TextStyle rowAmountStyle = TextStyle(fontSize: 16, fontWeight: FontWeight.w600, fontFeatures: tabularFigures);

/// 자릿수를 맞추는 숫자(크기·굵기는 그대로).
const TextStyle numberStyle = TextStyle(fontFeatures: tabularFigures);

/// [fonts]는 웹에서만 정한다(web_fonts.dart). 휴대폰 앱은 기기 글꼴.
ThemeData buildTheme(Brightness brightness, {AppFonts fonts = (family: null, fallback: null)}) {
  final dark = brightness == Brightness.dark;
  final c = dark ? AppColors.dark : AppColors.light;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: c.brand,
    onPrimary: c.onBrand,
    primaryContainer: c.brandSoft,
    onPrimaryContainer: c.onBrandSoft,
    secondary: c.brand,
    onSecondary: c.onBrand,
    secondaryContainer: c.brandSoft,
    onSecondaryContainer: c.onBrandSoft,
    tertiary: c.info,
    onTertiary: dark ? c.page : c.paper,
    tertiaryContainer: c.infoSoft,
    onTertiaryContainer: c.info,
    error: c.danger,
    onError: dark ? c.page : c.paper,
    errorContainer: c.dangerSoft,
    onErrorContainer: c.danger,
    surface: c.page,
    onSurface: c.ink,
    onSurfaceVariant: c.subInk,
    surfaceDim: c.sunken,
    surfaceBright: c.paper,
    surfaceContainerLowest: c.paper,
    surfaceContainerLow: c.paper,
    surfaceContainer: c.paper,
    surfaceContainerHigh: c.paper,
    surfaceContainerHighest: c.sunken,
    outline: c.lineStrong,
    outlineVariant: c.line,
    shadow: Colors.black,
    scrim: Colors.black,
    inverseSurface: c.ink,
    onInverseSurface: c.page,
    inversePrimary: dark ? AppColors.light.brand : AppColors.dark.brand,
    surfaceTint: Colors.transparent,
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: brightness,
    scaffoldBackgroundColor: c.page,
    canvasColor: c.page,
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    splashFactory: InkRipple.splashFactory,
    fontFamily: fonts.family,
    fontFamilyFallback: fonts.fallback,
    extensions: [c],
  );

  // 버튼·앱바·대화상자 글자는 바탕 글꼴을 물려받지 않아 글꼴을 직접 넣는다(웹에서 □로 깨지지 않게).
  TextStyle font(double size, FontWeight weight, {Color? color, double letterSpacing = 0, double? height}) => TextStyle(
    fontSize: size,
    fontWeight: weight,
    color: color,
    letterSpacing: letterSpacing,
    height: height,
    fontFamily: fonts.family,
    fontFamilyFallback: fonts.fallback,
  );

  // 한글·일본어는 자간을 벌리면 성글어 보여, Material 기본 자간(본문 +0.25~0.5)을 0 아래로 둔다.
  // 큰 제목 26/1.3, 구역 18/1.4, 본문 16/1.5, 설명 14/1.5.
  final t = base.textTheme.apply(bodyColor: c.ink, displayColor: c.ink);
  TextStyle? size(TextStyle? s, double fontSize, FontWeight weight, {double ls = 0, double? h, Color? color}) =>
      s?.copyWith(fontSize: fontSize, fontWeight: weight, letterSpacing: ls, height: h, color: color);
  final textTheme = t.copyWith(
    displaySmall: size(t.displaySmall, 34, FontWeight.w700, ls: -1.2, h: 1.2),
    headlineMedium: size(t.headlineMedium, 26, FontWeight.w700, ls: -1.0, h: 1.3),
    headlineSmall: size(t.headlineSmall, 22, FontWeight.w700, ls: -0.7, h: 1.3),
    titleLarge: size(t.titleLarge, 20, FontWeight.w700, ls: -0.5, h: 1.35),
    titleMedium: size(t.titleMedium, 18, FontWeight.w700, ls: -0.5, h: 1.4),
    titleSmall: size(t.titleSmall, 16, FontWeight.w600, ls: -0.2, h: 1.45),
    bodyLarge: size(t.bodyLarge, 16, FontWeight.w400, ls: -0.2, h: 1.5),
    bodyMedium: size(t.bodyMedium, 16, FontWeight.w400, ls: -0.2, h: 1.5),
    bodySmall: size(t.bodySmall, 14, FontWeight.w400, ls: -0.1, h: 1.5, color: c.subInk),
    labelLarge: size(t.labelLarge, 16, FontWeight.w600, ls: -0.2, h: 1.25),
    labelMedium: size(t.labelMedium, 14, FontWeight.w600, ls: -0.1, h: 1.3),
    labelSmall: size(t.labelSmall, 12, FontWeight.w500, h: 1.3),
  );

  OutlineInputBorder outline(Color color, [double width = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(Radii.control),
    borderSide: BorderSide(color: color, width: width),
  );
  final controlShape = smooth(Radii.control);
  // 칩 바탕: 본문색을 옅게 깐 면. 회백색 바탕 위에서도 흰 카드 위에서도 보인다(테두리 없이).
  final fill = c.ink.withValues(alpha: dark ? 0.10 : 0.06);
  final buttonShape = smooth(Radii.control);

  return base.copyWith(
    textTheme: textTheme,
    appBarTheme: AppBarTheme(
      backgroundColor: c.page,
      foregroundColor: c.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: font(18, FontWeight.w700, color: c.ink, letterSpacing: -0.5),
    ),
    cardTheme: CardThemeData(
      color: c.paper,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      shape: smooth(Radii.card),
    ),
    dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 52),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        textStyle: font(16, FontWeight.w600),
        shape: buttonShape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, minTouch),
        foregroundColor: c.ink,
        side: BorderSide(color: c.lineStrong),
        textStyle: font(15, FontWeight.w600),
        shape: buttonShape,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(minTouch, minTouch),
        foregroundColor: c.brand,
        textStyle: font(15, FontWeight.w600),
        shape: controlShape,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size(minTouch, minTouch))),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: c.brand,
      foregroundColor: c.onBrand,
      elevation: 2,
      focusElevation: 2,
      hoverElevation: 3,
      highlightElevation: 2,
      shape: const StadiumBorder(),
      extendedTextStyle: font(16, FontWeight.w600),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: c.paper,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: outline(c.lineStrong),
      enabledBorder: outline(c.lineStrong),
      focusedBorder: outline(c.brand, 2),
      errorBorder: outline(c.danger),
      focusedErrorBorder: outline(c.danger, 2),
      disabledBorder: outline(c.line),
      hintStyle: TextStyle(color: c.subInk),
      helperStyle: TextStyle(color: c.subInk, fontSize: 13, height: 1.45),
      errorStyle: TextStyle(color: c.danger, fontSize: 13, height: 1.45),
      prefixIconColor: c.subInk,
      suffixIconColor: c.subInk,
      helperMaxLines: 3,
      errorMaxLines: 3,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      // 칩과 같은 말투: 테두리 없는 옅은 면, 고른 칸만 파란색으로 채운다.
      style: SegmentedButton.styleFrom(
        backgroundColor: fill,
        foregroundColor: c.ink,
        selectedBackgroundColor: c.brand,
        selectedForegroundColor: c.onBrand,
        side: BorderSide.none,
        minimumSize: const Size(0, minTouch),
        textStyle: font(14, FontWeight.w600),
        // 분할 버튼은 칸 사이 선을 직사각형 기준으로 그려서 보통 둥근 모서리를 둔다.
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.control)),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: fill,
      selectedColor: c.brand,
      checkmarkColor: c.onBrand,
      // M3 칩은 테마 labelStyle을 기본값과 합치지 않는다. 색을 빼면 흰 글자가 되므로 상태별 색을 꼭 준다.
      labelStyle: font(
        14,
        FontWeight.w600,
        color: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? c.subInk
              : states.contains(WidgetState.selected)
              ? c.onBrand
              : c.ink,
        ),
      ),
      // 테두리 없이 면으로 구분한다. 고른 칩은 파란색으로 채워 고르지 않은 칩과 3:1 넘게 차이 난다.
      side: BorderSide.none,
      shape: const StadiumBorder(),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: c.subInk,
      titleTextStyle: font(16, FontWeight.w500, color: c.ink, height: 1.4),
      subtitleTextStyle: font(14, FontWeight.w400, color: c.subInk, height: 1.45),
    ),
    expansionTileTheme: ExpansionTileThemeData(
      shape: const Border(),
      collapsedShape: const Border(),
      iconColor: c.subInk,
      collapsedIconColor: c.subInk,
      textColor: c.ink,
      collapsedTextColor: c.ink,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.paper,
      modalBackgroundColor: c.paper,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      modalElevation: 0,
      showDragHandle: true,
      dragHandleColor: c.lineStrong,
      dragHandleSize: const Size(36, 4),
      clipBehavior: Clip.antiAlias,
      constraints: const BoxConstraints(maxWidth: 640),
      shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.sheet))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.paper,
      surfaceTintColor: Colors.transparent,
      shape: smooth(Radii.sheet),
      titleTextStyle: font(19, FontWeight.w700, color: c.ink, letterSpacing: -0.3, height: 1.35),
      contentTextStyle: font(15, FontWeight.w400, color: c.ink, height: 1.5),
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: c.paper,
      surfaceTintColor: Colors.transparent,
      headerForegroundColor: c.ink,
      todayBorder: BorderSide(color: c.brand),
      shape: smooth(Radii.sheet),
    ),
    timePickerTheme: TimePickerThemeData(backgroundColor: c.paper, shape: smooth(Radii.sheet)),
    popupMenuTheme: PopupMenuThemeData(
      color: c.paper,
      surfaceTintColor: Colors.transparent,
      shape: smooth(Radii.control, side: BorderSide(color: c.line)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.ink,
      contentTextStyle: font(15, FontWeight.w500, color: c.page, height: 1.4),
      actionTextColor: dark ? AppColors.light.brand : AppColors.dark.brand,
      shape: smooth(Radii.control),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: c.brand, linearTrackColor: c.track),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: c.brand,
      selectionColor: c.brand.withValues(alpha: 0.25),
      selectionHandleColor: c.brand,
    ),
    focusColor: c.focus.withValues(alpha: 0.25),
  );
}
