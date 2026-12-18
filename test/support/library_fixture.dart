import 'package:bible_track/data/account_controller.dart';
import 'package:bible_track/data/battle_repository.dart';
import 'package:bible_track/data/auth_service.dart';
import 'package:bible_track/data/cloud_repository.dart';
import 'package:bible_track/data/progress_controller.dart';
import 'package:bible_track/data/quiz_repository.dart';
import 'package:bible_track/data/settings_controller.dart';
import 'package:bible_track/data/supabase_config.dart';
import 'package:bible_track/features/home/home_shell.dart';
import 'package:bible_track/features/profile/profile_screen.dart';
import 'package:bible_track/features/settings/settings_screen.dart';
import 'package:bible_track/widgets/profile_access.dart';
import 'package:bible_track/features/spinner/spinner_screen.dart';
import 'package:bible_track/settings_scope.dart';
import 'package:bible_track/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import '../widget_test.dart' show FakeAuthService, FakeCloudRepository;

class AuthenticatedTestAuthService implements AuthService {
  static const identity = AuthIdentity(
    uid: '123e4567-e89b-42d3-a456-426614174000',
  );

  @override
  SupabaseConfig get config =>
      const SupabaseConfig(url: '', publishableKey: '');
  @override
  AuthAvailability get availability => AuthAvailability.unconfigured;
  @override
  bool get isConfigured => false;
  @override
  AuthIdentity get currentUser => identity;
  @override
  Stream<AuthIdentity?> get authChanges => const Stream<AuthIdentity?>.empty();
  @override
  Future<void> init() async {}
  @override
  Future<SignInResult> signInWithGoogle({bool selectAccount = false}) async =>
      SignInResult.cancelled;
  @override
  Future<SignInResult> switchAccount() async => SignInResult.cancelled;
  @override
  Future<void> signOut() async {}
}

class LibraryFixture {
  LibraryFixture({CloudRepository? cloud, AuthService? auth})
    : cloud = cloud ?? FakeCloudRepository(),
      auth = auth ?? FakeAuthService();
  final AuthService auth;
  late final SettingsController settings;
  late final ProgressController progress;
  late final AccountController account;
  final CloudRepository cloud;
  final quiz = QuizRepository();
  late final Box<dynamic> settingsBox;

  Future<void> init() async {
    settingsBox = await Hive.openBox('library_s', bytes: Uint8List(0));
    settings = SettingsController(settingsBox);
    progress = ProgressController(
      await Hive.openBox('library_p', bytes: Uint8List(0)),
    );
    account = AccountController(
      auth: auth,
      cloud: cloud,
      progress: progress,
      settings: settings,
      box: await Hive.openBox('library_a', bytes: Uint8List(0)),
    );
    await account.start();
  }

  Widget app({
    BattleRepository? battleRepository,
    bool spinner = false,
    bool dark = false,
    double scale = 1,
    bool reduceMotion = false,
    EdgeInsets padding = EdgeInsets.zero,
  }) => SettingsScope(
    controller: settings,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: dark ? darkTheme : lightTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: reduceMotion,
          padding: padding,
        ),
        child: ProfileAccess(
          profileBuilder: (_) => ProfileScreen(progress: progress),
          settingsBuilder: (_) => SettingsScreen(account: account),
          child: child!,
        ),
      ),
      home: spinner
          ? SpinnerScreen(
              progress: progress,
              account: account,
              cloud: cloud,
              quizRepo: quiz,
            )
          : HomeShell(
              progress: progress,
              account: account,
              cloud: cloud,
              quizRepo: quiz,
              battleRepository: battleRepository,
            ),
    ),
  );

  Future<void> dispose() async {
    account.dispose();
    progress.dispose();
    settings.dispose();
    await Hive.close();
  }
}

void libraryPhone(WidgetTester tester, [Size size = const Size(390, 844)]) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> loadLibraryFonts() async {
  for (final family in ['Newsreader', 'PlusJakartaSans']) {
    await (FontLoader(
      family,
    )..addFont(rootBundle.load('assets/fonts/$family.ttf'))).load();
  }
}
