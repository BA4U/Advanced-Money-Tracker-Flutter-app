import 'package:flutter_test/flutter_test.dart';
import 'package:advanced_money_tracker/core/utils/haptics.dart';
import 'package:advanced_money_tracker/core/services/quick_actions_service.dart';
import 'package:advanced_money_tracker/core/services/in_app_update_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Haptics Engine tests', () {
    test('Haptic triggers execute normally without throwing', () {
      expect(() => Haptics.light(), returnsNormally);
      expect(() => Haptics.medium(), returnsNormally);
      expect(() => Haptics.selection(), returnsNormally);
      expect(() => Haptics.success(), returnsNormally);
      expect(() => Haptics.heavy(), returnsNormally);
    });
  });

  group('QuickActionsService tests', () {
    test('Service instance exists and checkPendingAction handles null safely', () {
      final service = QuickActionsService.instance;
      expect(service, isNotNull);
      expect(() => service.checkPendingAction(), returnsNormally);
    });
  });

  group('InAppUpdateService tests', () {
    test('checkForUpdates handles execution safely on non-PlayStore/test environment', () async {
      final service = InAppUpdateService.instance;
      expect(service, isNotNull);
      expect(() async => await service.checkForUpdates(), returnsNormally);
    });
  });
}
