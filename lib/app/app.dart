// Root widget: MaterialApp theme and the bottom-navigation shell that hosts
// the four top-level screens.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_features.dart';
import '../core/day_key.dart';
import '../features/activity/activity_providers.dart';
import '../features/dashboard/dashboard_providers.dart';
import '../features/dashboard/progress_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/settings/setup_screen.dart';
import '../features/targets/targets_providers.dart';
import '../features/today/today_screen.dart';
import '../features/training/plan_providers.dart';
import '../features/training/strava/strava_connection.dart';
import '../features/training/training_chart_providers.dart';
import '../features/training/training_screen.dart';
import '../features/weight/weight_providers.dart';
import 'install_hint_banner.dart';
import 'providers.dart';
import 'theme.dart';
import 'update_available_banner.dart';
import 'update_available_dialog.dart';

/// Root `MaterialApp`: dark only (see theme.dart), whatever the phone's
/// setting.
class NutritionApp extends StatelessWidget {
  const NutritionApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Health',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: buildAppTheme(),
      home: const HomeShell(),
    );
  }
}

/// Bottom-navigation shell. Also triggers a Health Connect sync on start and
/// whenever the app returns to the foreground, opens the "Get started" setup
/// once per app start while there is no profile, badges Settings when a
/// check-in is due, and jumps Today back to today when its tab is re-tapped.
/// The Training tab is left out while its feature gate is off (always on web).
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

/// The top-level tabs. The selection is tracked by tab, not by position, so
/// it stays put when a tab's feature gate goes off.
enum _Tab { today, training, progress, settings }

class _HomeShellState extends ConsumerState<HomeShell>
    with WidgetsBindingObserver {
  _Tab _tab = _Tab.today;

  /// One key per tab, so a page keeps its State (scroll position, Settings'
  /// inner tab) when another tab is added or removed and it changes position.
  /// Global keys because IndexedStack wraps its children in unkeyed widgets,
  /// so a plain ValueKey on the page would not be matched across positions.
  final _pageKeys = {
    for (final t in _Tab.values) t: GlobalKey(debugLabel: 'page-${t.name}'),
  };

  /// Setup was already offered in this app session (don't nag after Later).
  bool _setupOffered = false;

  /// The update dialog was already shown in this app session (once per start).
  bool _updatePrompted = false;

  /// Day key as of the last check, so a date change while backgrounded is
  /// caught even on screens (Progress) that don't rebuild on their
  /// own once the app resumes.
  late String _lastDayKey;

  Widget _page(_Tab tab) {
    final key = _pageKeys[tab];
    return switch (tab) {
      _Tab.today => TodayScreen(key: key),
      _Tab.training => TrainingScreen(key: key),
      _Tab.progress => ProgressScreen(key: key),
      _Tab.settings => SettingsScreen(key: key),
    };
  }

  NavigationDestination _destination(_Tab tab, {required bool checkInDue}) {
    return switch (tab) {
      _Tab.today => const NavigationDestination(
        icon: Icon(Icons.today),
        label: 'Today',
      ),
      _Tab.training => const NavigationDestination(
        icon: Icon(Icons.fitness_center),
        label: 'Training',
      ),
      _Tab.progress => const NavigationDestination(
        icon: Icon(Icons.insights_outlined),
        label: 'Progress',
      ),
      _Tab.settings => NavigationDestination(
        icon: Badge(
          key: const Key('settingsBadge'),
          isLabelVisible: checkInDue,
          child: const Icon(Icons.settings_outlined),
        ),
        tooltip: checkInDue ? 'Settings, check-in ready' : null,
        label: 'Settings',
      ),
    };
  }

  @override
  void initState() {
    super.initState();
    _lastDayKey = dayKeyOf(ref.read(clockProvider)());
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
    ref.listenManual(profileProvider, (_, next) {
      if (next case AsyncData(value: null)) _offerSetup();
    }, fireImmediately: true);
    ref.listenManual(updateAvailableTagProvider, (_, next) {
      if (next != null) _promptUpdate(next);
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshBackgroundWrites();
      _checkDayRollover();
      _sync();
    }
  }

  /// If the calendar day moved on while the app was in the background,
  /// refreshes the providers that cache "today" for as long as they run
  /// (Progress's trend, the Dashboard charts' window, the Training view). Today's own day switch is
  /// handled by TodayScreen; this only covers the other tabs.
  void _checkDayRollover() {
    final now = dayKeyOf(ref.read(clockProvider)());
    if (now == _lastDayKey) return;
    _lastDayKey = now;
    ref.invalidate(weightTrendProvider);
    ref.invalidate(dashboardWindowProvider);
    // The Training tab and the Today card capture "today" once.
    ref.invalidate(trainingViewProvider);
    ref.invalidate(trainingChartWindowProvider);
  }

  /// The hourly Strava sync writes from another isolate, which drift's
  /// streams here can't see: tell them those tables changed.
  void _refreshBackgroundWrites() {
    final db = ref.read(databaseProvider);
    db.markTablesUpdated([db.trainingActivities, db.liftSets, db.keyValues]);
  }

  void _sync() {
    if (!mounted) return;
    // No Health Connect on web.
    if (ref.read(isWebProvider)) return;
    ref.read(healthSyncProvider.notifier).syncNow();
    // Strava runs and lifts (does nothing unless connected).
    unawaited(ref.read(stravaControllerProvider.notifier).syncNow());
    // Today's session notification and the calendar events (training).
    unawaited(ref.read(trainingOnOpenProvider)());
  }

  void _offerSetup() {
    if (_setupOffered) return;
    _setupOffered = true;
    // Not during build: listeners can fire while the tree is building.
    scheduleMicrotask(() {
      if (mounted) openSetup(context);
    });
  }

  /// Offers the update once per app start. Not now dismisses the release (so
  /// the banner goes too); closing the dialog any other way leaves the banner.
  void _promptUpdate(String tag) {
    if (_updatePrompted) return;
    _updatePrompted = true;
    // Not during build: listeners can fire while the tree is building.
    scheduleMicrotask(() {
      if (mounted) showUpdateAvailableDialog(context, ref, tag);
    });
  }

  void _select(_Tab tab) {
    if (tab == _Tab.today && _tab == _Tab.today) {
      ref.read(selectedDayProvider.notifier).today();
    }
    setState(() => _tab = tab);
  }

  @override
  Widget build(BuildContext context) {
    final checkInDue = ref.watch(checkInDueProvider).value ?? false;
    final gateOpen = {
      _Tab.training: ref.watch(featureEnabledProvider(AppFeature.training)),
    };
    final tabs = [
      for (final t in _Tab.values)
        if (gateOpen[t] ?? true) t,
    ];
    // The selected tab's gate went off: fall back to Today for good, so it
    // doesn't jump back when the tab returns.
    if (!tabs.contains(_tab)) _tab = _Tab.today;
    final index = tabs.indexOf(_tab);
    Widget body = IndexedStack(
      index: index,
      children: [for (final t in tabs) _page(t)],
    );
    // Banners sit above the status bar inset instead of inside it, so the
    // screens below (each with their own AppBar/SafeArea) must not also
    // apply that inset, or it would be counted twice.
    final banners = <Widget>[
      if (ref.watch(showInstallHintProvider)) const InstallHintBanner(),
      if (ref.watch(updateAvailableTagProvider) != null)
        const UpdateAvailableBanner(),
    ];
    if (banners.isNotEmpty) {
      body = SafeArea(
        bottom: false,
        child: Column(
          children: [
            ...banners,
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: body,
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) => _select(tabs[i]),
        destinations: [
          for (final t in tabs) _destination(t, checkInDue: checkInDue),
        ],
      ),
    );
  }
}
