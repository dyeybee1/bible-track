import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/account_controller.dart';
import '../../data/battle_repository.dart';
import '../../data/cloud_repository.dart';
import '../../data/progress_controller.dart';
import '../../data/quiz_repository.dart';
import '../../settings_scope.dart';
import '../../widgets/floating_pill_nav.dart';
import '../books/books_screen.dart';
import '../battle/battle_screen.dart';
import '../battle/theme/battle_theme.dart';
import '../battle/widgets/battle_navigation.dart';
import '../leaderboard/leaderboard_screen.dart';
import '../spinner/spinner_screen.dart';

/// Main tabs: Books, Leaderboard, and Battle.
/// Profile and the spinner open as pushed routes.
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.progress,
    required this.account,
    required this.cloud,
    required this.quizRepo,
    this.battleRepository,
  });

  final ProgressController progress;
  final AccountController account;
  final CloudRepository cloud;
  final QuizRepository quizRepo;
  final BattleRepository? battleRepository;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  bool _battleFocused = false;
  bool _hintChecked = false;
  bool _showSpinHint = false;
  Timer? _hintTimer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hintChecked) return;
    _hintChecked = true;
    final settings = SettingsScope.of(context);
    if (settings.spinHintSeen) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      settings.markSpinHintSeen();
      setState(() => _showSpinHint = true);
      _hintTimer = Timer(const Duration(seconds: 6), _dismissSpinHint);
    });
  }

  void _dismissSpinHint() {
    _hintTimer?.cancel();
    if (_showSpinHint && mounted) setState(() => _showSpinHint = false);
  }

  @override
  void dispose() {
    _hintTimer?.cancel();
    super.dispose();
  }

  void _openSpinner() {
    _dismissSpinHint();
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => SpinnerScreen(
          progress: widget.progress,
          account: widget.account,
          cloud: widget.cloud,
          quizRepo: widget.quizRepo,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.s;
    final padding = MediaQuery.paddingOf(context);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _dismissSpinHint(),
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            IndexedStack(
              index: _index,
              children: [
                BooksScreen(
                  progress: widget.progress,
                  account: widget.account,
                  cloud: widget.cloud,
                  quizRepo: widget.quizRepo,
                  onSpin: _openSpinner,
                  showSpinHint: _showSpinHint,
                ),
                LeaderboardScreen(
                  progress: widget.progress,
                  account: widget.account,
                  cloud: widget.cloud,
                ),
                BattleScreen(
                  repository: widget.battleRepository,
                  isCurrent: _index == 2,
                  navigationClearance: BattleNavigation.clearanceOf(context),
                  onFocusChanged: (value) {
                    if (mounted && _battleFocused != value) {
                      setState(() => _battleFocused = value);
                    }
                  },
                ),
              ],
            ),
            if (MediaQuery.viewInsetsOf(context).bottom == 0 &&
                !(_index == 2 && _battleFocused))
              Positioned(
                left: padding.left + 16,
                right: padding.right + 16,
                bottom: padding.bottom + (_index == 2 ? 16 : 12),
                child: Center(
                  child: _index == 2
                      ? BattleTheme(
                          child: BattleNavigation(
                            onDestinationSelected: (i) {
                              _dismissSpinHint();
                              setState(() => _index = i);
                            },
                          ),
                        )
                      : FloatingPillNav(
                          selectedIndex: _index,
                          onDestinationSelected: (i) {
                            _dismissSpinHint();
                            setState(() => _index = i);
                          },
                          destinations: [
                            FloatingPillDestination(
                              icon: Icons.menu_book_outlined,
                              selectedIcon: Icons.menu_book,
                              label: strings.navBooks,
                            ),
                            FloatingPillDestination(
                              icon: Icons.emoji_events_outlined,
                              selectedIcon: Icons.emoji_events,
                              label: strings.navLeaderboard,
                            ),
                            FloatingPillDestination(
                              icon: Icons.sports_esports_outlined,
                              selectedIcon: Icons.sports_esports,
                              label: strings.navBattle,
                            ),
                          ],
                        ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
