import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Lightweight, ultra-responsive tactile haptic feedback engine.
/// Provides tactile micro-interactions on Android and iOS while gracefully
/// no-oping on web/unsupported devices without overhead or errors.
class Haptics {
  Haptics._();

  /// Subtle click for standard buttons, chips, filters, and icon taps.
  static void light() {
    try {
      if (!kIsWeb) {
        HapticFeedback.lightImpact();
      }
    } catch (_) {}
  }

  /// Solid tactile click for setting switches, confirmation toggles, and modal openings.
  static void medium() {
    try {
      if (!kIsWeb) {
        HapticFeedback.mediumImpact();
      }
    } catch (_) {}
  }

  /// Crisp feedback when scrolling pickers, sliders, or selecting items in a list.
  static void selection() {
    try {
      if (!kIsWeb) {
        HapticFeedback.selectionClick();
      }
    } catch (_) {}
  }

  /// Double micro-tap for positive achievements (transaction saved, goal reached).
  static void success() {
    try {
      if (!kIsWeb) {
        HapticFeedback.lightImpact();
        Future.delayed(const Duration(milliseconds: 70), () {
          try {
            HapticFeedback.lightImpact();
          } catch (_) {}
        });
      }
    } catch (_) {}
  }

  /// Warning / strong feedback for deletes or destructive actions.
  static void heavy() {
    try {
      if (!kIsWeb) {
        HapticFeedback.heavyImpact();
      }
    } catch (_) {}
  }
}
