import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Holds GlobalKeys used by the interactive spotlight walkthrough to locate
/// targets across Dashboard and AppScaffold.
class TutorialKeys {
  final GlobalKey micKey = GlobalKey();
  final GlobalKey addButtonKey = GlobalKey();
  final GlobalKey goalsTabKey = GlobalKey();
  final GlobalKey aiCoachFabKey = GlobalKey();
}

final tutorialKeysProvider = Provider<TutorialKeys>((ref) {
  return TutorialKeys();
});
