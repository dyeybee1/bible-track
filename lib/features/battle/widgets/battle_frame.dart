import 'package:flutter/material.dart';

import '../theme/battle_theme.dart';

/// A viewport-sized, keyboard-resizing frame; no reference-canvas fixed height.
/// Header, content and footer share one scroll view so every action is reachable
/// even with a short keyboard viewport or large accessibility text.
class BattleFrame extends StatelessWidget {
  const BattleFrame({
    super.key,
    this.header,
    this.footer,
    required this.children,
    this.controller,
    this.sectionSpacing = BattleTokens.gutterMd,
    this.contentTop = 8,
    this.bottomClearance = 0,
    this.persistentFooter = false,
  });
  final Widget? header;
  final Widget? footer;
  final List<Widget> children;
  final ScrollController? controller;
  final double sectionSpacing;
  final double contentTop;
  final double bottomClearance;
  final bool persistentFooter;

  Widget _footerContent(BuildContext context) => Container(
    width: double.infinity,
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: BattlePalette.of(context).outline)),
    ),
    padding: const EdgeInsets.all(BattleTokens.pageMargin),
    child: footer,
  );

  @override
  Widget build(BuildContext context) {
    final p = BattlePalette.of(context);
    return Scaffold(
      backgroundColor: p.surface,
      resizeToAvoidBottomInset: true,
      bottomNavigationBar: footer != null && persistentFooter
          ? SafeArea(
              top: false,
              child: Align(
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: BattleTokens.maxContentWidth,
                  ),
                  child: _footerContent(context),
                ),
              ),
            )
          : null,
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: BattleTokens.maxContentWidth,
            ),
            child: CustomScrollView(
              controller: controller,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                if (header != null)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    sliver: SliverToBoxAdapter(child: header),
                  ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    contentTop,
                    16,
                    16 + bottomClearance,
                  ),
                  sliver: SliverList.list(
                    children: [
                      for (var i = 0; i < children.length; i++) ...[
                        if (i > 0) SizedBox(height: sectionSpacing),
                        children[i],
                      ],
                    ],
                  ),
                ),
                if (footer != null && !persistentFooter)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: _footerContent(context),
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

class BattleSurface extends StatelessWidget {
  const BattleSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = BattleTokens.radiusXl,
    this.color,
    this.border,
    this.shadow = true,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;
  final BorderSide? border;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final p = BattlePalette.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: shadow ? BattleTokens.shadowSm : null,
      ),
      child: Material(
        animationDuration: BattleTokens.motion(
          context,
          BattleTokens.stateChange,
        ),
        color: color ?? p.surfaceCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: border ?? BorderSide(color: p.outline),
        ),
        child: Padding(
          padding: padding.add(EdgeInsets.all(border?.width ?? 1)),
          child: child,
        ),
      ),
    );
  }
}
