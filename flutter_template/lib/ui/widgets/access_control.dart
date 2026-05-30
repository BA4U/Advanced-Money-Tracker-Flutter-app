import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../providers/workspace_provider.dart';

class AccessControl extends StatelessWidget {
  final List<String> allowedRoles;
  final Widget child;
  final Widget fallback;

  const AccessControl({
    Key? key,
    required this.allowedRoles,
    required this.child,
    this.fallback = const SizedBox.shrink(),
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final workspaceProvider = context.watch<WorkspaceProvider>();
    final currentUser = FirebaseAuth.instance.currentUser;

    if (currentUser == null) return fallback;

    final userRole = workspaceProvider.getCurrentUserRole(currentUser.uid);

    if (userRole != null && allowedRoles.contains(userRole)) {
      return child;
    }

    return fallback;
  }
}

// Example usage:
// AccessControl(
//   allowedRoles: const ['Owner', 'Editor'],
//   child: FloatingActionButton(
//     onPressed: () => _addTransaction(),
//     child: Icon(Icons.add),
//   ),
// )
