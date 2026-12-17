import 'package:flutter/material.dart';
import 'package:hive_ce/hive.dart';

import '../l10n/strings.dart';

/// When true the intro screen is shown on every app start (once per process).
/// Flip to false for production.
const bool kShowIntroEveryLaunch = false;

/// Username, language and theme. Saved on the phone (Hive box 'settings').
/// Defaults: Filipino and light mode.
/// Only the username is synced to the cloud; language and theme stay per device.
class SettingsController extends ChangeNotifier {
  SettingsController(this._box, {Box<dynamic>? profileBox})
    : _profileBox = profileBox ?? _box {
    final lang = _box.get(_kLanguage);
    if (lang == 'fil' || lang == 'en') _language = lang as String;

    _themeMode = _box.get(_kTheme) == 'dark' ? ThemeMode.dark : ThemeMode.light;

    _introSeen = _box.get(_kIntroSeen) == true;
    _spinHintSeen = _box.get(_kSpinHintSeen) == true;
    _loadProfileSettings();
    final fontSize = _box.get(_kReaderFontSize);
    if (fontSize is num && fontSize.isFinite) {
      _readerFontSize = _fontStep(fontSize.toDouble());
    }
  }

  static const _kLanguage = 'language';
  static const _kTheme = 'theme';
  static const _kUsername = 'username';
  static const _kUsernameAt = 'usernameAt';
  static const _kIntroSeen = 'introSeen';
  static const _kSpinHintSeen = 'spinFabHintSeenV1';
  static const _kShowOnLeaderboard = 'showOnLeaderboard';
  static const _kReaderFontSize = 'readerFontSize';
  static const readerFontSizes = <double>[16, 18, 20, 22, 24];

  final Box<dynamic> _box;
  Box<dynamic> _profileBox;

  String _language = 'fil';
  ThemeMode _themeMode = ThemeMode.light;
  String? _username;
  int _usernameAt = 0;
  bool _introSeen = false;
  bool _spinHintSeen = false;
  bool _showOnLeaderboard = false;
  double _readerFontSize = 18;

  /// Device-only font preference; legacy readerTranslation values are ignored.
  double get readerFontSize => _readerFontSize;
  int get readerFontSizeIndex => readerFontSizes.indexOf(_readerFontSize);

  static double _fontStep(double value) => readerFontSizes.reduce(
    (a, b) => (value - a).abs() <= (value - b).abs() ? a : b,
  );

  void _loadProfileSettings() {
    final name = _profileBox.get(_kUsername);
    _username = name is String && name.trim().isNotEmpty ? name : null;
    final at = _profileBox.get(_kUsernameAt);
    _usernameAt = at is int && at >= 0 ? at : 0;
    _showOnLeaderboard = _profileBox.get(_kShowOnLeaderboard) == true;
  }

  /// Switches to an account-owned box without copying or deleting another
  /// account's profile preferences.
  void switchProfileBox(Box<dynamic> profileBox) {
    if (identical(_profileBox, profileBox)) return;
    _profileBox = profileBox;
    _loadProfileSettings();
    notifyListeners();
  }

  void setReaderFontSize(double value) {
    if (!value.isFinite) return;
    _readerFontSize = _fontStep(value);
    _box.put(_kReaderFontSize, _readerFontSize);
    notifyListeners();
  }

  String get language => _language;
  ThemeMode get themeMode => _themeMode;

  /// null until the user picks a name (asked right after the first login).
  String? get username => _username;

  /// When the username was last changed (milliseconds since epoch).
  int get usernameUpdatedAt => _usernameAt;

  /// Whether the user has seen the intro screen.
  bool get introSeen => _introSeen;

  /// Whether the user wants their reading stats shown on the public leaderboard.
  /// Default is off.
  bool get showOnLeaderboard => _showOnLeaderboard;

  Strings get strings => Strings(_language);

  void setLanguage(String lang) {
    if (lang != 'fil' && lang != 'en') return;
    _language = lang;
    _box.put(_kLanguage, lang);
    notifyListeners();
  }

  void setThemeMode(ThemeMode mode) {
    if (mode != ThemeMode.light && mode != ThemeMode.dark) return;
    _themeMode = mode;
    _box.put(_kTheme, mode == ThemeMode.dark ? 'dark' : 'light');
    notifyListeners();
  }

  /// Returns false when the name is not valid (must be 2 to 20 characters).
  bool setUsername(String name) {
    final trimmed = name.trim();
    if (trimmed.length < 2 || trimmed.length > 20) return false;
    _username = trimmed;
    _usernameAt = DateTime.now().millisecondsSinceEpoch;
    _profileBox.put(_kUsername, trimmed);
    _profileBox.put(_kUsernameAt, _usernameAt);
    notifyListeners();
    return true;
  }

  /// A username that came from the cloud. Used only if it is newer.
  void applyRemoteUsername(String name, int at) {
    if (_username != null && at <= _usernameAt) return;
    _username = name;
    _usernameAt = at;
    _profileBox.put(_kUsername, name);
    _profileBox.put(_kUsernameAt, at);
    notifyListeners();
  }

  void clearUsername() {
    _username = null;
    _usernameAt = 0;
    _profileBox.delete(_kUsername);
    _profileBox.delete(_kUsernameAt);
    notifyListeners();
  }

  void markIntroSeen() {
    if (_introSeen) return;
    _introSeen = true;
    _box.put(_kIntroSeen, true);
    notifyListeners();
  }

  /// Device-only discovery hint, independent of account and cloud state.
  bool get spinHintSeen => _spinHintSeen;

  void markSpinHintSeen() {
    if (_spinHintSeen) return;
    _spinHintSeen = true;
    _box.put(_kSpinHintSeen, true);
    notifyListeners();
  }

  void setShowOnLeaderboard(bool value) {
    if (_showOnLeaderboard == value) return;
    _showOnLeaderboard = value;
    _profileBox.put(_kShowOnLeaderboard, value);
    notifyListeners();
  }
}
