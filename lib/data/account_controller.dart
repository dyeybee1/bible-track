import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:hive_ce/hive.dart';

import '../models/sync_status.dart';
import 'auth_service.dart';
import 'cloud_repository.dart';
import 'progress_controller.dart';
import 'reading_progress_repository.dart';
import 'settings_controller.dart';
import 'network_recovery_stub.dart'
    if (dart.library.html) 'network_recovery_web.dart';

enum AuthPhase { loading, signedOut, guest, needsUsername, ready }

typedef AccountStorageResolver =
    Future<({Box<dynamic> progress, Box<dynamic> profile})> Function(
      String scope,
    );

/// Holds the active Supabase identity and selects local state by account UUID.
/// Selects an isolated local partition and synchronizes authenticated progress.
class AccountController extends ChangeNotifier with WidgetsBindingObserver {
  AccountController({
    required AuthService auth,
    required ProgressController progress,
    required SettingsController settings,
    this.cloud,
    ReadingProgressRepository? readingRepository,
    Box<dynamic>? box,
    AccountStorageResolver? storageResolver,
  }) : _legacyAccountBox = box,
       // Public constructor parameter names preserve the established API.
       // ignore: prefer_initializing_formals
       _readingRepository = readingRepository,
       // ignore: prefer_initializing_formals
       _auth = auth,
       // ignore: prefer_initializing_formals
       _progress = progress,
       // ignore: prefer_initializing_formals
       _settings = settings,
       // ignore: prefer_initializing_formals
       _storageResolver = storageResolver {
    _progress.addListener(_onProgressChanged);
  }

  final AuthService _auth;
  final ProgressController _progress;
  final SettingsController _settings;
  final CloudRepository? cloud;
  final Box<dynamic>? _legacyAccountBox;
  final AccountStorageResolver? _storageResolver;
  ReadingProgressRepository? _readingRepository;

  AuthPhase _phase = AuthPhase.loading;
  SyncStatus _syncStatus = SyncStatus.offline;
  bool _signingIn = false;
  bool _signInFailed = false;
  int _handleToken = 0;
  int _privacyRequest = 0;
  Future<void> _privacyQueue = Future<void>.value();
  String? _activeScope;
  AuthIdentity? _user;
  StreamSubscription<AuthIdentity?>? _sub;
  Timer? _syncDebounce;
  int _syncRetryCount = 0;
  bool _syncInFlight = false;
  final NetworkRecoveryListener _networkRecovery = NetworkRecoveryListener();
  StreamSubscription<void>? _networkSubscription;

  AuthPhase get phase => _phase;
  SyncStatus get syncStatus => _syncStatus;
  bool get signingIn => _signingIn;
  bool get signInFailed => _signInFailed;
  AuthIdentity? get user => _user;
  bool get hasUnsyncedChanges => _progress.hasPendingCloudSync;
  bool get isGuest => _user == null;

  Future<void> start() async {
    WidgetsBinding.instance.addObserver(this);
    _networkSubscription = _networkRecovery.online.listen((_) {
      if (_user != null) unawaited(syncNow());
    });
    // Read the old box only to make clear it is deliberately not an identity
    // authority. In particular, a Firebase UID never selects a new partition.
    assert(_legacyAccountBox == null || _legacyAccountBox.isOpen);
    await _auth.init();
    await _activate(_auth.currentUser);
    _sub = _auth.authChanges.listen(
      (user) => unawaited(_activate(user)),
      onError: (Object _) {
        _signInFailed = true;
        notifyListeners();
      },
    );
  }

  @override
  void dispose() {
    _handleToken++;
    WidgetsBinding.instance.removeObserver(this);
    _syncDebounce?.cancel();
    _networkSubscription?.cancel();
    _networkRecovery.dispose();
    _progress.removeListener(_onProgressChanged);
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _activate(AuthIdentity? user) async {
    _privacyRequest++;
    final token = ++_handleToken;
    final scope = user == null ? 'guest' : _scopeFor(user.uid);
    if (scope == null) {
      _signInFailed = true;
      if (_user == null) _phase = AuthPhase.guest;
      notifyListeners();
      return;
    }
    if (_activeScope == scope) {
      _user = user;
      _phase = user == null
          ? AuthPhase.guest
          : (_settings.username == null
                ? AuthPhase.needsUsername
                : AuthPhase.ready);
      notifyListeners();
      if (user != null) unawaited(syncNow());
      return;
    }

    _phase = AuthPhase.loading;
    _signInFailed = false;
    _syncRetryCount = 0;
    notifyListeners();

    final resolver = _storageResolver;
    if (resolver != null) {
      try {
        final storage = await resolver(scope);
        if (token != _handleToken) return;
        _progress.switchBox(storage.progress);
        _settings.switchProfileBox(storage.profile);
      } catch (_) {
        if (token != _handleToken) return;
        _signInFailed = true;
        _phase = _user == null ? AuthPhase.guest : AuthPhase.ready;
        notifyListeners();
        return;
      }
    }

    if (token != _handleToken) return;
    _activeScope = scope;
    _user = user;
    _syncStatus = SyncStatus.offline;
    _phase = user == null
        ? AuthPhase.guest
        : (_settings.username == null
              ? AuthPhase.needsUsername
              : AuthPhase.ready);
    notifyListeners();
    if (user != null) {
      unawaited(_loadCloudProfile(token, user.uid));
      _progress.setPendingCloudSync(true); // also fetch cloud state on restore
      unawaited(syncNow());
    } else {
      _progress.setPendingCloudSync(false);
    }
  }

  Future<void> _loadCloudProfile(int token, String uid) async {
    final cloud = this.cloud;
    if (cloud == null) return;
    try {
      final profile = await cloud.fetchPrivateProfile();
      if (token != _handleToken ||
          _user?.uid != uid ||
          cloud.currentUserId != uid) {
        return;
      }
      final optIn = profile?['leaderboard_opt_in'];
      if (optIn is bool) _settings.setShowOnLeaderboard(optIn);
    } catch (_) {
      // Preserve the account-scoped local preference when the server is offline.
    }
  }

  /// Reflects a privacy change locally only after the active account's latest
  /// server request has acknowledged it.
  Future<bool> setLeaderboardOptIn(bool value) async {
    final cloud = this.cloud;
    final uid = _user?.uid;
    if (cloud == null || uid == null || cloud.currentUserId != uid) {
      return false;
    }
    final request = ++_privacyRequest;
    final result = Completer<bool>();
    _privacyQueue = _privacyQueue.then((_) async {
      if (request != _privacyRequest ||
          _user?.uid != uid ||
          cloud.currentUserId != uid) {
        result.complete(false);
        return;
      }
      try {
        final confirmed = await cloud.setLeaderboardOptIn(value);
        final current =
            confirmed == value &&
            request == _privacyRequest &&
            _user?.uid == uid &&
            cloud.currentUserId == uid;
        if (current) _settings.setShowOnLeaderboard(confirmed);
        result.complete(current);
      } catch (_) {
        result.complete(false);
      }
    });
    return result.future;
  }

  static String? _scopeFor(String uid) {
    // Supabase Auth IDs are UUIDs. Reject unexpected values rather than using
    // arbitrary identifiers as Hive box names.
    if (!RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
    ).hasMatch(uid)) {
      return null;
    }
    return 'user_${uid.toLowerCase()}';
  }

  Future<SignInResult> signIn() async {
    if (_signingIn) return SignInResult.cancelled;
    _signingIn = true;
    _signInFailed = false;
    notifyListeners();
    SignInResult result;
    try {
      result = await _auth.signInWithGoogle();
    } catch (_) {
      result = SignInResult.failed;
    }
    _signingIn = false;
    _signInFailed = result == SignInResult.failed;
    notifyListeners();
    return result;
  }

  Future<SignInResult> switchAccount() async {
    if (_signingIn) return SignInResult.cancelled;
    _signingIn = true;
    _signInFailed = false;
    notifyListeners();
    SignInResult result;
    try {
      result = await _auth.switchAccount();
    } catch (_) {
      result = SignInResult.failed;
    }
    _signingIn = false;
    _signInFailed = result == SignInResult.failed;
    notifyListeners();
    return result;
  }

  Future<void> signOut() async {
    _signInFailed = false;
    try {
      await _auth.signOut();
    } catch (_) {
      _signInFailed = true;
      notifyListeners();
    }
  }

  /// Guest progress is kept in its own local partition. It is never adopted by
  /// an authenticated account implicitly.
  Future<void> continueAsGuest() async {
    if (_user != null) await signOut();
  }

  bool submitUsername(String name) {
    if (!updateUsername(name)) return false;
    _phase = _user == null ? AuthPhase.guest : AuthPhase.ready;
    notifyListeners();
    return true;
  }

  bool updateUsername(String name) {
    if (!_settings.setUsername(name)) return false;
    if (_user != null && _auth.isConfigured && _readingRepository != null) {
      _progress.setPendingCloudSync(true);
      _scheduleSync(const Duration(milliseconds: 250));
    }
    return true;
  }

  void attachReadingRepository(ReadingProgressRepository repository) {
    _readingRepository = repository;
    if (_user != null) unawaited(syncNow());
  }

  void _onProgressChanged() {
    if (_user == null ||
        _phase == AuthPhase.loading ||
        _readingRepository == null ||
        !_auth.isConfigured) {
      return;
    }
    _progress.setPendingCloudSync(true);
    _scheduleSync(const Duration(milliseconds: 700));
  }

  void _scheduleSync(Duration delay) {
    _syncDebounce?.cancel();
    _syncDebounce = Timer(delay, () => unawaited(syncNow()));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _user != null) {
      unawaited(syncNow());
    }
  }

  Future<void> syncNow() async {
    final userId = _user?.uid;
    final repository = _readingRepository;
    if (userId == null ||
        _phase == AuthPhase.loading ||
        repository == null ||
        !_auth.isConfigured ||
        repository.currentUserId != userId) {
      if (_user != null) _syncStatus = SyncStatus.offline;
      notifyListeners();
      return;
    }
    if (_syncInFlight) {
      _progress.setPendingCloudSync(true);
      return;
    }

    _syncDebounce?.cancel();
    _syncInFlight = true;
    _syncStatus = SyncStatus.syncing;
    notifyListeners();
    final localRevision = _progress.syncRevision;
    final localCycle = _progress.cycle;
    final baseline = _progress.exportRecords();
    final submitted = _progress.exportSyncState(_settings);
    try {
      final result = await repository.merge(submitted);
      if (_user?.uid != userId || repository.currentUserId != userId) return;
      final state = result.state;
      if (state.username != null) {
        _settings.applyRemoteUsername(state.username!, state.usernameAt);
      }
      _progress.applyMerge(
        state.cycle,
        state.books,
        baseline,
        mergedCompletedEver: state.completedEver,
        mergedMaxStarsEver: state.maxStarsEver,
        baselineCycle: localCycle,
      );
      final hasNewLocalChanges = _progress.syncRevision != localRevision;
      _progress.setPendingCloudSync(hasNewLocalChanges);
      _syncRetryCount = 0;
      _syncStatus = hasNewLocalChanges ? SyncStatus.idle : SyncStatus.synced;
      notifyListeners();
      if (hasNewLocalChanges) _scheduleSync(Duration.zero);
    } catch (_) {
      if (_user?.uid != userId) return;
      _progress.setPendingCloudSync(true);
      _syncStatus = SyncStatus.failed;
      notifyListeners();
      if (_syncRetryCount < 2) {
        _syncRetryCount++;
        _scheduleSync(Duration(seconds: _syncRetryCount * 2));
      }
    } finally {
      _syncInFlight = false;
      final activeUser = _user;
      if (activeUser != null &&
          activeUser.uid != userId &&
          repository.currentUserId == activeUser.uid &&
          _progress.hasPendingCloudSync) {
        _scheduleSync(Duration.zero);
      }
    }
  }
}
