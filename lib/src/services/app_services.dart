import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../engine/local_engine.dart';
import '../engine/remote_engine.dart';
import 'android_platform.dart';
import 'app_paths.dart';
import 'download_manager.dart';
import 'library.dart';
import 'settings.dart';

/// Everything the UI needs, created once at startup.
class AppServices {
  AppServices._({
    required this.settings,
    required this.paths,
    required this.library,
    required this.downloads,
    required this.remote,
    this.local,
    this.android,
  });

  static Future<AppServices> create() async {
    final settings = await Settings.load();
    final paths = await AppPaths.resolve();
    final android = Platform.isAndroid ? AndroidPlatform() : null;
    final local = Platform.isAndroid ? LocalEngine(settings) : null;
    final remote = RemoteEngine(settings);
    final library = Library(paths: paths, settings: settings, android: android);
    final downloads = DownloadManager(
      settings: settings,
      paths: paths,
      library: library,
      remote: remote,
      local: local,
      android: android,
    );
    final services = AppServices._(
      settings: settings,
      paths: paths,
      library: library,
      downloads: downloads,
      remote: remote,
      local: local,
      android: android,
    );
    await library.load();
    await downloads.load();
    if (local != null) unawaited(services._startLocalEngine(local, settings));
    return services;
  }

  final Settings settings;
  final AppPaths paths;
  final Library library;
  final DownloadManager downloads;
  final RemoteEngine remote;
  final LocalEngine? local;
  final AndroidPlatform? android;

  /// Android: Instagram's login page. Afterwards downloads use that session, so Instagram stops
  /// asking for an account. Returns true once signed in.
  Future<bool> signInToInstagram() async {
    final path = await android?.instagramSignIn();
    if (path == null) return false;
    settings
      ..cookiesPath = path
      ..instagramSignedIn = true;
    return true;
  }

  Future<void> signOutOfInstagram() async {
    final remaining = await android?.instagramSignOut();
    settings
      ..cookiesPath = remaining
      ..instagramSignedIn = false;
  }

  Future<void> _startLocalEngine(LocalEngine engine, Settings settings) async {
    await engine.start();
    // Sites change often and the downloader ships fixes every few weeks; check once a day.
    final last = settings.lastUpdateCheck;
    final due = last == null || DateTime.now().difference(last) > const Duration(hours: 24);
    if (due && engine.status.value.state == LocalEngineState.ready) {
      try {
        await engine.update();
      } catch (e) {
        debugPrint('Automatic engine update failed: $e');
      }
    }
  }
}

/// Makes [AppServices] available to the widget tree.
class Services extends InheritedWidget {
  const Services({super.key, required this.services, required super.child});

  final AppServices services;

  static AppServices of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Services>()!.services;

  @override
  bool updateShouldNotify(Services oldWidget) => oldWidget.services != services;
}
