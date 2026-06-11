import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'platform_initializer.dart';

class WebInitializer implements PlatformInitializer {
  @override
  Future<void> initMain() async {
    debugPrint('Web initialized - mobile services skipped');
  }

  @override
  void initAppState(WidgetRef ref) {
    debugPrint('Web state initialized');
  }
}

PlatformInitializer getPlatformInitializer() => WebInitializer();
