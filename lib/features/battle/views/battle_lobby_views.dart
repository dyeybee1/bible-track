import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../settings_scope.dart';
import '../../../widgets/profile_access.dart';
import '../theme/battle_theme.dart';
import 'battle_recovery_views.dart';
import '../widgets/battle_artwork.dart';
import '../widgets/battle_controls.dart';
import '../widgets/battle_feedback.dart';
import '../widgets/battle_frame.dart';
import '../widgets/battle_icons.dart';
import '../widgets/battle_players.dart';

/// Presentation only. BattleScreen retains repository calls and room ownership.
class BattleHomeView extends StatefulWidget {
  const BattleHomeView({
    super.key,
    required this.stats,
    required this.rankings,
    required this.loading,
    required this.error,
    required this.onRetry,
    required this.onHost,
    required this.onJoin,
    this.navigationClearance = 0,
  });
  final Map<String, dynamic>? stats;
  final List<Map<String, dynamic>> rankings;
  final bool loading;
  final String? error;
  final VoidCallback onRetry, onHost, onJoin;
  final double navigationClearance;
  @override
  State<BattleHomeView> createState() => _BattleHomeViewState();
}

class _BattleHomeViewState extends State<BattleHomeView> {
  bool _expanded = true;
  String _value(Map<String, dynamic>? data, String key) =>
      data?[key]?.toString() ?? '—';
  String? _initials(Object? username) {
    final words = username
        ?.toString()
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .take(2);
    if (words == null || words.isEmpty) return null;
    return words
        .map((word) => String.fromCharCode(word.runes.first))
        .join()
        .toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final p = BattlePalette.of(context);
    return BattleFrame(
      contentTop: 0,
      bottomClearance: widget.navigationClearance,
      header: const BattleHomeHeader(),
      children: [
        BattleSurface(
          key: const ValueKey('battle-home-hero'),
          padding: const EdgeInsets.all(24),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.battleTitle, style: BattleText.displayMobile),
                    const SizedBox(height: 4),
                    Text(
                      s.battleHeroHint,
                      style: BattleText.bodyMd.copyWith(
                        color: p.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              BattleSurface(
                padding: EdgeInsets.zero,
                radius: 20,
                color: p.primaryContainer,
                shadow: false,
                child: SizedBox(
                  width: 62,
                  height: 62,
                  child: BattleIcon(
                    BattleSymbols.menuBook,
                    size: 34,
                    filled: true,
                    color: p.primary,
                  ),
                ),
              ),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(s.battleHomeStats, style: BattleText.titleMd),
                Text(
                  s.battleAllTime,
                  style: BattleText.labelSm.copyWith(color: p.onSurfaceVariant),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _AdaptiveRow(
              children: [
                BattleStatCard(
                  label: s.battleWins,
                  value: _value(widget.stats, 'wins'),
                  icon: BattleSymbols.emojiEvents,
                  tone: BattleTone.gold,
                ),
                BattleStatCard(
                  label: s.battleMatches,
                  value: _value(widget.stats, 'matches_played'),
                  icon: BattleSymbols.sportsEsports,
                ),
                BattleStatCard(
                  label: s.battleCorrectAnswers,
                  value: _value(widget.stats, 'correct_answers'),
                  icon: BattleSymbols.checkCircle,
                  tone: BattleTone.success,
                ),
              ],
            ),
          ],
        ),
        Column(
          children: [
            BattleButton(
              key: const ValueKey('battle-host'),
              label: s.battleHost,
              icon: BattleSymbols.addLink,
              onPressed: widget.onHost,
            ),
            const SizedBox(height: 8),
            BattleButton(
              key: const ValueKey('battle-join'),
              label: s.battleJoin,
              icon: BattleSymbols.login,
              variant: BattleButtonVariant.secondary,
              onPressed: widget.onJoin,
            ),
          ],
        ),
        if (widget.loading)
          BattleBanner(
            message: s.battleStatsLoading,
            icon: BattleSymbols.sync,
            liveRegion: true,
          ),
        if (widget.error != null)
          BattleActionError(
            message: '${s.battleStatsError}\n${widget.error}',
            onRetry: widget.loading ? null : widget.onRetry,
          ),
        BattleSurface(
          radius: 20,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                expanded: _expanded,
                child: TextButton(
                  key: const ValueKey('battle-leaderboard-toggle'),
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: () => setState(() => _expanded = !_expanded),
                  child: Row(
                    children: [
                      BattleIcon(
                        BattleSymbols.militaryTech,
                        filled: true,
                        color: p.accentGold,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.battleLeaderboard,
                          style: BattleText.titleMd.copyWith(
                            color: p.onSurface,
                          ),
                        ),
                      ),
                      BattleIcon(
                        _expanded
                            ? BattleSymbols.expandLess
                            : BattleSymbols.expandMore,
                        color: p.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
              if (_expanded) ...[
                const SizedBox(height: 8),
                if (widget.rankings.isEmpty &&
                    !widget.loading &&
                    widget.error == null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(s.battleNoRankings, style: BattleText.bodyMd),
                  ),
                for (var i = 0; i < widget.rankings.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: p.outline),
                  Padding(
                    key: ValueKey('battle-ranking-$i'),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i == 0
                                ? p.accentGoldContainer
                                : p.surfaceSubtle,
                          ),
                          child: Text('${i + 1}', style: BattleText.labelSm),
                        ),
                        const SizedBox(width: 8),
                        BattleAvatar(
                          initials: _initials(widget.rankings[i]['username']),
                          label:
                              widget.rankings[i]['username']?.toString() ??
                              s.battleOpponent,
                          solid: i == 0,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.rankings[i]['username']?.toString() ??
                                    s.battleOpponent,
                                style: BattleText.titleMd,
                              ),
                              Text(
                                '${s.battleWins}: ${_value(widget.rankings[i], 'wins')} · ${s.battleCorrectAnswers}: ${_value(widget.rankings[i], 'correct_answers')}',
                                style: BattleText.bodyMd.copyWith(
                                  color: p.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (i == 0) ...[
                          const SizedBox(width: 8),
                          BattleIcon(
                            BattleSymbols.workspacePremium,
                            size: 20,
                            color: p.accentGold,
                            filled: true,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// The root header also preserves Profile access on the signed-out/loading gate.
class BattleHomeHeader extends StatelessWidget {
  const BattleHomeHeader({super.key});
  @override
  Widget build(BuildContext context) {
    final profile = ProfileAccess.maybeOf(context);
    return Row(
      children: [
        const BattleMark(),
        const SizedBox(width: 8),
        Expanded(
          child: Text(context.s.battleAppName, style: BattleText.headlineMd),
        ),
        BattleIconButton(
          key: const ValueKey('header-profile-action'),
          label: context.s.navProfile,
          icon: BattleSymbols.person,
          onPressed: profile == null
              ? null
              : () => Navigator.of(context).push<void>(
                  MaterialPageRoute(builder: profile.profileBuilder),
                ),
        ),
      ],
    );
  }
}

class BattleHostView extends StatelessWidget {
  const BattleHostView({
    super.key,
    required this.count,
    required this.language,
    required this.pending,
    required this.error,
    required this.onCount,
    required this.onLanguage,
    required this.onCreate,
    required this.onBack,
  });
  final int count;
  final String language;
  final bool pending;
  final String? error;
  final ValueChanged<int> onCount;
  final ValueChanged<String> onLanguage;
  final VoidCallback onCreate, onBack;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return BattleFrame(
      sectionSpacing: 24,
      contentTop: 16,
      header: BattleContextHeader(
        title: s.battleHost,
        subtitle: s.battleHostHint,
        onBack: pending ? null : onBack,
      ),
      footer: BattleButton(
        key: const ValueKey('battle-create-room'),
        label: s.battleCreateRoom,
        icon: BattleSymbols.addLink,
        pending: pending,
        pendingLabel: s.battleCreating,
        onPressed: onCreate,
      ),
      children: [
        _SettingsSection(
          title: s.battleQuestionCount,
          hint: s.battleCountHint,
          icon: BattleSymbols.quiz,
          child: _AdaptiveRow(
            key: const ValueKey('battle-question-count'),
            children: [
              for (final n in [5, 10, 15])
                BattleSelectionTile(
                  key: ValueKey('battle-count-$n'),
                  title: '$n',
                  subtitle: s.battleCountPace(n),
                  state: count == n
                      ? BattleSelectionState.draft
                      : BattleSelectionState.available,
                  onPressed: pending ? null : () => onCount(n),
                  centered: true,
                  minimumHeight: 56,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 3,
                  ),
                  titleStyle: BattleText.titleLg,
                ),
            ],
          ),
        ),
        _SettingsSection(
          title: s.battleLanguage,
          hint: s.battleLanguageHint,
          icon: BattleSymbols.translate,
          child: _AdaptiveRow(
            key: const ValueKey('battle-language'),
            children: [
              for (final lang in ['fil', 'en'])
                BattleSelectionTile(
                  key: ValueKey('battle-language-$lang'),
                  title: lang == 'fil' ? s.battleFilipino : s.battleEnglish,
                  state: language == lang
                      ? BattleSelectionState.draft
                      : BattleSelectionState.available,
                  onPressed: pending ? null : () => onLanguage(lang),
                  minimumHeight: 56,
                  indicatorSize: 20,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                ),
            ],
          ),
        ),
        BattleSettingsSummary(count: count, language: language),
        if (error != null) BattleActionError(message: error!),
      ],
    );
  }
}

class BattleJoinView extends StatelessWidget {
  const BattleJoinView({
    super.key,
    required this.controller,
    required this.pending,
    required this.error,
    required this.onChanged,
    required this.onPaste,
    required this.onJoin,
    required this.onBack,
  });
  final TextEditingController controller;
  final bool pending;
  final String? error;
  final VoidCallback onChanged, onPaste, onJoin, onBack;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final p = BattlePalette.of(context);
    final length = controller.text.length;
    final valid = length == 6 || length == 12;
    return BattleFrame(
      sectionSpacing: 24,
      contentTop: 16,
      header: BattleContextHeader(
        title: s.battleJoin,
        onBack: pending ? null : onBack,
      ),
      footer: BattleButton(
        key: const ValueKey('battle-join-room'),
        label: s.battleJoinRoom,
        icon: BattleSymbols.login,
        pending: pending,
        pendingLabel: s.battleJoining,
        onPressed: valid ? onJoin : null,
      ),
      children: [
        BattleSurface(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: p.primaryContainer,
                ),
                child: BattleIcon(
                  BattleSymbols.groupAdd,
                  size: 32,
                  color: p.primary,
                  filled: true,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                s.battleInvitation,
                style: BattleText.titleLg,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                s.battleInvitationHint,
                style: BattleText.bodyMd.copyWith(color: p.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
        BattleSurface(
          radius: 20,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(s.battleRoomCode, style: BattleText.labelMd),
                  Text(
                    s.battleCodeCounter(length),
                    style: BattleText.labelSm.copyWith(
                      color: p.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Semantics(
                label: s.battleRoomCode,
                child: TextField(
                  key: const ValueKey('battle-room-code-input'),
                  controller: controller,
                  enabled: !pending,
                  textAlign: TextAlign.center,
                  textCapitalization: TextCapitalization.characters,
                  autocorrect: false,
                  enableSuggestions: false,
                  maxLength: 12,
                  maxLines: 1,
                  inputFormatters: [BattleCodeFormatter()],
                  onChanged: (_) => onChanged(),
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) {
                    if (valid && !pending) onJoin();
                  },
                  style: BattleText.headlineLg.copyWith(
                    color: p.onSurface,
                    letterSpacing: 2,
                  ),
                  decoration: InputDecoration(
                    counterText: '',
                    filled: true,
                    fillColor: p.surface,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 16,
                    ),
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
                ),
              ),
              const SizedBox(height: 8),
              Text(
                s.battleCodeHelp,
                style: BattleText.labelSm.copyWith(color: p.onSurfaceVariant),
              ),
              if (length > 0 && !valid) ...[
                const SizedBox(height: 8),
                Text(
                  s.battleCodeLengthError,
                  style: BattleText.bodyMd.copyWith(color: p.onSurfaceVariant),
                ),
              ],
              if (error != null) ...[
                const SizedBox(height: 16),
                BattleActionError(message: error!),
              ],
              const SizedBox(height: 16),
              BattleButton(
                key: const ValueKey('battle-paste-code'),
                subtle: true,
                labelStyle: BattleText.labelMd,
                label: s.battlePaste,
                icon: BattleSymbols.contentPaste,
                variant: BattleButtonVariant.secondary,
                minimumHeight: 48,
                verticalPadding: 10,
                onPressed: pending ? null : onPaste,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Normalize before filtering, including lowercase text from real clipboards.
class BattleCodeFormatter extends TextInputFormatter {
  static String normalize(String value) =>
      value.trim().toUpperCase().replaceAll(RegExp('[^A-HJ-NP-Z2-9]'), '');
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = normalize(newValue.text);
    final prefix = normalize(
      newValue.text.substring(
        0,
        newValue.selection.extentOffset.clamp(0, newValue.text.length),
      ),
    );
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(
        offset: prefix.length.clamp(0, text.length),
      ),
    );
  }
}

class BattleWaitingView extends StatelessWidget {
  const BattleWaitingView({
    super.key,
    required this.state,
    required this.code,
    required this.pending,
    required this.copied,
    required this.error,
    required this.onCopy,
    required this.onCancel,
    required this.onRetry,
  });
  final Map<String, dynamic> state;
  final String? code;
  final bool pending, copied;
  final String? error;
  final VoidCallback onCopy, onCancel, onRetry;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final p = BattlePalette.of(context);
    final ownHost = state['slot'] == 1;
    return BattleFrame(
      header: Row(
        children: [
          const BattleMark(size: 36),
          const SizedBox(width: 8),
          Expanded(child: Text(s.battleWaiting, style: BattleText.headlineLg)),
        ],
      ),
      footer: BattleButton(
        key: const ValueKey('battle-forfeit'),
        label: s.battleCancelRoom,
        icon: BattleSymbols.cancel,
        variant: BattleButtonVariant.secondary,
        pending: pending,
        pendingLabel: s.battleCancelling,
        onPressed: onCancel,
      ),
      children: [
        if (error != null)
          BattleActionError(message: error!, onRetry: pending ? null : onRetry),
        BattleSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                s.battleRoomCode,
                style: BattleText.labelMd.copyWith(color: p.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              BattleSurface(
                color: p.primaryContainer,
                radius: 16,
                shadow: false,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: SelectableText(
                  code ?? '—',
                  key: const ValueKey('battle-visible-room-code'),
                  textAlign: TextAlign.center,
                  // The export uses font-title with the display size for codes.
                  style: BattleText.titleLg.copyWith(
                    fontSize: 28,
                    height: 36 / 28,
                    color: p.primary,
                    letterSpacing: 2.8,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              BattleButton(
                key: const ValueKey('battle-copy-code'),
                subtle: true,
                labelStyle: BattleText.labelMd,
                label: s.battleCopyCode,
                icon: BattleSymbols.contentCopy,
                variant: BattleButtonVariant.secondary,
                minimumHeight: 48,
                verticalPadding: 10,
                onPressed: code == null ? null : onCopy,
              ),
              if (copied) ...[
                const SizedBox(height: 8),
                BattleBanner(
                  message: s.battleCodeCopied,
                  icon: BattleSymbols.checkCircle,
                  tone: BattleTone.success,
                  liveRegion: true,
                ),
              ],
            ],
          ),
        ),
        BattleSurface(
          child: Column(
            children: [
              _AdaptiveRow(
                centerMiddle: true,
                children: [
                  _PlayerSlot(
                    name: ownHost
                        ? '${s.battleYou} · ${s.battleHostSlot}'
                        : s.battleHostSlot,
                    member: true,
                  ),
                  Center(
                    child: Semantics(
                      label: s.battleVersus,
                      child: ExcludeSemantics(
                        child: BattleSurface(
                          padding: EdgeInsets.zero,
                          radius: 9999,
                          shadow: false,
                          color: p.accentGoldContainer,
                          border: BorderSide(
                            color: p.accentGold.withValues(alpha: .4),
                          ),
                          child: SizedBox.square(
                            dimension: math.max(
                              38,
                              MediaQuery.textScalerOf(context).scale(26),
                            ),
                            child: Center(
                              child: Text(
                                s.battleVersusShort,
                                style: BattleText.labelMd.copyWith(
                                  color: p.onAccentGoldContainer,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  _PlayerSlot(
                    name: ownHost ? s.battleOpponent : s.battleYou,
                    member: !ownHost || state['opponent_connected'] == true,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Divider(height: 1, color: p.outline),
              const SizedBox(height: 4),
              Text(
                s.battleWaitingHint,
                style: BattleText.bodyMd.copyWith(color: p.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              Text(
                s.battleRoomSnapshot,
                style: BattleText.labelSm.copyWith(color: p.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
        BattleSettingsSummary(
          count: (state['question_count'] as num?)?.toInt(),
          language: state['language']?.toString(),
          waiting: true,
        ),
      ],
    );
  }
}

class _PlayerSlot extends StatelessWidget {
  const _PlayerSlot({required this.name, required this.member});
  final String name;
  final bool member;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (member)
        BattleAvatar(label: name, size: 64, solid: true)
      else
        SizedBox.square(
          dimension: 64,
          child: CustomPaint(
            painter: _WaitingSlotPainter(
              BattlePalette.of(context).surfaceSubtle,
              BattlePalette.of(context).outlineStrong,
            ),
            child: BattleIcon(
              BattleSymbols.personSearch,
              size: 28,
              color: BattlePalette.of(context).onSurfaceVariant,
            ),
          ),
        ),
      const SizedBox(height: 4),
      Text(name, style: BattleText.titleMd, textAlign: TextAlign.center),
      const SizedBox(height: 4),
      BattleBadge(
        label: member ? context.s.battleInRoom : context.s.battleWaitingSlot,
        tone: member ? BattleTone.success : BattleTone.warning,
      ),
    ],
  );
}

/// CSS's decorative dashed empty-slot border, with no presence inference.
class _WaitingSlotPainter extends CustomPainter {
  const _WaitingSlotPainter(this.fill, this.outline);
  final Color fill, outline;
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 1;
    canvas.drawCircle(center, radius, Paint()..color = fill);
    final pen = Paint()
      ..color = outline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final rect = Rect.fromCircle(center: center, radius: radius);
    const segments = 24;
    for (var i = 0; i < segments; i++) {
      canvas.drawArc(
        rect,
        i * 2 * math.pi / segments,
        math.pi / segments,
        false,
        pen,
      );
    }
  }

  @override
  bool shouldRepaint(_WaitingSlotPainter oldDelegate) =>
      oldDelegate.fill != fill || oldDelegate.outline != outline;
}

class BattleContextHeader extends StatelessWidget {
  const BattleContextHeader({
    super.key,
    required this.title,
    required this.onBack,
    this.subtitle,
  });
  final String title;
  final String? subtitle;
  final VoidCallback? onBack;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      BattleIconButton(
        key: const ValueKey('battle-setup-back'),
        label: context.s.battleBack,
        icon: BattleSymbols.arrowBack,
        onPressed: onBack,
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: BattleText.headlineLg),
            if (subtitle != null)
              Text(
                subtitle!,
                style: BattleText.bodyMd.copyWith(
                  color: BattlePalette.of(context).onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    ],
  );
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({
    required this.title,
    required this.hint,
    required this.icon,
    required this.child,
  });
  final String title, hint;
  final IconData icon;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final p = BattlePalette.of(context);
    return BattleSurface(
      radius: 20,
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: p.primaryContainer,
                ),
                child: BattleIcon(icon, size: 20, color: p.primary),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: BattleText.titleMd),
                    Text(
                      hint,
                      style: BattleText.bodyMd.copyWith(
                        color: p.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }
}

class BattleSettingsSummary extends StatelessWidget {
  const BattleSettingsSummary({
    super.key,
    required this.count,
    required this.language,
    this.waiting = false,
  });
  final int? count;
  final String? language;
  final bool waiting;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final p = BattlePalette.of(context);
    final label = language == 'fil'
        ? s.battleFilipino
        : language == 'en'
        ? s.battleEnglish
        : '—';
    return BattleSurface(
      radius: 20,
      shadow: false,
      color: p.surfaceSubtle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!waiting) ...[
            Text(
              s.battleSummary,
              style: BattleText.labelMd.copyWith(color: p.onSurfaceSubtle),
            ),
            const SizedBox(height: 8),
          ],
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  BattleIcon(
                    waiting ? BattleSymbols.tune : BattleSymbols.group,
                    size: 18,
                    color: p.primary,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      waiting ? s.battleSettings : s.battleTwoPlayers,
                      style: BattleText.bodyMd,
                    ),
                  ),
                ],
              ),
              BattleBadge(
                card: true,
                label: count == null
                    ? '— · $label'
                    : s.battleConfiguration(count!, label),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class BattleActionError extends StatelessWidget {
  const BattleActionError({super.key, required this.message, this.onRetry});
  final String message;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) =>
      BattleRequestRecovery(message: message, onRetry: onRetry);
}

/// Preserve reference columns at ordinary text sizes; stack before labels crowd.
class _AdaptiveRow extends StatelessWidget {
  const _AdaptiveRow({
    super.key,
    required this.children,
    this.centerMiddle = false,
  });
  final List<Widget> children;
  final bool centerMiddle;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final stacked =
          MediaQuery.textScalerOf(context).scale(16) > 21 ||
          constraints.maxWidth < 250;
      if (stacked) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              children[i],
            ],
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            if (centerMiddle && i == 1)
              children[i]
            else
              Expanded(child: children[i]),
          ],
        ],
      );
    },
  );
}
