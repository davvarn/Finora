import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

Completer<void>? _mediaKitCompleter;

Future<void> ensureMediaKitReady() async {
  if (_mediaKitCompleter != null) {
    return _mediaKitCompleter!.future;
  }
  _mediaKitCompleter = Completer<void>();
  try {
    MediaKit.ensureInitialized();
    _mediaKitCompleter!.complete();
    debugPrint('[MediaKit] Initialized successfully in background');
  } catch (e, st) {
    debugPrint('[MediaKit] Initialization error: $e\n$st');
    _mediaKitCompleter!.completeError(e, st);
  }
  return _mediaKitCompleter!.future;
}
