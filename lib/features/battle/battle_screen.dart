import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/battle_repository.dart';
import '../../data/books_data.dart';
import '../../settings_scope.dart';
import '../../widgets/app_header.dart';

class BattleScreen extends StatefulWidget {
  const BattleScreen({super.key, required this.repository});

  final BattleRepository? repository;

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
    } catch (_) {
      // Battle stays playable if the optional statistics request is unavailable.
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

  String _label(String status) {
    final s = context.s;
    return switch (status) {
      'waiting_for_player' => s.battleWaiting,
      'book_selection' => s.battleChooseBook,
      'rps_round' => s.battleRpsTitle,
      'rps_reveal' => s.battleRpsRevealing,
      'question_open' || 'question_reveal' => s.battleQuestion,
      'completed' => s.battleTitle,
      'forfeited' => s.battleTitle,
      'abandoned' => s.battleAbandoned,
      'expired' => s.battleExpired,
      _ => s.battleTitle,
    };
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final state = _state;
    final status = state?['status']?.toString();
    return Scaffold(
      appBar: appHeader(
        context,
        title: _entryMode == 'host'
            ? s.battleHostSetup
            : _entryMode == 'join'
            ? s.battleJoinSetup
            : s.battleTitle,
        root: true,
        leading: _entryMode == null
            ? null
            : IconButton(
                key: const ValueKey('battle-setup-back'),
                tooltip: s.chapterClose,
                onPressed: () => setState(() {
                  _entryMode = null;
                  _error = null;
                }),
                icon: const Icon(Icons.arrow_back),
              ),
      ),
      body: _loading
          ? Center(child: Text(s.battleLoading))
          : !_repository.isSignedIn
          ? _centerMessage(s.battleSignIn)
          : state == null
          ? _entryMode == 'host'
                ? _hostSetup()
                : _entryMode == 'join'
                ? _joinSetup()
                : _lobby()
          : _matchView(state, status ?? ''),
    );
  }

  Widget _centerMessage(String text) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );

  Widget _lobby() {
    final s = context.s;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 36),
      children: [
        Center(
          child: Text(
            s.battleSubtitle,
            style: Theme.of(context).textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
        ),
        if (_myStats != null) _statsPanel(),
        const SizedBox(height: 24),
        FilledButton.icon(
          key: const ValueKey('battle-host'),
          onPressed: _working
              ? null
              : () => setState(() => _entryMode = 'host'),
          icon: const Icon(Icons.add_link),
          label: Text(s.battleHost),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          key: const ValueKey('battle-join'),
          onPressed: _working
              ? null
              : () => setState(() => _entryMode = 'join'),
          icon: const Icon(Icons.login),
          label: Text(s.battleJoin),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
          ),
        ),
        if (_working)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          ),
        if (_error != null) _errorPanel(),
      ],
    );
  }

  Widget _hostSetup() {
    final s = context.s;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 36),
      children: [
        Center(
          child: Text(
            s.battleHostSetup,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        const SizedBox(height: 20),
        DropdownButtonFormField<int>(
          key: const ValueKey('battle-question-count'),
          initialValue: _questionCount,
          decoration: InputDecoration(labelText: s.battleQuestionCount),
          items: [5, 10, 15]
              .map(
                (count) =>
                    DropdownMenuItem(value: count, child: Text('$count')),
              )
              .toList(),
          onChanged: _working
              ? null
              : (value) => setState(() => _questionCount = value ?? 5),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          key: const ValueKey('battle-language'),
          initialValue: _language,
          decoration: InputDecoration(labelText: s.battleLanguage),
          items: [
            DropdownMenuItem(value: 'en', child: Text(s.battleEnglish)),
            DropdownMenuItem(value: 'fil', child: Text(s.battleFilipino)),
          ],
          onChanged: _working
              ? null
              : (value) => setState(() => _language = value ?? 'en'),
        ),
        const SizedBox(height: 18),
        FilledButton.icon(
          key: const ValueKey('battle-create-room'),
          onPressed: _working ? null : _createRoom,
          icon: const Icon(Icons.add_link),
          label: Text(s.battleCreateRoom),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        ),
        if (_working)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          ),
        if (_error != null) _errorPanel(),
      ],
    );
  }

  Widget _joinSetup() {
    final s = context.s;
    final codeLength = _codeController.text.length;
    final validLength = codeLength == 6 || codeLength == 12;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 36),
      children: [
        Center(
          child: Text(
            s.battleJoinSetup,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        const SizedBox(height: 20),
        TextField(
          key: const ValueKey('battle-room-code-input'),
          controller: _codeController,
          onChanged: (_) => setState(() {}),
          textCapitalization: TextCapitalization.characters,
          maxLength: 12,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp('[A-HJ-NP-Z2-9]')),
          ],
          decoration: InputDecoration(
            labelText: s.battleRoomCode,
            hintText: s.battleEnterCode,
          ),
        ),
        OutlinedButton.icon(
          key: const ValueKey('battle-join-room'),
          onPressed: _working || !validLength ? null : _joinRoom,
          icon: const Icon(Icons.login),
          label: Text(s.battleJoinRoom),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
          ),
        ),
        if (_working)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          ),
        if (_error != null) _errorPanel(),
      ],
    );
  }

  Widget _statsPanel() {
    final s = context.s;
    final stats = _myStats!;
    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.battleMyStats,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                Text('${s.battleWins}: ${stats['wins'] ?? 0}'),
                Text('${s.battleMatches}: ${stats['matches_played'] ?? 0}'),
                Text(
                  '${s.battleCorrectAnswers}: ${stats['correct_answers'] ?? 0}',
                ),
              ],
            ),
            if (_publicStats.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: EdgeInsets.zero,
                title: Text(s.battleLeaderboard),
                children: [
                  for (var i = 0; i < _publicStats.length; i++)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${i + 1}. ${_publicStats[i]['username'] ?? s.navProfile}',
                      ),
                      subtitle: Text(
                        '${s.battleWins}: ${_publicStats[i]['wins'] ?? 0}  ·  '
                        '${s.battleCorrectAnswers}: ${_publicStats[i]['correct_answers'] ?? 0}',
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _matchView(Map<String, dynamic> state, String status) {
    final s = context.s;
    final roomCode = _roomCode ?? state['room_code']?.toString();
    return ListView(
      key: const ValueKey('battle-match-view'),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      children: [
        if (status == 'waiting_for_player') _waitingRoom(state, roomCode),
        if (status != 'waiting_for_player') ...[
          Text(
            _label(status),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 12),
        ],
        if (status == 'book_selection') _bookSelection(state),
        if (status == 'rps_round') _rps(state),
        if (status == 'rps_reveal') _rpsReveal(state),
        if (status == 'question_open' || status == 'question_reveal')
          _question(state),
        if (const {
          'completed',
          'forfeited',
          'abandoned',
          'expired',
        }.contains(status))
          _result(state),
        const SizedBox(height: 20),
        if (_isActive(status))
          OutlinedButton.icon(
            key: const ValueKey('battle-forfeit'),
            onPressed: _working
                ? null
                : () => _confirmForfeit(
                    cancelRoom: status == 'waiting_for_player',
                  ),
            icon: Icon(
              status == 'waiting_for_player'
                  ? Icons.cancel_outlined
                  : Icons.flag_outlined,
            ),
            label: Text(
              status == 'waiting_for_player'
                  ? s.battleCancelRoom
                  : s.battleForfeit,
            ),
          ),
        if (_working)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          ),
        if (_error != null) _errorPanel(),
      ],
    );
  }

  Widget _waitingRoom(Map<String, dynamic> state, String? roomCode) {
    final s = context.s;
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _label('waiting_for_player'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 10),
                Text(s.battleWaitingHint, textAlign: TextAlign.center),
                if (roomCode != null) ...[
                  const SizedBox(height: 22),
                  SelectableText(
                    roomCode,
                    key: const ValueKey('battle-visible-room-code'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.displaySmall?.copyWith(
                      letterSpacing: 8,
                      fontWeight: FontWeight.bold,
                      color: scheme.primary,
                    ),
                  ),
                  Center(
                    child: TextButton.icon(
                      key: const ValueKey('battle-copy-code'),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: roomCode));
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(s.battleCodeCopied)),
                          );
                        }
                      },
                      icon: const Icon(Icons.copy),
                      label: Text(s.battleCopyCode),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                _connectionStatus(
                  state['my_connected'] == false
                      ? s.battleHostDisconnected
                      : s.battleHostConnected,
                  state['my_connected'] != false,
                ),
                const SizedBox(height: 8),
                _connectionStatus(
                  state['opponent_connected'] == true
                      ? s.battleOpponentConnected
                      : s.battleOpponentWaiting,
                  state['opponent_connected'] == true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _connectionStatus(String text, bool connected) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Icon(
        connected ? Icons.circle : Icons.circle_outlined,
        size: 12,
        color: connected
            ? Theme.of(context).colorScheme.primary
            : Theme.of(context).colorScheme.outline,
      ),
      const SizedBox(width: 8),
      Text(text),
    ],
  );

  Widget _bookSelection(Map<String, dynamic> state) {
    final s = context.s;
    final ids = _eligibleBooks;
    final confirmed =
        state['my_book_id'] is String || state['my_random'] == true;
    const randomValue = '__battle_random__';
    final selectedValue = confirmed
        ? (state['my_random'] == true
              ? randomValue
              : state['my_book_id'] as String)
        : (_randomBook ? randomValue : _selectedBook);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        if (ids.isEmpty) const LinearProgressIndicator(),
        if (ids.isNotEmpty)
          DropdownButtonFormField<String>(
            key: const ValueKey('battle-book-choice'),
            initialValue: selectedValue,
            decoration: InputDecoration(
              labelText: s.battleChooseBook,
              hintText: s.battleSelectBookHint,
              suffixIcon: confirmed
                  ? Icon(
                      Icons.check_circle,
                      color: Theme.of(context).colorScheme.primary,
                    )
                  : null,
            ),
            items: [
              DropdownMenuItem<String>(
                value: randomValue,
                child: Text(s.battleRandomBook),
              ),
              ...ids.map(
                (id) => DropdownMenuItem<String>(
                  value: id,
                  child: Text(_bookName(id)),
                ),
              ),
            ],
            onChanged: _working || confirmed
                ? null
                : (value) => setState(() {
                    _selectedBook = value == randomValue ? null : value;
                    _randomBook = value == randomValue;
                  }),
          ),
        if (ids.isNotEmpty) const SizedBox(height: 12),
        if (ids.isNotEmpty)
          FilledButton(
            key: const ValueKey('battle-confirm-book'),
            onPressed:
                _working ||
                    confirmed ||
                    (ids.isNotEmpty && !_randomBook && _selectedBook == null)
                ? null
                : () => _run(
                    () => _repository.chooseBook(
                      _roomId!,
                      bookId: _randomBook ? null : _selectedBook,
                      random: _randomBook,
                    ),
                  ),
            child: _working
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 8),
                      Text(s.battleConfirmingBook),
                    ],
                  )
                : Text(confirmed ? s.battleBookConfirmed : s.battleSubmitBook),
          ),
        if (confirmed && state['opponent_book_selected'] != true)
          Text(s.battleWaitingOpponent, textAlign: TextAlign.center),
        if (state['opponent_book_selected'] == true)
          Text(
            confirmed ? s.battleOpponentConfirmed : s.battleOpponentSelecting,
            textAlign: TextAlign.center,
          ),
      ],
    );
  }

  Widget _rps(Map<String, dynamic> state) {
    final s = context.s;
    final submitted = state['my_rps_submitted'] == true;
    final moves = <(String, String, IconData)>[
      ('rock', s.battleRock, Icons.pan_tool_outlined),
      ('paper', s.battlePaper, Icons.back_hand_outlined),
      ('scissors', s.battleScissors, Icons.content_cut),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('${s.battleRpsPrompt} · ${_secondsLeft}s'),
        const SizedBox(height: 12),
        for (final move in moves)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: OutlinedButton.icon(
              key: ValueKey('battle-rps-${move.$1}'),
              onPressed: _working || submitted
                  ? null
                  : () => _run(() => _repository.submitRps(_roomId!, move.$1)),
              icon: Icon(move.$3),
              label: Text(move.$2),
            ),
          ),
        if (submitted) Text(s.battleWaitingOpponent),
      ],
    );
  }

  Widget _rpsReveal(Map<String, dynamic> state) {
    final s = context.s;
    final result = state['rps_result']?.toString();
    final winnerSlot = (state['rps_winner_slot'] as num?)?.toInt();
    final mySlot = (state['slot'] as num?)?.toInt();
    final draw = result == 'draw';
    final yourWinner = !draw && winnerSlot == mySlot;
    final myMove = _moveLabel(state['my_rps_choice']?.toString());
    final opponentMove = _moveLabel(state['opponent_rps_choice']?.toString());
    final myBook = state['my_book_id'] is String
        ? _bookName(state['my_book_id'] as String)
        : s.battleRandomBook;
    final opponentBook = state['opponent_book_id'] is String
        ? _bookName(state['opponent_book_id'] as String)
        : s.battleRandomBook;
    final winnerBookId = state['selected_book_id']?.toString();
    return Card(
      key: const ValueKey('battle-rps-reveal'),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              s.battleRpsRevealing,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            _rpsPlayerCard(
              s.battleYou,
              myMove,
              myBook,
              !draw && winnerSlot == mySlot,
            ),
            const SizedBox(height: 10),
            _rpsPlayerCard(
              s.battleOpponent,
              opponentMove,
              opponentBook,
              !draw && winnerSlot != mySlot,
            ),
            const SizedBox(height: 18),
            Text(
              draw
                  ? s.battleRpsDraw
                  : '${s.battleRpsWinner}: ${yourWinner ? s.battleYou : s.battleOpponent}',
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
            if (!draw && winnerBookId != null) ...[
              const SizedBox(height: 12),
              Text(s.battleQuestionSource, textAlign: TextAlign.center),
              Text(
                _bookName(winnerBookId),
                key: const ValueKey('battle-rps-winning-book'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Text(
              '${s.battleNextRound}: $_secondsLeft',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _rpsPlayerCard(String player, String move, String book, bool winner) =>
      Card(
        color: winner ? Theme.of(context).colorScheme.primaryContainer : null,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(
                winner ? Icons.emoji_events_outlined : Icons.person_outline,
                size: 28,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(player, style: Theme.of(context).textTheme.titleSmall),
                    Text(
                      '$move · $book',
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ],
                ),
              ),
              if (winner) const Icon(Icons.check_circle),
            ],
          ),
        ),
      );

  String _moveLabel(String? move) {
    final s = context.s;
    return switch (move) {
      'rock' => s.battleRock,
      'paper' => s.battlePaper,
      'scissors' => s.battleScissors,
      _ => '—',
    };
  }

  Widget _question(Map<String, dynamic> state) {
    final s = context.s;
    final question = state['question'] is Map
        ? Map<String, dynamic>.from(state['question'] as Map)
        : null;
    if (question == null) return Text(s.battleLoading);
    final options = question['options'] is List
        ? (question['options'] as List).cast<String>()
        : const <String>[];
    final answered = question['selected_option'] != null;
    final revealed = question['revealed'] == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        LinearProgressIndicator(value: _secondsLeft / 10),
        const SizedBox(height: 8),
        Text(
          '${s.battleQuestion} ${question['number'] ?? ''} / ${state['question_count'] ?? ''} · ${_secondsLeft}s',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(height: 12),
        Text(
          question['prompt']?.toString() ?? '',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 14),
        for (var i = 0; i < options.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: OutlinedButton(
              key: ValueKey('battle-answer-$i'),
              onPressed: _working || answered || revealed
                  ? null
                  : () => _run(
                      () => _repository.submitAnswer(
                        _roomId!,
                        (question['number'] as num).toInt(),
                        i,
                      ),
                    ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(options[i]),
              ),
            ),
          ),
        if (answered && !revealed) Text(s.battleWaitingOpponent),
        if (revealed) ...[
          const SizedBox(height: 8),
          Text(
            question['is_correct'] == true
                ? s.battleCorrect
                : s.battleIncorrect,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (question['explanation'] is String)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(question['explanation'] as String),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              '${s.battleScore}: ${state['scores']?['player1'] ?? 0} – ${state['scores']?['player2'] ?? 0}',
            ),
          ),
        ],
      ],
    );
  }

  Widget _result(Map<String, dynamic> state) {
    final s = context.s;
    final outcome = state['result_outcome']?.toString();
    final slot = (state['slot'] as num?)?.toInt();
    final title = outcome == 'abandoned'
        ? s.battleAbandoned
        : outcome == 'draw'
        ? s.battleDraw
        : outcome == 'player_1' || outcome == 'player_2'
        ? ((outcome == 'player_1') == (slot == 1) ? s.battleWon : s.battleLost)
        : (outcome == 'forfeit_player_1' || outcome == 'forfeit_player_2')
        ? ((outcome == 'forfeit_player_1') != (slot == 1)
              ? s.battleWon
              : s.battleLost)
        : s.battleExpired;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 12),
        Text(
          '${s.battleScore}: ${state['scores']?['player1'] ?? 0} – ${state['scores']?['player2'] ?? 0}',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: () async {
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
          },
          child: Text(s.battleNoActiveRoom),
        ),
      ],
    );
  }

  Future<void> _confirmForfeit({bool cancelRoom = false}) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          cancelRoom
              ? context.s.battleCancelRoomConfirm
              : context.s.battleForfeitConfirm,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.s.chapterClose),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              cancelRoom ? context.s.battleCancelRoom : context.s.battleForfeit,
            ),
          ),
        ],
      ),
    );
    if (confirm == true) await _run(() => _repository.forfeit(_roomId!));
  }

  Widget _errorPanel() => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Material(
      color: Theme.of(context).colorScheme.errorContainer,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          _error!,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onErrorContainer,
          ),
        ),
      ),
    ),
  );
}
