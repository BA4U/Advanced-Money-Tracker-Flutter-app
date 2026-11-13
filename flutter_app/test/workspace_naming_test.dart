import 'package:flutter_test/flutter_test.dart';
import 'package:advanced_money_tracker/features/workspace/utils/workspace_naming.dart';

void main() {
  group('personalWorkspaceName', () {
    test('uses first word of display name', () {
      expect(personalWorkspaceName(displayName: 'Anuj Kumar'), 'Anuj workspace');
      expect(personalWorkspaceName(displayName: '  ram  '), 'Ram workspace');
    });

    test('falls back to the email when there is no usable display name', () {
      expect(personalWorkspaceName(displayName: null, email: 'ram.kumar@gmail.com'), 'Ram workspace');
      expect(personalWorkspaceName(displayName: 'User', email: 'priya_92@x.com'), 'Priya workspace');
      expect(personalWorkspaceName(displayName: '', email: 'anuj@x.com'), 'Anuj workspace');
    });

    test('never throws and always returns something usable', () {
      expect(personalWorkspaceName(), fallbackPersonalWorkspaceName);
      expect(personalWorkspaceName(displayName: '', email: ''), fallbackPersonalWorkspaceName);
      expect(personalWorkspaceName(displayName: '12345', email: '9876@x.com'), fallbackPersonalWorkspaceName);
      expect(personalWorkspaceName(displayName: '😀😀', email: '@'), fallbackPersonalWorkspaceName);
      expect(personalWorkspaceName(displayName: 'User', email: 'user@x.com'), fallbackPersonalWorkspaceName);
    });

    test('limits very long names and keeps non-latin names', () {
      final long = personalWorkspaceName(displayName: 'A' * 80);
      expect(long.length, lessThanOrEqualTo(20 + ' workspace'.length));
      expect(personalWorkspaceName(displayName: 'अनुज शर्मा'), 'अनुज workspace');
    });
  });

  group('isLegacyPersonalWorkspaceName', () {
    test('only the old default or blank counts', () {
      expect(isLegacyPersonalWorkspaceName('Personal Workspace'), isTrue);
      expect(isLegacyPersonalWorkspaceName(''), isTrue);
      expect(isLegacyPersonalWorkspaceName(null), isTrue);
      expect(isLegacyPersonalWorkspaceName('Family Budget'), isFalse);
      expect(isLegacyPersonalWorkspaceName('Anuj workspace'), isFalse);
    });
  });
}
