// Registry of the app features whose UI is gated, so a build can hide them.
// Pure Dart: no Flutter, DB or Riverpod imports.

/// A part of the app whose UI is gated so a build can hide it. The user can
/// switch most of them off in Settings -> Choose features; see
/// `featureEnabledProvider` (`lib/app/providers.dart`).
///
/// To add a feature: add a value here, then wrap its UI in
/// `ref.watch(featureEnabledProvider(AppFeature.x))`
/// (`lib/app/providers.dart`).
///
/// Only append values, and never rename a [storageKey]: builds that store a
/// per-feature choice store it under that id.
enum AppFeature {
  /// The steps part of the Activity card on Today and the steps chart on the
  /// Dashboard. Display only: Health Connect syncing, its settings rows, the
  /// home widget and notifications are not affected.
  activity(
    storageKey: 'activity',
    label: 'Steps',
    description:
        'The steps part of the activity card on Today and the steps chart '
        'on the Dashboard.',
    androidOnly: true,
  ),

  /// The Recipes tab in the bottom navigation.
  recipes(
    storageKey: 'recipes',
    retired: true,
    label: 'Recipes',
    description: 'The Recipes tab in the bottom bar.',
  ),

  /// The "Was yesterday complete?" prompt on Today.
  yesterdayPrompt(
    storageKey: 'yesterdayPrompt',
    retired: true,
    label: 'Yesterday check',
    description:
        'The "Was yesterday complete?" question on Today that offers to '
        'mark yesterday as fully logged.',
  ),

  /// The Scan button in the add-food flow.
  barcodeScan(
    storageKey: 'barcodeScan',
    label: 'Barcode scanning',
    description: 'The Scan button when adding food.',
    userChoosable: false,
  ),

  /// The "Lose weight / Gain weight" choice in the profile form. While it's
  /// off the profile keeps whatever direction is stored (lose by default).
  gainGoals(
    storageKey: 'gainGoals',
    label: 'Weight gain goals',
    description:
        'The "Lose weight / Gain weight" choice in your profile, for '
        'targets that add weight instead of losing it.',
    userChoosable: false,
  ),

  /// Export data and Import data in Settings, and Restore from a backup on
  /// first-run setup.
  backup(
    storageKey: 'backup',
    label: 'Backups',
    description:
        'Export data and Import data in Settings, and Restore from a '
        'backup on first-run setup.',
    userChoosable: false,
  ),

  /// The "Add to Home Screen" banner shown on iPhone Safari.
  installHint(
    storageKey: 'installHint',
    label: 'Add to Home Screen hint',
    description:
        'The banner on iPhone Safari suggesting you add Health to your '
        'Home Screen so your data survives longer.',
    userChoosable: false,
  ),

  /// "Report a problem" in Settings.
  reportProblem(
    storageKey: 'reportProblem',
    label: 'Report a problem',
    description:
        'The "Report a problem" row in Settings that sends a description, '
        'your app version and platform to the developer.',
    userChoosable: false,
  ),

  /// The "Update available" banner that links to the latest release's APK.
  updateAvailable(
    storageKey: 'updateAvailable',
    label: 'Update available banner',
    description:
        'The banner telling you a newer version is out, with a link to '
        'download it.',
    androidOnly: true,
    userChoosable: false,
  ),

  /// The Dashboard tab in the bottom navigation.
  dashboard(
    storageKey: 'dashboard',
    label: 'Dashboard',
    description:
        'The Dashboard tab with your weight, calorie and activity charts.',
  ),

  /// The walk reminder setting in Settings and its evening notification.
  walkReminders(
    storageKey: 'walkReminders',
    retired: true,
    label: 'Walk reminder',
    description:
        'The walk reminder setting in Settings and its evening notification.',
    androidOnly: true,
  ),

  /// The workouts part of the Activity card on Today (including adding an
  /// exercise) and the workouts chart on the Dashboard.
  workouts(
    storageKey: 'workouts',
    label: 'Workouts',
    description:
        'The workouts part of the activity card on Today, with adding an '
        'exercise, and the workouts chart on the Dashboard.',
    androidOnly: true,
  ),

  /// Check-in history in Settings, and what the engine still needs on the
  /// weekly check-in.
  targetInsights(
    storageKey: 'targetInsights',
    label: 'Target details',
    description:
        'Check-in history in Settings, and what the engine still needs, on '
        'the weekly check-in.',
  ),

  /// Saving a meal as a named group of foods, logging it again from the
  /// Saved tab when adding food, and logging a serving of a recipe.
  savedMeals(
    storageKey: 'savedMeals',
    retired: true,
    label: 'Saved meals',
    description:
        'Save a meal from its menu on Today, add it again in one tap from '
        'the Saved tab when adding food, and log a serving of a recipe.',
  ),

  /// The "Quick add calories" button when adding food.
  quickCalories(
    storageKey: 'quickCalories',
    label: 'Quick add calories',
    description:
        'The lightning button when adding food that logs a calorie number '
        'with optional protein, fat and carbs, without picking a food.',
  ),

  /// "Export as CSV" in Settings.
  csvExport(
    storageKey: 'csvExport',
    retired: true,
    label: 'CSV export',
    description:
        'The "Export as CSV" row in Settings that shares your food log, '
        'weigh-ins or targets as a spreadsheet file.',
  ),

  /// Evening card on Today offering to mark the day as fully logged.
  closeDayPrompt(
    storageKey: 'closeDayPrompt',
    label: 'Close the day',
    description:
        'The evening card on Today that asks whether you are done eating '
        'and offers to mark the day as fully logged.',
  ),

  /// The Training tab in the bottom navigation.
  training(
    storageKey: 'training',
    label: 'Training',
    description: 'The Training tab with your workout plan.',
    androidOnly: true,
  );

  const AppFeature({
    required this.storageKey,
    required this.label,
    required this.description,
    this.androidOnly = false,
    this.userChoosable = true,
    this.retired = false,
  });

  /// Stable id of the feature. Never rename.
  final String storageKey;

  /// Short name of the feature.
  final String label;

  /// One sentence saying what the feature shows (and so what hiding it
  /// removes).
  final String description;

  /// True for features that only exist in the Android app.
  final bool androidOnly;

  /// Whether the user may switch this feature off in Choose features. False
  /// for features whose hiding could strand data or hide a safety notice
  /// (backups, for one).
  final bool userChoosable;

  /// True for a feature whose code was removed. The value stays (values are
  /// never removed or renamed, and old backups may name its key) but it is
  /// never listed in Choose features and is always off.
  final bool retired;

  /// Whether the feature exists at all on this platform.
  bool availableOn({required bool isWeb}) => !(androidOnly && isWeb);

  /// Whether the user can see and switch this feature on this platform: it
  /// exists here, isn't [retired] and is [userChoosable]. Choose features lists exactly these.
  bool choosableOn({required bool isWeb}) =>
      !retired && userChoosable && availableOn(isWeb: isWeb);
}
