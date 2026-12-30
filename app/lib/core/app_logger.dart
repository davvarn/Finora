import 'package:flutter/foundation.dart';

/// Lightweight in-memory ring buffer for Open Beta diagnostic logs.
class AppLogger {
  AppLogger._();

  static const int _maxLines = 250;
  static final List<String> _lines = <String>[];
  static bool _installed = false;

  static void install() {
    if (_installed) return;
    _installed = true;
    final original = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null && message.isNotEmpty) {
        add(message);
      }
      original(message, wrapWidth: wrapWidth);
    };
  }

  static void add(String message) {
    final now = DateTime.now();
    final ts =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';
    _lines.add('[$ts] $message');
    if (_lines.length > _maxLines) {
      _lines.removeRange(0, _lines.length - _maxLines);
    }
  }

  static String dump() => _lines.isEmpty ? 'No logs recorded yet.' : _lines.join('\n');

  static int get count => _lines.length;

  static void clear() => _lines.clear();
}
