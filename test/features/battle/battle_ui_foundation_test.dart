import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bible_track/features/battle/theme/battle_theme.dart';
import 'package:bible_track/features/battle/widgets/battle_artwork.dart';
import 'package:bible_track/features/battle/widgets/battle_controls.dart';
import 'package:bible_track/features/battle/widgets/battle_frame.dart';
import 'package:bible_track/features/battle/widgets/battle_icons.dart';
import 'package:bible_track/features/battle/widgets/battle_players.dart';
import 'package:bible_track/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/battle_component_fixture.dart';

Widget fixtureApp(
  Widget child, {
  bool dark = false,
  double scale = 1,
  bool reduceMotion = true,
  EdgeInsets padding = EdgeInsets.zero,
  EdgeInsets insets = EdgeInsets.zero,
}) => MaterialApp(
  theme: dark ? darkTheme : lightTheme,
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(scale),
        disableAnimations: reduceMotion,
        padding: padding,
        viewPadding: padding,
        viewInsets: insets,
      ),
      child: BattleTheme(child: child),
    ),
  ),
);

void phone(WidgetTester tester, double width, {double height = 884}) {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  setUpAll(() async {
    for (final entry in {
      'BattleLora': 'Lora.ttf',
      'PlusJakartaSans': 'PlusJakartaSans.ttf',
      'BattleSymbolsOutlined': 'BattleSymbolsOutlined.ttf',
    }.entries) {
      await (FontLoader(
        entry.key,
      )..addFont(rootBundle.load('assets/fonts/${entry.value}'))).load();
    }
  });

  test('palette matches every approved HTML token block', () {
    final dir = Directory(
      'docs/design_references/stitch_bible_battle_ui_ux_redesign',
    );
    final htmls = dir
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('code.html'))
        .toList();
    expect(htmls.length, 13);
    const p = BattlePalette();
    final actual = <String, Color>{
      'primary': p.primary,
      'on-primary': p.onPrimary,
      'primary-dark': p.primaryDark,
      'on-primary-dark': p.onPrimaryDark,
      'primary-container': p.primaryContainer,
      'on-primary-container': p.onPrimaryContainer,
      'surface': p.surface,
      'on-surface': p.onSurface,
      'surface-card': p.surfaceCard,
      'on-surface-card': p.onSurfaceCard,
      'surface-subtle': p.surfaceSubtle,
      'on-surface-subtle': p.onSurfaceSubtle,
      'on-surface-variant': p.onSurfaceVariant,
      'outline': p.outline,
      'outline-strong': p.outlineStrong,
      'accent-gold': p.accentGold,
      'on-accent-gold': p.onAccentGold,
      'accent-gold-container': p.accentGoldContainer,
      'on-accent-gold-container': p.onAccentGoldContainer,
      'success': p.success,
      'on-success': p.onSuccess,
      'success-container': p.successContainer,
      'on-success-container': p.onSuccessContainer,
      'error': p.error,
      'on-error': p.onError,
      'error-container': p.errorContainer,
      'on-error-container': p.onErrorContainer,
      'warning': p.warning,
      'on-warning': p.onWarning,
      'warning-container': p.warningContainer,
      'on-warning-container': p.onWarningContainer,
    };
    for (final html in htmls) {
      final source = html.readAsStringSync();
      final expected = {
        for (final m in RegExp(
          "'([a-z-]+)': '#([0-9A-F]{6})'",
        ).allMatches(source))
          m[1]!: Color(int.parse('FF${m[2]}', radix: 16)),
      };
      expect(actual, expected, reason: html.path);
    }
  });

  test(
    'font roles use reference sizes, line heights and real variable weights',
    () {
      final roles = [
        BattleText.displayLg,
        BattleText.displayMobile,
        BattleText.headlineLg,
        BattleText.headlineMd,
        BattleText.titleLg,
        BattleText.titleMd,
        BattleText.bodyLg,
        BattleText.bodyMd,
        BattleText.labelLg,
        BattleText.labelMd,
        BattleText.labelSm,
      ];
      final html = File(
        'docs/design_references/stitch_bible_battle_ui_ux_redesign/stitch_bible_battle_ui_ux_redesign/01_bible_battle_home/code.html',
      ).readAsStringSync();
      final matches = RegExp(
        r"\['(\d+)px', \{ lineHeight: '(\d+)px', letterSpacing: '(-?[\d.]+)px', fontWeight: '(\d+)' \}\]",
      ).allMatches(html).toList();
      expect(matches.length, roles.length);
      for (var i = 0; i < roles.length; i++) {
        final m = matches[i];
        final style = roles[i];
        expect(style.fontSize, double.parse(m[1]!));
        expect(
          style.height! * style.fontSize!,
          closeTo(double.parse(m[2]!), .001),
        );
        expect(style.letterSpacing, double.parse(m[3]!));
        expect(style.fontWeight!.value, int.parse(m[4]!));
        expect(style.fontVariations!.single.value, double.parse(m[4]!));
        expect(style.fontFamily, i < 4 ? 'BattleLora' : 'PlusJakartaSans');
      }
    },
  );

  test('dark adaptation has readable text and control contrast', () {
    const p = BattlePalette(brightness: Brightness.dark);
    double contrast(Color a, Color b) {
      final aa = a.computeLuminance(), bb = b.computeLuminance();
      return (aa > bb ? (aa + .05) / (bb + .05) : (bb + .05) / (aa + .05));
    }

    for (final pair in [
      (p.onSurface, p.surface),
      (p.onSurfaceVariant, p.surfaceCard),
      (p.onSurfaceSubtle, p.surfaceSubtle),
      (p.onPrimary, p.primary),
      (p.onPrimaryContainer, p.primaryContainer),
      (p.onSuccessContainer, p.successContainer),
      (p.onErrorContainer, p.errorContainer),
      (p.onWarningContainer, p.warningContainer),
      (p.onAccentGoldContainer, p.accentGoldContainer),
    ]) {
      expect(contrast(pair.$1, pair.$2), greaterThanOrEqualTo(4.5));
    }
  });

  for (final width in [320.0, 360.0, 390.0, 430.0, 768.0, 1280.0]) {
    for (final scale in [1.0, 1.3, 1.6, 2.0]) {
      for (final dark in [false, true]) {
        testWidgets(
          '$width px, $scale text, dark=$dark: English/Filipino shared components wrap and scroll',
          (tester) async {
            phone(tester, width);
            for (final fil in [false, true]) {
              final scroll = ScrollController();
              await tester.pumpWidget(
                fixtureApp(
                  BattleComponentFixture(
                    filipino: fil,
                    longText: true,
                    controller: scroll,
                  ),
                  dark: dark,
                  scale: scale,
                  padding: const EdgeInsets.only(top: 24, bottom: 24),
                ),
              );
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull, reason: 'initial layout');
              expect(
                tester.getSize(find.byType(CustomScrollView)).width,
                lessThanOrEqualTo(448),
              );
              var steps = 0;
              while (scroll.position.pixels < scroll.position.maxScrollExtent &&
                  steps++ < 100) {
                scroll.jumpTo(
                  (scroll.position.pixels + 400).clamp(
                    0,
                    scroll.position.maxScrollExtent,
                  ),
                );
                await tester.pumpAndSettle();
                expect(
                  tester.takeException(),
                  isNull,
                  reason: 'scroll $steps; fil=$fil',
                );
                for (final element in find.byType(Text).evaluate()) {
                  final object = element.renderObject;
                  if (object is RenderParagraph && object.hasSize) {
                    expect(object.didExceedMaxLines, isFalse);
                  }
                }
              }
              expect(steps, lessThan(100));
              expect(
                find.text(fil ? 'Ipagpatuloy' : 'Continue').hitTestable(),
                findsOneWidget,
              );
              await tester.pumpWidget(const SizedBox.shrink());
              scroll.dispose();
            }
          },
        );
      }
    }
  }

  testWidgets('scope leaves global and sibling application themes intact', (
    tester,
  ) async {
    final before = lightTheme;
    late ThemeData outside, inside, after;
    await tester.pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: Column(
          children: [
            Builder(
              builder: (context) {
                outside = Theme.of(context);
                return const Text('Books');
              },
            ),
            BattleTheme(
              child: Builder(
                builder: (context) {
                  inside = Theme.of(context);
                  return const Text('Battle fixture');
                },
              ),
            ),
            Builder(
              builder: (context) {
                after = Theme.of(context);
                return const Text('Settings');
              },
            ),
          ],
        ),
      ),
    );
    expect(outside.colorScheme.primary, AppPalette.forest);
    expect(after.colorScheme.primary, AppPalette.forest);
    expect(outside.textTheme.headlineMedium!.fontFamily, AppTypography.serif);
    expect(
      after.filledButtonTheme.style!.shape!.resolve({}),
      isA<StadiumBorder>(),
    );
    expect(inside.colorScheme.primary, BattleTokens.primary);
    expect(inside.textTheme.headlineLarge!.fontFamily, 'BattleLora');
    expect(identical(lightTheme, before), isTrue);
    expect(outside.extension<BattlePalette>(), isNull);
    expect(after.extension<BattlePalette>(), isNull);
  });

  testWidgets(
    'draft, pending and confirmed tiles keep distinct semantics and callback rules',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        var taps = 0;
        await tester.pumpWidget(
          fixtureApp(
            Scaffold(
              body: Column(
                children: [
                  for (final state in BattleSelectionState.values)
                    BattleSelectionTile(
                      title: state.name,
                      state: state,
                      semanticState: state.name,
                      onPressed: () => taps++,
                    ),
                ],
              ),
            ),
          ),
        );
        for (final state in BattleSelectionState.values) {
          final tile = find.widgetWithText(BattleSelectionTile, state.name);
          final node = tester.getSemantics(tile);
          expect(
            node.flagsCollection.isSelected == ui.Tristate.isTrue,
            state != BattleSelectionState.available,
          );
          expect(
            node.flagsCollection.isEnabled == ui.Tristate.isTrue,
            state == BattleSelectionState.available ||
                state == BattleSelectionState.draft,
          );
          await tester.tap(tile, warnIfMissed: false);
        }
        expect(taps, 2);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'pending/locked answers cannot resubmit and do not imply correctness',
    (tester) async {
      var calls = 0;
      await tester.pumpWidget(
        fixtureApp(
          Scaffold(
            body: Column(
              children: [
                for (final state in [
                  BattleAnswerAppearance.available,
                  BattleAnswerAppearance.pending,
                  BattleAnswerAppearance.submitted,
                ])
                  BattleAnswerCard(
                    letter: state.name,
                    answer: 'A supplied answer',
                    appearance: state,
                    onPressed: () => calls++,
                  ),
              ],
            ),
          ),
        ),
      );
      for (final tile in find.byType(BattleAnswerCard).evaluate()) {
        await tester.tap(find.byWidget(tile.widget), warnIfMissed: false);
      }
      expect(calls, 1);
      expect(find.byIcon(BattleSymbols.checkCircle), findsNothing);
      expect(find.byIcon(BattleSymbols.cancel), findsNothing);
    },
  );

  testWidgets(
    'buttons support keyboard focus and skip disabled/pending actions',
    (tester) async {
      final first = FocusNode(), last = FocusNode();
      addTearDown(first.dispose);
      addTearDown(last.dispose);
      var calls = 0;
      await tester.pumpWidget(
        fixtureApp(
          Scaffold(
            body: Column(
              children: [
                BattleButton(
                  label: 'First',
                  onPressed: () => calls++,
                  focusNode: first,
                  autofocus: true,
                ),
                const BattleButton(label: 'Disabled', onPressed: null),
                BattleButton(
                  label: 'Save',
                  pendingLabel: 'Saving',
                  pending: true,
                  onPressed: () => calls++,
                ),
                BattleButton(
                  label: 'Last',
                  onPressed: () => calls++,
                  focusNode: last,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(first.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(calls, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(last.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(calls, 2);
    },
  );

  testWidgets(
    'interactive targets are labelled and at least 48 logical pixels',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          fixtureApp(
            Scaffold(
              body: Column(
                children: [
                  BattleButton(
                    label: 'Confirm',
                    icon: BattleSymbols.check,
                    onPressed: () {},
                  ),
                  BattleIconButton(
                    label: 'Surrender',
                    icon: BattleSymbols.flag,
                    visualSize: 40,
                    onPressed: () {},
                  ),
                  BattleSelectionTile(
                    title: 'Genesis',
                    state: BattleSelectionState.draft,
                    onPressed: () {},
                  ),
                  BattleAnswerCard(
                    letter: 'A',
                    answer: 'A long accessible answer',
                    appearance: BattleAnswerAppearance.available,
                    onPressed: () {},
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'keyboard and SafeArea leave the footer reachable in a short viewport',
    (tester) async {
      phone(tester, 320, height: 640);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        fixtureApp(
          BattleFrame(
            controller: scroll,
            header: const Text('Setup'),
            footer: BattleButton(label: 'Create room', onPressed: () {}),
            children: const [
              TextField(decoration: InputDecoration(labelText: 'Room code')),
              SizedBox(height: 600),
            ],
          ),
          scale: 2,
          padding: const EdgeInsets.only(top: 24, bottom: 24),
          insets: const EdgeInsets.only(bottom: 280),
        ),
      );
      await tester.pumpAndSettle();
      for (
        var i = 0;
        i < 10 && find.text('Create room').hitTestable().evaluate().isEmpty;
        i++
      ) {
        scroll.jumpTo(scroll.position.maxScrollExtent);
        await tester.pumpAndSettle();
      }
      final footer = find.widgetWithText(BattleButton, 'Create room');
      expect(footer.hitTestable(), findsOneWidget);
      expect(tester.getRect(footer).bottom, lessThanOrEqualTo(640 - 280));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'countdowns stay passive, clamp fractions and respect large text',
    (tester) async {
      phone(tester, 320);
      await tester.pumpWidget(
        fixtureApp(
          BattleFrame(
            children: [
              for (final style in BattleCountdownStyle.values)
                BattleCountdown(
                  remaining: const Duration(seconds: 7),
                  total: const Duration(seconds: 15),
                  text: '7s',
                  semanticLabel: 'Seven seconds',
                  style: style,
                ),
            ],
          ),
          scale: 2,
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 2));
      expect(find.text('7s'), findsNWidgets(2));
      expect(
        tester
            .widget<BattleCountdown>(find.byType(BattleCountdown).first)
            .fraction,
        closeTo(7 / 15, .001),
      );
      await tester.pumpWidget(
        fixtureApp(
          const BattleCountdown(
            remaining: Duration(seconds: -1),
            total: Duration.zero,
            text: '0s',
            semanticLabel: 'Expired',
            style: BattleCountdownStyle.circular,
          ),
        ),
      );
      expect(
        tester.widget<BattleCountdown>(find.byType(BattleCountdown)).fraction,
        0,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'reduced motion settles pending components without a ticking animation',
    (tester) async {
      await tester.pumpWidget(
        fixtureApp(
          Scaffold(
            body: Column(
              children: [
                BattleButton(
                  label: 'Confirm',
                  pendingLabel: 'Saving',
                  pending: true,
                  onPressed: () {},
                ),
                BattleSelectionTile(
                  title: 'Genesis',
                  state: BattleSelectionState.pending,
                  onPressed: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.binding.transientCallbackCount, 0);
      for (final progress in tester.widgetList<CircularProgressIndicator>(
        find.byType(CircularProgressIndicator),
      )) {
        expect(progress.value, .65);
      }
    },
  );

  testWidgets(
    'unknown scores stay unknown and long identity text remains readable',
    (tester) async {
      phone(tester, 320);
      await tester.pumpWidget(
        fixtureApp(
          const BattleFrame(
            children: [
              BattleScoreboard(
                yourName: 'Your long supplied display name',
                opponentName: 'Opponent long supplied display name',
                centerLabel: 'Awaiting revealed totals',
              ),
            ],
          ),
          scale: 2,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('—'), findsNWidgets(2));
      expect(find.text('0'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'symbol mappings match the bundled upstream mapping and render fill variants',
    (tester) async {
      final points = File(
        'assets/fonts/BattleSymbols.codepoints',
      ).readAsLinesSync();
      expect(BattleSymbols.all.length, points.length);
      for (final line in points) {
        final parts = line.split(' ');
        expect(
          BattleSymbols.all[parts[0]]!.codePoint,
          int.parse(parts[1], radix: 16),
        );
        expect(
          BattleSymbols.all[parts[0]]!.fontFamily,
          'BattleSymbolsOutlined',
        );
      }
      await tester.pumpWidget(
        fixtureApp(
          Scaffold(
            body: Wrap(
              children: [
                for (final icon in BattleSymbols.all.values) ...[
                  BattleIcon(icon),
                  BattleIcon(icon, filled: true),
                ],
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Icon), findsNWidgets(points.length * 2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('capture isolated native Flutter component fixtures', (
    tester,
  ) async {
    final previousShadows = debugDisableShadows;
    debugDisableShadows = false;
    try {
      phone(tester, 390, height: 1200);
      final key = GlobalKey();
      for (final dark in [false, true]) {
        for (final section in [
          FixtureSection.controls,
          FixtureSection.selection,
          FixtureSection.question,
          FixtureSection.feedback,
          FixtureSection.identity,
          FixtureSection.symbols,
        ]) {
          tester.view.physicalSize = Size(
            390,
            section == FixtureSection.symbols ? 1600 : 1200,
          );
          await tester.pumpWidget(
            fixtureApp(
              RepaintBoundary(
                key: key,
                child: BattleComponentFixture(filipino: true, section: section),
              ),
              dark: dark,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (const bool.fromEnvironment('CAPTURE_BATTLE_UI')) {
            final boundary =
                key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            await tester.runAsync(() async {
              final image = await boundary.toImage(pixelRatio: 1);
              final bytes = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              final dir = Directory('build/battle_stitch_phase1/flutter')
                ..createSync(recursive: true);
              await File(
                '${dir.path}/${section.name}-${dark ? 'dark' : 'light'}.png',
              ).writeAsBytes(bytes!.buffer.asUint8List());
              List<Map<String, Object>> rectangles(Type type) => [
                for (final element in find.byType(type).evaluate())
                  if (element.renderObject is RenderBox &&
                      (element.renderObject! as RenderBox).hasSize)
                    {
                      'x': tester.getRect(find.byWidget(element.widget)).left,
                      'y': tester.getRect(find.byWidget(element.widget)).top,
                      'width': tester
                          .getRect(find.byWidget(element.widget))
                          .width,
                      'height': tester
                          .getRect(find.byWidget(element.widget))
                          .height,
                    },
              ];
              await File(
                '${dir.path}/${section.name}-${dark ? 'dark' : 'light'}.json',
              ).writeAsString(
                jsonEncode({
                  'surfaces': rectangles(BattleSurface),
                  'buttons': rectangles(BattleButton),
                  'selection': rectangles(BattleSelectionTile),
                  'answers': rectangles(BattleAnswerCard),
                  'timers': rectangles(BattleCountdown),
                }),
              );
              image.dispose();
            });
          }
          expect(find.byType(BattleMark), findsOneWidget);
        }
      }
    } finally {
      debugDisableShadows = previousShadows;
    }
  });
}
