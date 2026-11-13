/// Naming for a user's own (personal) workspace.
///
/// Every account used to get a workspace literally called "Personal Workspace",
/// which read badly in invite emails ("join their Personal Workspace") when the
/// invitee already has one of their own. The default is now "<Name> workspace".
///
/// This runs on the signup / first-login path, so it must NEVER throw and must
/// always return a usable, non-empty name — any odd input (null, empty, "User",
/// an email with no letters, emoji, very long strings) falls back to
/// [fallbackPersonalWorkspaceName].
library;

/// What older accounts have stored. Treated as "not renamed by the user".
const String legacyPersonalWorkspaceName = 'Personal Workspace';

/// Used when no usable name can be found anywhere.
const String fallbackPersonalWorkspaceName = 'My workspace';

const int _maxNameLength = 20;

/// Returns e.g. "Anuj workspace" for display name "Anuj Kumar", or for
/// email "anuj.kumar@gmail.com" when there is no display name.
String personalWorkspaceName({String? displayName, String? email}) {
  try {
    final first = _firstName(displayName) ?? _firstNameFromEmail(email);
    if (first == null) return fallbackPersonalWorkspaceName;
    return '$first workspace';
  } catch (_) {
    return fallbackPersonalWorkspaceName;
  }
}

/// True when [name] is the old hard-coded default (or blank) and may be
/// replaced with the personalised name. A name the user chose is never touched.
bool isLegacyPersonalWorkspaceName(String? name) {
  final n = (name ?? '').trim();
  return n.isEmpty || n == legacyPersonalWorkspaceName;
}

String? _firstName(String? displayName) {
  final raw = (displayName ?? '').trim();
  if (raw.isEmpty || raw.toLowerCase() == 'user') return null;
  return _cleanToken(raw.split(RegExp(r'\s+')).first);
}

String? _firstNameFromEmail(String? email) {
  final local = (email ?? '').trim().split('@').first;
  if (local.isEmpty) return null;
  // "ram.kumar_92" -> "ram"; "92" -> nothing usable.
  for (final part in local.split(RegExp(r'[^\p{L}]+', unicode: true))) {
    final t = _cleanToken(part);
    if (t != null) return t;
  }
  return null;
}

String? _cleanToken(String token) {
  // Keep letters (any script), marks, apostrophes and hyphens only.
  final cleaned = token.replaceAll(RegExp(r"[^\p{L}\p{M}'\-]", unicode: true), '');
  if (cleaned.isEmpty || cleaned.toLowerCase() == 'user') return null;
  final limited = cleaned.length > _maxNameLength
      ? cleaned.substring(0, _maxNameLength)
      : cleaned;
  return limited[0].toUpperCase() + limited.substring(1);
}
