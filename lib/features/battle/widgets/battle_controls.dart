import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/battle_theme.dart';
import 'battle_icons.dart';

enum BattleButtonVariant { primary, secondary, destructive }

class BattleButton extends StatelessWidget {
  const BattleButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.variant = BattleButtonVariant.primary,
    this.pending = false,
    this.pendingLabel,
    this.focusNode,
    this.autofocus = false,
    this.minimumHeight = 52,
    this.verticalPadding = 14,
    this.iconSize = 22,
    this.subtle = false,
    this.labelStyle,
  }) : assert(minimumHeight >= 48);
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final BattleButtonVariant variant;
  final bool pending;
  final String? pendingLabel;
  final FocusNode? focusNode;
  final bool autofocus;
  final double minimumHeight;
  final double verticalPadding;
  final double iconSize;
  final bool subtle;
  final TextStyle? labelStyle;

  @override
  Widget build(BuildContext context) {
    final p = BattlePalette.of(context);
    final disabled = onPressed == null || pending;
    final background = disabled
        ? p.surfaceSubtle
        : switch (variant) {
            BattleButtonVariant.primary => p.primary,
            BattleButtonVariant.secondary =>
              subtle ? p.surfaceSubtle : p.surfaceCard,
            BattleButtonVariant.destructive => p.errorContainer,
          };
    final foreground = disabled
        ? p.onSurfaceSubtle
        : switch (variant) {
            BattleButtonVariant.primary => p.onPrimary,
            BattleButtonVariant.secondary => p.primary,
            BattleButtonVariant.destructive => p.onErrorContainer,
          };
    final border = disabled
        ? p.outline
        : switch (variant) {
            BattleButtonVariant.primary => Colors.transparent,
            BattleButtonVariant.secondary =>
              subtle ? p.outline : p.outlineStrong,
            BattleButtonVariant.destructive => p.error.withValues(alpha: .3),
          };
    return Semantics(
      liveRegion: pending,
      child: SizedBox(
        width: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            boxShadow: !disabled && variant == BattleButtonVariant.primary
                ? BattleTokens.shadowSm
                : null,
          ),
          child: TextButton(
            focusNode: focusNode,
            autofocus: autofocus,
            onPressed: disabled ? null : onPressed,
            style: ButtonStyle(
              minimumSize: WidgetStatePropertyAll(Size(48, minimumHeight)),
              padding: WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 24, vertical: verticalPadding),
              ),
              shape: WidgetStatePropertyAll(
                RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: border),
                ),
              ),
              backgroundColor: WidgetStateProperty.resolveWith(
                (states) => !disabled && states.contains(WidgetState.hovered)
                    ? switch (variant) {
                        BattleButtonVariant.primary => p.primaryDark,
                        BattleButtonVariant.secondary => p.primaryContainer,
                        BattleButtonVariant.destructive => p.error,
                      }
                    : background,
              ),
              foregroundColor: WidgetStateProperty.resolveWith(
                (states) =>
                    !disabled &&
                        variant == BattleButtonVariant.destructive &&
                        states.contains(WidgetState.hovered)
                    ? p.onError
                    : foreground,
              ),
              overlayColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.focused)
                    ? p.accentGold.withValues(alpha: .35)
                    : p.primary.withValues(alpha: .12),
              ),
              textStyle: WidgetStatePropertyAll(
                labelStyle ?? BattleText.labelLg,
              ),
              animationDuration: BattleTokens.motion(
                context,
                BattleTokens.stateChange,
              ),
              tapTargetSize: MaterialTapTargetSize.padded,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (pending || icon != null) ...[
                  if (pending)
                    _PendingMark(color: foreground)
                  else
                    BattleIcon(icon!, size: iconSize),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    pending ? pendingLabel ?? label : label,
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class BattleIconButton extends StatelessWidget {
  const BattleIconButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.visualSize = 48,
  });
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final double visualSize;

  @override
  Widget build(BuildContext context) {
    final p = BattlePalette.of(context);
    return SizedBox.square(
      dimension: math.max(48, visualSize),
      child: IconButton(
        tooltip: label,
        onPressed: onPressed,
        padding: EdgeInsets.zero,
        icon: Container(
          width: visualSize,
          height: visualSize,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: p.surfaceCard,
            border: Border.all(color: p.outline),
          ),
          alignment: Alignment.center,
          child: BattleIcon(
            icon,
            color: onPressed == null ? p.onSurfaceVariant : p.onSurface,
          ),
        ),
      ),
    );
  }
}

enum BattleSelectionState { available, draft, pending, confirmed }

/// The caller owns the draft and submission lifecycle. Confirmed tiles cannot
/// invoke callbacks; accepting a server response is never inferred here.
class BattleSelectionTile extends StatelessWidget {
  const BattleSelectionTile({
    super.key,
    required this.title,
    required this.state,
    required this.onPressed,
    this.subtitle,
    this.leading,
    this.semanticState,
    this.tone = BattleTone.primary,
    this.minimumHeight = 60,
    this.radius = 16,
    this.titleStyle,
    this.subtitleStyle,
    this.padding = const EdgeInsets.all(8),
    this.shadow = false,
    this.indicatorSize = 22,
    this.centered = false,
  });
  final String title;
  final String? subtitle;
  final Widget? leading;
  final String? semanticState;
  final BattleSelectionState state;
  final VoidCallback? onPressed;
  final BattleTone tone;
  final double minimumHeight;
  final double radius;
  final TextStyle? titleStyle;
  final TextStyle? subtitleStyle;
  final EdgeInsetsGeometry padding;
  final bool shadow;
  final double indicatorSize;

  /// Compact question-count cards omit the trailing indicator in the export.
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final p = BattlePalette.of(context);
    final selected = state != BattleSelectionState.available;
    final enabled =
        onPressed != null &&
        (state == BattleSelectionState.available ||
            state == BattleSelectionState.draft);
    final color = selected ? p.foreground(tone) : p.onSurface;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      enabled: enabled,
      label: [title, ?subtitle].join('. '),
      value: semanticState,
      onTap: enabled ? onPressed : null,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            boxShadow: shadow ? BattleTokens.shadowSm : null,
          ),
          child: Material(
            animationDuration: BattleTokens.motion(
              context,
              BattleTokens.stateChange,
            ),
            color: selected ? p.container(tone) : p.surfaceCard,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radius),
              side: BorderSide(
                color: selected ? p.accent(tone) : p.outline,
                width: selected ? 2 : 1,
              ),
            ),
            child: InkWell(
              onTap: enabled ? onPressed : null,
              borderRadius: BorderRadius.circular(radius),
              focusColor: p.accentGold.withValues(alpha: .3),
              hoverColor: p.primary.withValues(alpha: .06),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: math.max(48, minimumHeight),
                ),
                child: Padding(
                  padding: padding.add(EdgeInsets.all(selected ? 2 : 1)),
                  child: Row(
                    children: [
                      if (leading != null) ...[
                        leading!,
                        const SizedBox(width: 16),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: centered
                              ? CrossAxisAlignment.center
                              : CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              title,
                              textAlign: centered
                                  ? TextAlign.center
                                  : TextAlign.start,
                              style: (titleStyle ?? BattleText.titleMd)
                                  .copyWith(color: color),
                            ),
                            if (subtitle != null)
                              Text(
                                subtitle!,
                                textAlign: centered
                                    ? TextAlign.center
                                    : TextAlign.start,
                                style: (subtitleStyle ?? BattleText.labelSm)
                                    .copyWith(
                                      color: selected
                                          ? color
                                          : p.onSurfaceVariant,
                                    ),
                              ),
                          ],
                        ),
                      ),
                      if (!centered) const SizedBox(width: 8),
                      if (centered)
                        const SizedBox.shrink()
                      else if (state == BattleSelectionState.pending)
                        _PendingMark(color: p.accent(tone))
                      else
                        BattleIcon(
                          state == BattleSelectionState.confirmed
                              ? BattleSymbols.lock
                              : selected
                              ? BattleSymbols.checkCircle
                              : BattleSymbols.radioButtonUnchecked,
                          filled: selected,
                          size: indicatorSize,
                          color: selected ? p.accent(tone) : p.outlineStrong,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum BattleAnswerAppearance {
  available,
  pending,
  submitted,
  correct,
  incorrect,
}

/// A supplied visual state only: neither selection nor correctness is inferred.
/// Callers may use correct/incorrect only after the authoritative reveal phase.
class BattleAnswerCard extends StatelessWidget {
  const BattleAnswerCard({
    super.key,
    required this.letter,
    required this.answer,
    required this.appearance,
    required this.onPressed,
    this.semanticState,
    this.selected = false,
  });
  final String letter;
  final String answer;
  final BattleAnswerAppearance appearance;
  final VoidCallback? onPressed;
  final String? semanticState;

  /// Whether the supplied revealed card was the player's own choice.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final p = BattlePalette.of(context);
    final active = appearance != BattleAnswerAppearance.available;
    final enabled =
        appearance == BattleAnswerAppearance.available && onPressed != null;
    final tone = switch (appearance) {
      BattleAnswerAppearance.correct => BattleTone.success,
      BattleAnswerAppearance.incorrect => BattleTone.error,
      _ => BattleTone.primary,
    };
    final foreground = active
        ? p.foreground(tone)
        : onPressed == null
        ? p.onSurfaceVariant
        : p.onSurface;
    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      selected:
          selected ||
          appearance == BattleAnswerAppearance.pending ||
          appearance == BattleAnswerAppearance.submitted,
      label: '$letter. $answer',
      value: semanticState,
      onTap: enabled ? onPressed : null,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            boxShadow: active || enabled ? BattleTokens.shadowSm : null,
          ),
          child: Material(
            animationDuration: BattleTokens.motion(
              context,
              BattleTokens.stateChange,
            ),
            color: active ? p.container(tone) : p.surfaceCard,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: active ? p.accent(tone) : p.outline,
                width: active ? 2 : 1,
              ),
            ),
            child: InkWell(
              onTap: enabled ? onPressed : null,
              borderRadius: BorderRadius.circular(16),
              focusColor: p.accentGold.withValues(alpha: .3),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 60),
                child: Padding(
                  padding: EdgeInsets.all(16 + (active ? 2 : 1)),
                  child: Row(
                    children: [
                      Container(
                        constraints: const BoxConstraints(
                          minWidth: 36,
                          minHeight: 36,
                        ),
                        padding: const EdgeInsets.all(4),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: active ? p.accent(tone) : p.surfaceSubtle,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          letter,
                          style: BattleText.titleMd.copyWith(
                            color: active
                                ? switch (tone) {
                                    BattleTone.success => p.onSuccess,
                                    BattleTone.error => p.onError,
                                    _ => p.onPrimary,
                                  }
                                : foreground,
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Text(
                          answer,
                          style: BattleText.bodyLg.copyWith(color: foreground),
                        ),
                      ),
                      if (active) ...[
                        const SizedBox(width: 8),
                        if (appearance == BattleAnswerAppearance.pending)
                          _PendingMark(color: p.primary)
                        else
                          BattleIcon(
                            switch (appearance) {
                              BattleAnswerAppearance.correct =>
                                BattleSymbols.checkCircle,
                              BattleAnswerAppearance.incorrect =>
                                BattleSymbols.cancel,
                              _ => BattleSymbols.lock,
                            },
                            filled: true,
                            color: p.accent(tone),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class BattleBadge extends StatelessWidget {
  const BattleBadge({
    super.key,
    required this.label,
    this.tone = BattleTone.neutral,
    this.icon,
    this.card = false,
  });
  final String label;
  final BattleTone tone;
  final IconData? icon;
  final bool card;

  @override
  Widget build(BuildContext context) {
    final p = BattlePalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: card ? p.surfaceCard : p.container(tone),
        border: card ? Border.all(color: p.outline) : null,
        borderRadius: BorderRadius.circular(9999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            BattleIcon(icon!, color: p.foreground(tone), size: 16),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              style: BattleText.labelSm.copyWith(color: p.foreground(tone)),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}

enum BattleCountdownStyle { circular, badge }

/// Passive presentation only. No clock, timer, callback or phase advancement.
/// Supply fresh remaining time from the existing screen's authoritative flow.
class BattleCountdown extends StatelessWidget {
  const BattleCountdown({
    super.key,
    required this.remaining,
    required this.total,
    required this.text,
    required this.semanticLabel,
    this.style = BattleCountdownStyle.badge,
  });
  final Duration remaining;
  final Duration total;
  final String text;
  final String semanticLabel;
  final BattleCountdownStyle style;

  double get fraction => total.inMicroseconds <= 0
      ? 0.0
      : (remaining.inMicroseconds / total.inMicroseconds).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final p = BattlePalette.of(context);
    final tone = remaining <= const Duration(seconds: 2)
        ? BattleTone.error
        : remaining <= const Duration(seconds: 4)
        ? BattleTone.warning
        : BattleTone.success;
    final label = Text(
      text,
      style:
          (style == BattleCountdownStyle.circular
                  ? BattleText.titleLg
                  : BattleText.titleMd)
              .copyWith(
                color: style == BattleCountdownStyle.circular
                    ? p.primary
                    : p.foreground(tone),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
    );
    return Semantics(
      label: semanticLabel,
      child: ExcludeSemantics(
        child: style == BattleCountdownStyle.circular
            ? SizedBox.square(
                dimension:
                    64 *
                    math.max(
                      1,
                      MediaQuery.textScalerOf(context).scale(18) / 18,
                    ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _CountdownRing(fraction, p.primary, p.outline),
                      ),
                    ),
                    Padding(padding: const EdgeInsets.all(8), child: label),
                  ],
                ),
              )
            : Container(
                constraints: const BoxConstraints(minWidth: 64, minHeight: 44),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: p.container(tone),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: p
                        .accent(tone)
                        .withValues(
                          alpha: tone == BattleTone.success ? .3 : .4,
                        ),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    BattleIcon(
                      BattleSymbols.timer,
                      color: p.foreground(tone),
                      size: 18,
                    ),
                    const SizedBox(width: 4),
                    Flexible(child: label),
                  ],
                ),
              ),
      ),
    );
  }
}

class _CountdownRing extends CustomPainter {
  const _CountdownRing(this.fraction, this.color, this.track);
  final double fraction;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 64, size.height / 64);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5;
    canvas.drawCircle(const Offset(32, 32), 27, pen..color = track);
    if (fraction > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: const Offset(32, 32), radius: 27),
        -math.pi / 2,
        math.pi * 2 * fraction,
        false,
        pen
          ..color = color
          ..strokeCap = StrokeCap.round,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CountdownRing oldDelegate) =>
      fraction != oldDelegate.fraction ||
      color != oldDelegate.color ||
      track != oldDelegate.track;
}

class _PendingMark extends StatelessWidget {
  const _PendingMark({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 16,
    child: CircularProgressIndicator(
      color: color,
      strokeWidth: 2,
      value: MediaQuery.disableAnimationsOf(context) ? .65 : null,
    ),
  );
}
