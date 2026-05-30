import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

abstract class PlatformInitializer {
  Future<void> initMain();
  void initAppState(WidgetRef ref);
}

// Stub implementation for compilation
PlatformInitializer getPlatformInitializer() => throw UnsupportedError('Cannot create initializer');
