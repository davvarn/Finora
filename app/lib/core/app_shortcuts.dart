import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Bridges Android Home Screen long-press App Shortcuts (`davvarn.finora/shortcuts`)
/// to Flutter navigation inside `MainShell`.
class AppShortcutsBridge {
  AppShortcutsBridge._();

  static const MethodChannel _channel = MethodChannel('davvarn.finora/shortcuts');
  static final StreamController<String> _streamCtrl = StreamController<String>.broadcast();
  static bool _initialized = false;

  static Stream<String> get stream => _streamCtrl.stream;

  static void ensureInitialized() {
    if (_initialized || kIsWeb || !Platform.isAndroid) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onShortcut') {
        final target = call.arguments?.toString();
        if (target != null && target.isNotEmpty) {
          _streamCtrl.add(target);
        }
      }
    });
  }

  static Future<String?> consumeInitialShortcut() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    ensureInitialized();
    try {
      final res = await _channel.invokeMethod<String>('consumeInitialShortcut');
      return (res != null && res.isNotEmpty) ? res : null;
    } catch (_) {
      return null;
    }
  }

  /// Maps shortcut target identifier to `MainShell` tab index.
  static int? tabIndexForTarget(String target) {
    return switch (target.toLowerCase()) {
      'shows' => 1,
      'movies' => 2,
      'libraries' => 3,
      'downloads' => 4,
      'search' => 5,
      'settings' => 6,
      _ => null,
    };
  }
}
