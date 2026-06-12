import 'package:flutter/widgets.dart';
import '../../l10n/gen/app_localizations.dart';

/// Shorthand: `context.l10n.someKey`
extension L10nX on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
}
