import 'package:flutter/material.dart';

/// Shared verbatim by all thirteen approved Stitch tailwind-config blocks.
abstract final class BattleTokens {
  static const primary = Color(0xFF0D5B43);
  static const onPrimary = Color(0xFFFFFFFF);
  static const primaryDark = Color(0xFF084532);
  static const onPrimaryDark = Color(0xFFFFFFFF);
  static const primaryContainer = Color(0xFFE5F3EB);
  static const onPrimaryContainer = Color(0xFF084532);
  static const surface = Color(0xFFF8F6F0);
  static const onSurface = Color(0xFF15231E);
  static const surfaceCard = Color(0xFFFFFFFF);
  static const onSurfaceCard = Color(0xFF15231E);
  static const surfaceSubtle = Color(0xFFF1EFE8);
  static const onSurfaceSubtle = Color(0xFF636F6A);
  static const onSurfaceVariant = Color(0xFF68746F);
  static const outline = Color(0xFFE0E7E1);
  static const outlineStrong = Color(0xFFC5D1C8);
  static const accentGold = Color(0xFFD4A64A);
  static const onAccentGold = Color(0xFF15231E);
  static const accentGoldContainer = Color(0xFFFBF5E6);
  static const onAccentGoldContainer = Color(0xFF6E5014);
  static const success = Color(0xFF2E7D32);
  static const onSuccess = Color(0xFFFFFFFF);
  static const successContainer = Color(0xFFE8F5E9);
  static const onSuccessContainer = Color(0xFF1B5E20);
  static const error = Color(0xFFC94B4B);
  static const onError = Color(0xFFFFFFFF);
  static const errorContainer = Color(0xFFFDECEC);
  static const onErrorContainer = Color(0xFF7F2323);
  static const warning = Color(0xFFE9A23B);
  static const onWarning = Color(0xFF15231E);
  static const warningContainer = Color(0xFFFEF5E7);
  static const onWarningContainer = Color(0xFF734B0B);

  static const radiusSm = 8.0;
  static const radius = 12.0;
  static const radiusMd = 16.0;
  static const radiusLg = 20.0;
  static const radiusXl = 24.0;
  static const gutterXs = 4.0;
  static const gutterSm = 8.0;
  static const gutterMd = 16.0;
  static const gutterLg = 24.0;
  static const gutterXl = 32.0;
  static const section = 24.0;
  static const pageMargin = 16.0;
  static const maxContentWidth = 448.0;
  static const maxDialogWidth = 384.0;
  static const touchTarget = 48.0;
  static const actionHeight = 52.0;
  static const stateChange = Duration(milliseconds: 120);
  static const surfaceEnter = Duration(milliseconds: 240);
  static const surfaceExit = Duration(milliseconds: 160);
  static const stateCurve = Curves.easeOut;
  static const enterCurve = Cubic(.2, 0, 0, 1);
  static const exitCurve = Cubic(.3, 0, 1, 1);

  static Duration motion(BuildContext context, Duration duration) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;

  // Tailwind shadow-sm, shadow-md and shadow-xl; independent of global theme.
  static const shadowSm = [
    BoxShadow(color: Color(0x0D000000), offset: Offset(0, 1), blurRadius: 2),
  ];
  static const shadowMd = [
    BoxShadow(
      color: Color(0x1A000000),
      offset: Offset(0, 4),
      blurRadius: 6,
      spreadRadius: -1,
    ),
    BoxShadow(
      color: Color(0x1A000000),
      offset: Offset(0, 2),
      blurRadius: 4,
      spreadRadius: -2,
    ),
  ];
  static const shadowXl = [
    BoxShadow(
      color: Color(0x1A000000),
      offset: Offset(0, 20),
      blurRadius: 25,
      spreadRadius: -5,
    ),
    BoxShadow(
      color: Color(0x1A000000),
      offset: Offset(0, 8),
      blurRadius: 10,
      spreadRadius: -6,
    ),
  ];
}

abstract final class BattleText {
  static const displayFamily = 'BattleLora';
  static const bodyFamily = 'PlusJakartaSans';

  static TextStyle _style(
    double size,
    double line,
    int weight,
    double tracking, {
    bool serif = false,
  }) => TextStyle(
    fontFamily: serif ? displayFamily : bodyFamily,
    fontSize: size,
    height: line / size,
    fontWeight: FontWeight.values[weight ~/ 100 - 1],
    fontVariations: [FontVariation('wght', weight.toDouble())],
    letterSpacing: tracking,
    leadingDistribution: TextLeadingDistribution.even,
  );

  static final displayLg = _style(36, 44, 700, -.5, serif: true);
  static final displayMobile = _style(28, 36, 700, -.25, serif: true);
  static final headlineLg = _style(24, 32, 600, -.2, serif: true);
  static final headlineMd = _style(20, 28, 600, -.1, serif: true);
  static final titleLg = _style(18, 26, 700, 0);
  static final titleMd = _style(16, 24, 600, 0);
  static final bodyLg = _style(16, 24, 500, 0);
  static final bodyMd = _style(14, 21, 400, 0);
  static final labelLg = _style(15, 20, 600, .1);
  static final labelMd = _style(13, 18, 600, .2);
  static final labelSm = _style(11, 16, 600, .3);
}

enum BattleTone { neutral, primary, gold, success, error, warning }

/// Light values are approved; dark values are a documented accessibility adaptation.
class BattlePalette extends ThemeExtension<BattlePalette> {
  const BattlePalette({this.brightness = Brightness.light});
  final Brightness brightness;
  bool get isDark => brightness == Brightness.dark;
  Color _pick(Color light, int dark) => isDark ? Color(dark) : light;

  Color get primary => _pick(BattleTokens.primary, 0xFF94DABC);
  Color get onPrimary => _pick(BattleTokens.onPrimary, 0xFF10382A);
  Color get primaryDark => _pick(BattleTokens.primaryDark, 0xFFB1E8CE);
  Color get onPrimaryDark => onPrimary;
  Color get primaryContainer =>
      _pick(BattleTokens.primaryContainer, 0xFF1B4133);
  Color get onPrimaryContainer =>
      _pick(BattleTokens.onPrimaryContainer, 0xFFC3F1DA);
  Color get surface => _pick(BattleTokens.surface, 0xFF121B17);
  Color get onSurface => _pick(BattleTokens.onSurface, 0xFFEDF4EF);
  Color get surfaceCard => _pick(BattleTokens.surfaceCard, 0xFF1B2721);
  Color get onSurfaceCard => onSurface;
  Color get surfaceSubtle => _pick(BattleTokens.surfaceSubtle, 0xFF25332C);
  Color get onSurfaceSubtle => _pick(BattleTokens.onSurfaceSubtle, 0xFFBBCBC1);
  Color get onSurfaceVariant =>
      _pick(BattleTokens.onSurfaceVariant, 0xFFB6C7BD);
  Color get outline => _pick(BattleTokens.outline, 0xFF394B40);
  Color get outlineStrong => _pick(BattleTokens.outlineStrong, 0xFF61776A);
  Color get accentGold => _pick(BattleTokens.accentGold, 0xFFE5BD6A);
  Color get onAccentGold => _pick(BattleTokens.onAccentGold, 0xFF30230A);
  Color get accentGoldContainer =>
      _pick(BattleTokens.accentGoldContainer, 0xFF3B301B);
  Color get onAccentGoldContainer =>
      _pick(BattleTokens.onAccentGoldContainer, 0xFFF2D99E);
  Color get success => _pick(BattleTokens.success, 0xFF9DDAA1);
  Color get onSuccess => _pick(BattleTokens.onSuccess, 0xFF143A19);
  Color get successContainer =>
      _pick(BattleTokens.successContainer, 0xFF213C28);
  Color get onSuccessContainer =>
      _pick(BattleTokens.onSuccessContainer, 0xFFC4EDC7);
  Color get error => _pick(BattleTokens.error, 0xFFFFAFAF);
  Color get onError => _pick(BattleTokens.onError, 0xFF4C1414);
  Color get errorContainer => _pick(BattleTokens.errorContainer, 0xFF462627);
  Color get onErrorContainer =>
      _pick(BattleTokens.onErrorContainer, 0xFFFFD4D4);
  Color get warning => _pick(BattleTokens.warning, 0xFFF1BD6D);
  Color get onWarning => _pick(BattleTokens.onWarning, 0xFF36250A);
  Color get warningContainer =>
      _pick(BattleTokens.warningContainer, 0xFF42331D);
  Color get onWarningContainer =>
      _pick(BattleTokens.onWarningContainer, 0xFFF9DCA8);

  Color container(BattleTone tone) => switch (tone) {
    BattleTone.neutral => surfaceSubtle,
    BattleTone.primary => primaryContainer,
    BattleTone.gold => accentGoldContainer,
    BattleTone.success => successContainer,
    BattleTone.error => errorContainer,
    BattleTone.warning => warningContainer,
  };
  Color foreground(BattleTone tone) => switch (tone) {
    BattleTone.neutral => onSurfaceSubtle,
    BattleTone.primary => onPrimaryContainer,
    BattleTone.gold => onAccentGoldContainer,
    BattleTone.success => onSuccessContainer,
    BattleTone.error => onErrorContainer,
    BattleTone.warning => onWarningContainer,
  };
  Color accent(BattleTone tone) => switch (tone) {
    BattleTone.neutral => outline,
    BattleTone.primary => primary,
    BattleTone.gold => accentGold,
    BattleTone.success => success,
    BattleTone.error => error,
    BattleTone.warning => warning,
  };

  static BattlePalette of(BuildContext context) =>
      Theme.of(context).extension<BattlePalette>() ??
      BattlePalette(brightness: Theme.of(context).brightness);

  @override
  BattlePalette copyWith({Brightness? brightness}) =>
      BattlePalette(brightness: brightness ?? this.brightness);

  @override
  BattlePalette lerp(covariant BattlePalette? other, double t) =>
      other == null || t < .5 ? this : other;
}

/// Opt-in scope only. Phase 1 deliberately does not wrap the live BattleScreen.
class BattleTheme extends StatelessWidget {
  const BattleTheme({super.key, required this.child});
  final Widget child;

  static ThemeData data(ThemeData parent) {
    final p = BattlePalette(brightness: parent.brightness);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(BattleTokens.radiusMd),
    );
    final primaryButton = FilledButton.styleFrom(
      backgroundColor: p.primary,
      foregroundColor: p.onPrimary,
      disabledBackgroundColor: p.surfaceSubtle,
      disabledForegroundColor: p.onSurfaceSubtle,
      minimumSize: const Size(48, 52),
      shape: shape,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
      textStyle: BattleText.labelLg,
    );
    return parent.copyWith(
      extensions: [
        ...parent.extensions.values.where((e) => e is! BattlePalette),
        p,
      ],
      scaffoldBackgroundColor: p.surface,
      colorScheme: parent.colorScheme.copyWith(
        primary: p.primary,
        onPrimary: p.onPrimary,
        primaryContainer: p.primaryContainer,
        onPrimaryContainer: p.onPrimaryContainer,
        surface: p.surfaceCard,
        onSurface: p.onSurface,
        onSurfaceVariant: p.onSurfaceVariant,
        outline: p.outlineStrong,
        outlineVariant: p.outline,
        error: p.error,
        onError: p.onError,
        errorContainer: p.errorContainer,
        onErrorContainer: p.onErrorContainer,
      ),
      textTheme: TextTheme(
        displayLarge: BattleText.displayLg,
        displayMedium: BattleText.displayMobile,
        displaySmall: BattleText.displayMobile,
        headlineLarge: BattleText.headlineLg,
        headlineMedium: BattleText.headlineMd,
        headlineSmall: BattleText.headlineMd,
        titleLarge: BattleText.titleLg,
        titleMedium: BattleText.titleMd,
        titleSmall: BattleText.labelMd,
        bodyLarge: BattleText.bodyLg,
        bodyMedium: BattleText.bodyMd,
        bodySmall: BattleText.labelSm,
        labelLarge: BattleText.labelLg,
        labelMedium: BattleText.labelMd,
        labelSmall: BattleText.labelSm,
      ).apply(bodyColor: p.onSurface, displayColor: p.onSurface),
      iconTheme: IconThemeData(color: p.primary, size: 22),
      filledButtonTheme: FilledButtonThemeData(style: primaryButton),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: p.surfaceCard,
          foregroundColor: p.primary,
          disabledBackgroundColor: p.surfaceSubtle,
          disabledForegroundColor: p.onSurfaceSubtle,
          minimumSize: const Size(48, 52),
          shape: shape,
          side: BorderSide(color: p.outlineStrong),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          textStyle: BattleText.labelLg,
        ),
      ),
      cardTheme: CardThemeData(
        color: p.surfaceCard,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: p.outline),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surface,
        labelStyle: BattleText.labelMd.copyWith(color: p.onSurface),
        contentPadding: const EdgeInsets.all(16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: p.outlineStrong),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: p.outlineStrong),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: p.primary, width: 2),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: p.primary,
        linearTrackColor: p.outline,
        linearMinHeight: 8,
        borderRadius: BorderRadius.circular(9999),
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      Theme(data: data(Theme.of(context)), child: child);
}
