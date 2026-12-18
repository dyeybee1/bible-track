import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/battle_repository.dart';
import '../../data/books_data.dart';
import '../../settings_scope.dart';
import 'theme/battle_theme.dart';
import 'views/battle_lobby_views.dart';
import 'views/battle_selection_views.dart';
import 'views/battle_quiz_views.dart';
import 'views/battle_result_views.dart';
import 'widgets/battle_frame.dart';
import 'widgets/battle_feedback.dart';
import 'widgets/battle_icons.dart';

class BattleScreen extends StatefulWidget {
  const BattleScreen({
    super.key,
    required this.repository,
    this.onFocusChanged,
    this.navigationClearance = 0,
    this.isCurrent = true,
  });

  final BattleRepository? repository;
  final ValueChanged<bool>? onFocusChanged;
  final double navigationClearance;
  final bool isCurrent;

  @override
  State<BattleScreen> createState() => _BattleScreenState();
}

class _BattleScreenState extends State<BattleScreen> {
  late final BattleRepository _repository =
      widget.repository ?? const DisabledBattleRepository();
  final _codeController = TextEditingController();
  StreamSubscription<void>? _roomSubscription;
  String? _watchedRoomId;
  Timer? _heartbeatTimer;
  Timer? _clockTimer;
  Map<String, dynamic>? _state;
  Map<String, dynamic>? _myStats;
  List<Map<String, dynamic>> _publicStats = const [];
  List<String> _eligibleBooks = const [];
  String? _roomId;
  String? _roomCode;
  String? _selectedBook;
  String? _error;
  String _language = 'en';
  int _questionCount = 5;
  int _secondsLeft = 0;
  bool _working = false;
  bool _loading = true;
  bool _randomBook = false;
  int? _stateVersion;
  bool _deadlineRefreshSent = false;
  String? _entryMode;
  bool _statsLoading = false;
  String? _statsError;
  bool _copied = false;
  bool? _reportedFocus;
  bool _confirmingExit = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _language = SettingsScope.of(context).language;
  }

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    WidgetsBinding.instance.addPostFrameCallback((_) => _resume());
  }

  @override
  void dispose() {
    _roomSubscription?.cancel();
    _heartbeatTimer?.cancel();
    _clockTimer?.cancel();
    unawaited(_repository.stopWatching());
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _resume() async {
    if (!_repository.isSignedIn) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final room = await _repository.resumeRoom();
      if (room['active'] == true) {
        await _applyState(room);
      } else {
        await _loadStats();
      }
    } catch (_) {
      // Opening the Battle tab remains usable if the optional resume lookup fails.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadStats() async {
    if (_statsLoading) return;
    setState(() {
      _statsLoading = true;
      _statsError = null;
    });
    try {
      final values = await Future.wait([
        _repository.getMyStats(),
        _repository.getLeaderboard(limit: 10),
      ]);
      if (!mounted) return;
      setState(() {
        _myStats = values[0] as Map<String, dynamic>;
        _publicStats = values[1] as List<Map<String, dynamic>>;
      });
    } catch (error) {
      if (mounted) setState(() => _statsError = error.toString());
    } finally {
      if (mounted) setState(() => _statsLoading = false);
    }
  }

  Future<void> _applyState(Map<String, dynamic> state) async {
    if (!mounted) return;
    final roomId = state['room_id']?.toString();
    final incomingVersion = (state['state_version'] as num?)?.toInt();
    if (roomId != null &&
        roomId == _roomId &&
        incomingVersion != null &&
        _stateVersion != null &&
        incomingVersion < _stateVersion!) {
      return;
    }
    final isNewRoom = roomId != null && roomId != _roomId;
    final hasConfirmedBook = state['my_book_id'] is String;
    final hasConfirmedRandom = state['my_random'] == true;
    setState(() {
      _state = Map<String, dynamic>.from(state);
      _entryMode = null;
      _roomId = roomId;
      if (isNewRoom) {
        _selectedBook = null;
        _randomBook = false;
        _copied = false;
      }
      _roomCode = state['room_code']?.toString() ?? _roomCode;
      _error = null;
      _deadlineRefreshSent = false;
      _language = (state['language'] as String?) ?? _language;
      _questionCount =
          (state['question_count'] as num?)?.toInt() ?? _questionCount;
      _stateVersion = isNewRoom
          ? incomingVersion
          : (incomingVersion ?? _stateVersion);
      // Server-confirmed choices replace the draft. An empty server field means
      // "not confirmed" and must never erase a local, unsubmitted selection.
      if (hasConfirmedBook) {
        _selectedBook = state['my_book_id'] as String;
        _randomBook = false;
      } else if (hasConfirmedRandom) {
        _selectedBook = null;
        _randomBook = true;
      }
    });
    _heartbeatTimer?.cancel();
    if (roomId == null) return;
    await _watch(roomId);
    if (_isActive(state['status']?.toString())) {
      _heartbeatTimer = Timer.periodic(
        const Duration(seconds: 10),
        (_) => _heartbeat(),
      );
    }
    if (state['status'] == 'book_selection') await _loadEligibleBooks();
  }

  bool _isActive(String? status) => const {
    'waiting_for_player',
    'book_selection',
    'rps_round',
    'rps_reveal',
    'question_open',
    'question_reveal',
  }.contains(status);

  Future<void> _watch(String roomId) async {
    if (_watchedRoomId == roomId && _roomSubscription != null) return;
    await _roomSubscription?.cancel();
    _watchedRoomId = roomId;
    _roomSubscription = _repository.watchRoom(roomId).listen((_) => _refresh());
  }

  Future<void> _loadEligibleBooks() async {
    try {
      final ids = await _repository.eligibleBooks(_language, _questionCount);
      if (mounted) setState(() => _eligibleBooks = ids);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _refresh() async {
    final roomId = _roomId;
    if (roomId == null || _working) return;
    try {
      await _applyState(await _repository.getState(roomId));
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _heartbeat() async {
    final roomId = _roomId;
    if (roomId == null || _working) return;
    try {
      await _applyState(await _repository.heartbeat(roomId));
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _tick() async {
    if (!mounted) return;
    final raw = _state?['deadline_at'];
    final deadline = raw is String ? DateTime.tryParse(raw)?.toLocal() : null;
    final left = deadline == null
        ? 0
        : deadline.difference(DateTime.now()).inSeconds.clamp(0, 999);
    if (left != _secondsLeft) setState(() => _secondsLeft = left);
    if (deadline != null &&
        !deadline.isAfter(DateTime.now()) &&
        !_deadlineRefreshSent) {
      _deadlineRefreshSent = true;
      await _refresh();
    }
  }

  Future<void> _run(Future<Map<String, dynamic>> Function() action) async {
    if (_working) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await _applyState(await action());
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _createRoom() async {
    if (_working) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final created = await _repository.createRoom(_language, _questionCount);
      _roomCode = created.code;
      await _applyState({...created.state, 'room_code': created.code});
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _joinRoom() =>
      _run(() => _repository.joinRoom(_codeController.text));

  String _bookName(String id) {
    for (final book in allBooks) {
      if (book.id == id) return book.nameFor(_language);
    }
    return id;
  }

  void _reportFocus(bool focused) {
    if (_reportedFocus == focused) return;
    _reportedFocus = focused;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onFocusChanged?.call(focused);
    });
  }

  void _backToLobby() {
    if (_working) return;
    setState(() {
      _entryMode = null;
      _error = null;
    });
  }

  Future<void> _pasteCode() async {
    if (_working) return;
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      if (!mounted || _working || _entryMode != 'join') return;
      final text = BattleCodeFormatter.normalize(data?.text ?? '');
      setState(() {
        _codeController.text = text.substring(0, text.length.clamp(0, 12));
        _error = text.isEmpty ? context.s.battleClipboardEmpty : null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _copyCode(String code) async {
    try {
      await Clipboard.setData(ClipboardData(text: code));
      if (mounted) setState(() => _copied = true);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final state = _state;
    final status = state?['status']?.toString();
    final focused = _entryMode != null || state != null;
    _reportFocus(focused);
    final Widget page;
    if (_loading || !_repository.isSignedIn) {
      page = BattleTheme(
        child: BattleFrame(
          header: const BattleHomeHeader(),
          bottomClearance: widget.navigationClearance,
          children: [
            BattleRecoveryCard(
              title: _loading ? s.battleLoading : s.battleSignIn,
              message: _loading ? s.battleLoadingHint : s.battleSignInHint,
              tone: BattleTone.primary,
              icon: _loading
                  ? BattleSymbols.hourglassTop
                  : BattleSymbols.person,
            ),
          ],
        ),
      );
    } else if (state == null) {
      page = BattleTheme(
        child: _entryMode == 'host'
            ? BattleHostView(
                count: _questionCount,
                language: _language,
                pending: _working,
                error: _error,
                onCount: (value) => setState(() => _questionCount = value),
                onLanguage: (value) => setState(() => _language = value),
                onCreate: _createRoom,
                onBack: _backToLobby,
              )
            : _entryMode == 'join'
            ? BattleJoinView(
                controller: _codeController,
                pending: _working,
                error: _error,
                onChanged: () => setState(() => _error = null),
                onPaste: _pasteCode,
                onJoin: _joinRoom,
                onBack: _backToLobby,
              )
            : BattleHomeView(
                stats: _myStats,
                rankings: _publicStats,
                loading: _statsLoading,
                error: _statsError,
                onRetry: _loadStats,
                navigationClearance: widget.navigationClearance,
                onHost: () => setState(() {
                  _entryMode = 'host';
                  _error = null;
                }),
                onJoin: () => setState(() {
                  _entryMode = 'join';
                  _error = null;
                }),
              ),
      );
    } else if (status == 'waiting_for_player') {
      final code = _roomCode ?? state['room_code']?.toString();
      page = BattleTheme(
        child: BattleWaitingView(
          state: state,
          code: code,
          pending: _working,
          copied: _copied,
          error: _error,
          onCopy: () {
            if (code != null) _copyCode(code);
          },
          onCancel: () => _confirmForfeit(cancelRoom: true),
          onRetry: _refresh,
        ),
      );
    } else if (status == 'book_selection') {
      page = BattleTheme(
        child: BattleBookView(
          key: ValueKey('battle-books-$_roomId'),
          eligibleIds: _eligibleBooks,
          selectedId: _selectedBook,
          random: _randomBook,
          confirmed:
              state['my_book_id'] is String || state['my_random'] == true,
          opponentConfirmed: state['opponent_book_selected'] == true,
          pending: _working,
          error: _error,
          onSelect: (id, random) => setState(() {
            _selectedBook = id;
            _randomBook = random;
          }),
          onConfirm: () => _run(
            () => _repository.chooseBook(
              _roomId!,
              bookId: _randomBook ? null : _selectedBook,
              random: _randomBook,
            ),
          ),
          onForfeit: () => _confirmForfeit(),
          onRetry: _refresh,
        ),
      );
    } else if (status == 'rps_round') {
      page = BattleTheme(
        child: BattleRpsView(
          key: ValueKey('battle-rps-$_roomId-${state['current_rps_round']}'),
          secondsLeft: _secondsLeft,
          submitted: state['my_rps_submitted'] == true,
          opponentSubmitted: state['opponent_rps_submitted'] == true,
          pending: _working,
          error: _error,
          onMove: (move) => _run(() => _repository.submitRps(_roomId!, move)),
          onForfeit: () => _confirmForfeit(),
          onRetry: _refresh,
        ),
      );
    } else if (status == 'rps_reveal') {
      page = BattleTheme(
        child: BattleRpsRevealView(
          state: state,
          secondsLeft: _secondsLeft,
          pending: _working,
          error: _error,
          bookName: _bookName,
          onForfeit: () => _confirmForfeit(),
          onRetry: _refresh,
        ),
      );
    } else if (status == 'question_open' || status == 'question_reveal') {
      final question = state['question'];
      page = BattleTheme(
        child: BattleQuizView(
          key: ValueKey(
            'battle-quiz-$_roomId-${question is Map ? question['number'] : null}',
          ),
          state: state,
          secondsLeft: _secondsLeft,
          pending: _working,
          error: _error,
          bookName: _bookName,
          onAnswer: (option) => _run(
            () => _repository.submitAnswer(
              _roomId!,
              (question['number'] as num).toInt(),
              option,
            ),
          ),
          onForfeit: () => _confirmForfeit(),
          onRetry: _refresh,
        ),
      );
    } else {
      page = BattleTheme(
        child: BattleResultView(
          state: state,
          pending: _working,
          error: _error,
          bookName: _bookName,
          onReturn: _returnFromResult,
          onRetry: _refresh,
        ),
      );
    }
    return PopScope<Object?>(
      canPop: !widget.isCurrent || !focused,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop || !widget.isCurrent || _working) return;
        if (_entryMode != null) {
          _backToLobby();
        } else if (_isActive(status)) {
          _confirmForfeit(cancelRoom: status == 'waiting_for_player');
        }
      },
      child: page,
    );
  }

  Future<void> _returnFromResult() async {
    await _roomSubscription?.cancel();
    _roomSubscription = null;
    _watchedRoomId = null;
    await _repository.stopWatching();
    setState(() {
      _state = null;
      _roomId = null;
      _roomCode = null;
      _eligibleBooks = const [];
    });
    await _loadStats();
  }

  Future<void> _confirmForfeit({bool cancelRoom = false}) async {
    if (_working || _confirmingExit) return;
    _confirmingExit = true;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => BattleTheme(
        child: BattleSurrenderDialog(
          cancelRoom: cancelRoom,
          onStay: () => Navigator.pop(dialogContext, false),
          onConfirm: () => Navigator.pop(dialogContext, true),
        ),
      ),
    );
    _confirmingExit = false;
    if (confirm == true && mounted && !_working && _roomId != null) {
      await _run(() => _repository.forfeit(_roomId!));
    }
  }
}
