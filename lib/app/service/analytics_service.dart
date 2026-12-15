import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/material.dart';
import 'package:kakikaki/core/config/config.dart';

/// Fixed event names and coarse parameters only. Never send diary text,
/// recognized speech, account IDs, route query strings, or draft identifiers.
class AnalyticsService {
  static bool _enabled = false;
  static bool _compactEditor = false;
  static bool get compactEditor => _compactEditor;

  static NavigatorObserver get observer => _ScreenObserver();

  static Future<void> initialize() async {
    try {
      _enabled = !Config.isDevFlavor;
      await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(_enabled);
      await FirebaseAnalytics.instance.setConsent(
        adStorageConsentGranted: false,
        adUserDataConsentGranted: false,
        adPersonalizationSignalsConsentGranted: false,
      );
      final config = FirebaseRemoteConfig.instance;
      await config.setDefaults({'diary_editor_compact': false});
      await config.setConfigSettings(RemoteConfigSettings(
        fetchTimeout: const Duration(seconds: 8),
        minimumFetchInterval: const Duration(hours: 1),
      ));
      // Activate values fetched previously; do not change the UI mid-session.
      await config.activate();
      _compactEditor = config.getBool('diary_editor_compact');
      config.fetch().catchError((Object _) {});
    } catch (_) {
      // Analytics and experiments must never prevent app startup.
    }
  }

  static Future<void> event(String name,
      [Map<String, Object>? parameters]) async {
    if (!_enabled) return;
    try {
      await FirebaseAnalytics.instance
          .logEvent(name: name, parameters: parameters);
    } catch (_) {}
  }

  static Future<void> logAppOpen() async {
    if (!_enabled) return;
    try {
      await FirebaseAnalytics.instance.logAppOpen();
    } catch (_) {}
  }

  static Future<void> logLogin(String method) async {
    if (!_enabled) return;
    try {
      await FirebaseAnalytics.instance.logLogin(loginMethod: method);
    } catch (_) {}
  }

  static Future<void> logNotificationOpened(String type) =>
      event('notification_opened');
}

class _ScreenObserver extends NavigatorObserver {
  void _screen(Route<dynamic>? route) {
    if (route is! PageRoute) return;
    final name = route.settings.name;
    if (name == null || !RegExp(r'^[a-zA-Z_]+$').hasMatch(name)) return;
    AnalyticsService.event(
        'screen_view', {'screen_name': name, 'screen_class': name});
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _screen(route);
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _screen(previousRoute);
  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _screen(newRoute);
}
