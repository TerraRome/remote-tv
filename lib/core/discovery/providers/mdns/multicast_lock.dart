import 'dart:io';

import 'package:flutter/services.dart';

import '../../../logger/app_logger.dart';

/// Android drops inbound multicast packets for apps that do not hold a
/// `MulticastLock`, which silently breaks mDNS. Dart cannot acquire one, so
/// `MainActivity` exposes it over a channel.
///
/// No-op on iOS/macOS (the OS has no such lock) and when the channel is absent,
/// e.g. under `flutter test`.
final class MulticastLock {
  MulticastLock._();

  static const MethodChannel _channel = MethodChannel(
    'com.example.remote/multicast',
  );

  static bool _held = false;

  /// Best effort: a failure is logged and discovery still runs, because on most
  /// devices it works without the lock.
  static Future<void> acquire() async {
    if (!Platform.isAndroid || _held) return;
    try {
      await _channel.invokeMethod<bool>('acquire');
      _held = true;
    } on MissingPluginException {
      // Running outside a Flutter Android host (tests, desktop).
    } catch (e, s) {
      AppLogger.w('[mDNS] MulticastLock acquire failed', e, s);
    }
  }

  static Future<void> release() async {
    if (!Platform.isAndroid || !_held) return;
    _held = false;
    try {
      await _channel.invokeMethod<bool>('release');
    } on MissingPluginException {
      // Nothing to release.
    } catch (e, s) {
      AppLogger.w('[mDNS] MulticastLock release failed', e, s);
    }
  }
}
