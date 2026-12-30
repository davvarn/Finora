import 'dart:async';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'core/app_logger.dart';
import 'core/media_kit_init.dart';
import 'core/server_config.dart';
import 'core/session.dart';
import 'ui/screens/auth_screens.dart';
import 'ui/screens/main_shell.dart';
import 'ui/screens/onboarding_screen.dart';
import 'ui/screens/profile_picker_screen.dart';
import 'ui/theme.dart';
import 'ui/widgets/finora_intro_overlay.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AppLogger.install();
  unawaited(ensureMediaKitReady());

  final prefs = await SharedPreferences.getInstance();

  final cachedName = prefs.getString('cached_device_name');
  final cachedIsTv = prefs.getBool('cached_is_tv');

  String deviceName = cachedName ?? 'Nvidia Shield TV';
  bool isTv = cachedIsTv ?? true;

  if (cachedName == null || cachedIsTv == null) {
    try {
      if (!kIsWeb && Platform.isAndroid) {
        final info = await DeviceInfoPlugin().androidInfo;
        deviceName = '${info.brand} ${info.model}';
        isTv = info.systemFeatures.contains('android.software.leanback') ||
            info.systemFeatures.contains('android.hardware.type.television');
        prefs.setString('cached_device_name', deviceName);
        prefs.setBool('cached_is_tv', isTv);
      } else if (!kIsWeb && Platform.isWindows) {
        deviceName = (await DeviceInfoPlugin().windowsInfo).computerName;
        isTv = false;
        prefs.setString('cached_device_name', deviceName);
        prefs.setBool('cached_is_tv', isTv);
      } else if (!kIsWeb && Platform.isMacOS) {
        deviceName = (await DeviceInfoPlugin().macOsInfo).computerName;
        isTv = false;
        prefs.setString('cached_device_name', deviceName);
        prefs.setBool('cached_is_tv', isTv);
      } else if (!kIsWeb && Platform.isLinux) {
        deviceName = (await DeviceInfoPlugin().linuxInfo).prettyName;
        isTv = false;
        prefs.setString('cached_device_name', deviceName);
        prefs.setBool('cached_is_tv', isTv);
      }
    } catch (_) {}
  } else {
    // Refresh device info asynchronously in background without delaying startup
    if (!kIsWeb && Platform.isAndroid) {
      DeviceInfoPlugin().androidInfo.then((info) {
        final n = '${info.brand} ${info.model}';
        final tv = info.systemFeatures.contains('android.software.leanback') ||
            info.systemFeatures.contains('android.hardware.type.television');
        prefs.setString('cached_device_name', n);
        prefs.setBool('cached_is_tv', tv);
      }).catchError((_) {});
    }
  }

  final devInfo = (name: deviceName, isTv: isTv);

  var deviceId = prefs.getString('device_id');
  if (deviceId == null) {
    deviceId = const Uuid().v4();
    prefs.setString('device_id', deviceId);
  }

  final env = AppEnv(
    prefs: prefs,
    deviceId: deviceId,
    deviceName: devInfo.name,
    appVersion: '1.0.0',
    isTv: devInfo.isTv,
  );

  runApp(
    ProviderScope(
      overrides: [
        appEnvProvider.overrideWithValue(env),
      ],
      child: const FinoraApp(),
    ),
  );
}

class FinoraApp extends ConsumerWidget {
  const FinoraApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final env = ref.watch(appEnvProvider);
    final hasCompletedOnboarding = ref.watch(onboardingCompletedProvider);
    final cfg = ref.watch(configProvider);
    final local = ref.watch(localSettingsProvider);

    final accent = local.accentOverride != null
        ? parseHexColor(local.accentOverride, cfg.branding.accent)
        : cfg.branding.accent;

    final appTitle = ref.watch(appDisplayNameProvider);
    ref.listen<String>(appDisplayNameProvider, (_, next) {
      syncLauncherName(next);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      syncLauncherName(appTitle);
    });

    return MaterialApp(
      title: appTitle,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(accent),
      shortcuts: <ShortcutActivator, Intent>{
        ...WidgetsApp.defaultShortcuts,
        const SingleActivator(LogicalKeyboardKey.select): const ActivateIntent(),
        const SingleActivator(LogicalKeyboardKey.gameButtonA): const ActivateIntent(),
        const SingleActivator(LogicalKeyboardKey.gameButtonStart): const ActivateIntent(),
        const SingleActivator(LogicalKeyboardKey.enter): const ActivateIntent(),
        const SingleActivator(LogicalKeyboardKey.numpadEnter): const ActivateIntent(),
      },
      home: FinoraIntroOverlay(
        appName: appTitle,
        accent: accent,
        child: _resolveHome(session, env, hasCompletedOnboarding),
      ),
    );
  }

  Widget _resolveHome(SessionState session, AppEnv env, bool hasCompletedOnboarding) {
    final isExistingInstall = env.prefs.containsKey('session') ||
        env.prefs.containsKey('session.v2') ||
        env.prefs.containsKey('server_url') ||
        session.hasServer ||
        session.savedProfiles.isNotEmpty;

    if (isExistingInstall && !hasCompletedOnboarding) {
      env.prefs.setBool('has_completed_onboarding', true);
    }

    if (!isExistingInstall && !hasCompletedOnboarding) {
      return const OnboardingScreen();
    }
    if (!session.hasServer) {
      return const ConnectScreen();
    }
    if (session.inProfilePicker || (!session.isLoggedIn && session.savedProfiles.isNotEmpty)) {
      return const ProfilePickerScreen();
    }
    if (!session.isLoggedIn) {
      return const LoginScreen();
    }
    return const MainShell();
  }
}
