import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'services/workspace_service.dart';

// Placeholder screens for routing
class HomeScreen extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: Text('Home')));
}

class InviteProcessingScreen extends StatefulWidget {
  final String? token;
  const InviteProcessingScreen({Key? key, this.token}) : super(key: key);

  @override
  _InviteProcessingScreenState createState() => _InviteProcessingScreenState();
}

class _InviteProcessingScreenState extends State<InviteProcessingScreen> {
  @override
  void initState() {
    super.initState();
    _processToken();
  }

  Future<void> _processToken() async {
    if (widget.token == null) {
      // Handle missing token
      if (mounted) context.go('/');
      return;
    }

    final workspaceService = WorkspaceService();
    final success = await workspaceService.acceptInvitation(widget.token!);
    
    if (mounted) {
      if (success) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Joined Workspace Successfully!')));
      } else {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Failed to join workspace. Link may be invalid or expired.')));
      }
      context.go('/');
    }
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Processing Invitation...'),
          ],
        ),
      ),
    );
  }
}

final appRouter = GoRouter(
  initialLocation: '/',
  routes: [
    GoRoute(
      path: '/',
      builder: (context, state) => HomeScreen(),
    ),
    GoRoute(
      path: '/invite',
      builder: (context, state) {
        final token = state.uri.queryParameters['token'];
        return InviteProcessingScreen(token: token);
      },
    ),
  ],
);
