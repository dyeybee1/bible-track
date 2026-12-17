import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:hive_ce_flutter/hive_ce_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'data/account_controller.dart';
import 'data/battle_repository.dart';
import 'data/auth_service.dart';
import 'data/cloud_repository.dart';
import 'data/progress_controller.dart';
import 'data/reading_progress_repository.dart';
import 'data/quiz_repository.dart';
import 'data/settings_controller.dart';
import 'data/supabase_config.dart';
import 'features/auth/auth_gate.dart';
import 'settings_scope.dart';
import 'platform/pwa_language_stub.dart'
    if (dart.library.js_interop) 'platform/pwa_language_web.dart';
import 'theme/app_theme.dart';
import 'widgets/profile_access.dart';
import 'features/profile/profile_screen.dart';
import 'features/settings/settings_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();

  final guestProgress = await Hive.openBox('progress_v3_guest');
  final guestProfile = await Hive.openBox('profile_v3_guest');
  final progress = ProgressController(guestProgress);
  final settings = SettingsController(
    await Hive.openBox('settings'),
    profileBox: guestProfile,
  );
  final auth = AuthService(config: SupabaseConfig.fromEnvironment());
  await auth.init();
  final cloud = auth.isConfigured
      ? CloudRepository.supabase(Supabase.instance.client)
      : CloudRepository.disabled();
  final battle = auth.isConfigured
      ? SupabaseBattleRepository(Supabase.instance.client)
      : const DisabledBattleRepository();
  final account = AccountController(
    auth: auth,
    cloud: cloud,
    progress: progress,
    settings: settings,
    storageResolver: (scope) async => (
      progress: await Hive.openBox('progress_v3_$scope'),
      profile: await Hive.openBox('profile_v3_$scope'),
    ),
  );
  await account.start();
  if (auth.isConfigured) {
    account.attachReadingRepository(
      SupabaseReadingProgressRepository(Supabase.instance.client),
    );
  }

  final quizRepo = QuizRepository();

  runApp(
    BibleTrackApp(
      progress: progress,
      settings: settings,
      account: account,
      cloud: cloud,
      quizRepo: quizRepo,
      battleRepository: battle,
    ),
  );
}

class BibleTrackApp extends StatelessWidget {
  const BibleTrackApp({
    super.key,
    required this.progress,
    required this.settings,
    required this.account,
    required this.cloud,
    required this.quizRepo,
    required this.battleRepository,
  });

  final ProgressController progress;
  final SettingsController settings;
  final AccountController account;
  final CloudRepository cloud;
  final QuizRepository quizRepo;
  final BattleRepository battleRepository;

  @override
  Widget build(BuildContext context) {
    return SettingsScope(
      controller: settings,
      child: ListenableBuilder(
        listenable: settings,
        builder: (context, _) {
          setPwaLanguage(settings.language);
          return MaterialApp(
            title: 'Bible Track',
            debugShowCheckedModeBanner: false,
            builder: (context, child) => ProfileAccess(
              profileBuilder: (_) => ProfileScreen(progress: progress),
              settingsBuilder: (_) => SettingsScreen(account: account),
              child: child!,
            ),
            theme: lightTheme,
            darkTheme: darkTheme,
            themeMode: settings.themeMode,
            locale: Locale(settings.language),
            supportedLocales: const [Locale('fil'), Locale('en')],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: AuthGate(
              account: account,
              progress: progress,
              cloud: cloud,
              quizRepo: quizRepo,
              battleRepository: battleRepository,
            ),
          );
        },
      ),
    );
  }
}
