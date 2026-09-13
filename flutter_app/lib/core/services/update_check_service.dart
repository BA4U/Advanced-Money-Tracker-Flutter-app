import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

const String playStoreUrl =
    'https://play.google.com/store/apps/details?id=com.advancedmoneytracker.advanced_money_tracker';

class AppUpdateStatus {
  final String latestVersionName;
  final bool updateRequired;
  final String updateMessage;

  const AppUpdateStatus({
    required this.latestVersionName,
    required this.updateRequired,
    required this.updateMessage,
  });
}

/// Compares the installed build against `system_config/app_version`
/// (Firestore) so a new release can be announced in-app without another
/// store submission cycle. Returns null when there's nothing to show
/// (up to date, or the config doc/network isn't available).
///
/// To announce a new release: open Firebase Console -> Firestore ->
/// system_config/app_version and set latestVersionCode to the new Android
/// versionCode (the number after the `+` in pubspec.yaml's version line).
/// Set updateRequired to true only for releases users truly cannot skip
/// (e.g. a breaking backend change) -- that shows a non-dismissible prompt
/// instead of a dismissible banner.
final appUpdateStatusProvider = FutureProvider<AppUpdateStatus?>((ref) async {
  // Best-effort: creates system_config/app_version with today's version as
  // the baseline the first time this ever runs, so the doc exists to edit
  // later instead of silently doing nothing. Clients can't write to
  // system_config directly (firestore.rules), so this has to go through a
  // Cloud Function. Safe to ignore failures -- worst case, the doc doesn't
  // exist yet and this check just finds nothing to compare against below.
  try {
    await FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable('ensureAppVersionConfig')
        .call();
  } catch (_) {}

  try {
    final snap = await FirebaseFirestore.instance
        .collection('system_config')
        .doc('app_version')
        .get();
    if (!snap.exists) return null;

    final data = snap.data()!;
    final latestVersionCode = (data['latestVersionCode'] as num?)?.toInt();
    if (latestVersionCode == null) return null;

    final packageInfo = await PackageInfo.fromPlatform();
    final currentVersionCode = int.tryParse(packageInfo.buildNumber) ?? 0;
    if (currentVersionCode >= latestVersionCode) return null;

    return AppUpdateStatus(
      latestVersionName: data['latestVersionName'] as String? ?? '',
      updateRequired: data['updateRequired'] as bool? ?? false,
      updateMessage: data['updateMessage'] as String? ??
          'A new version is available with bug fixes and improvements.',
    );
  } catch (_) {
    return null;
  }
});
