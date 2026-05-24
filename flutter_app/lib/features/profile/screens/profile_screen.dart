import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/colors.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/firestore_service.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

final profileProvider = FutureProvider.family<Map<String, dynamic>, String>((ref, userId) async {
  final firestore = ref.read(firestoreServiceProvider);
  final doc = await firestore.userDoc(userId).get();
  return doc.data() ?? {};
});

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    if (user == null) return const SizedBox();

    final profileAsync = ref.watch(profileProvider(user.uid));
    final auth = ref.read(authServiceProvider);

    return profileAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Error: $e')),
      data: (data) {
        final displayName = data['displayName'] as String? ?? user.email?.split('@').first ?? 'User';
        final email = data['email'] as String? ?? user.email ?? '';
        final photoURL = data['photoURL'] as String?;
        final createdAt = data['createdAt'] as int? ?? 0;
        final memberSince = createdAt > 0
            ? DateTime.fromMillisecondsSinceEpoch(createdAt)
            : null;

        return SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const SizedBox(height: 32),
              // Avatar
              CircleAvatar(
                radius: 48,
                backgroundColor: AppColors.primaryColor,
                backgroundImage: photoURL != null ? NetworkImage(photoURL) : null,
                child: photoURL == null
                    ? Text(
                        displayName.isNotEmpty ? displayName[0].toUpperCase() : '?',
                        style: const TextStyle(fontSize: 36, fontWeight: FontWeight.bold, color: Colors.white),
                      )
                    : null,
              ),
              const SizedBox(height: 16),
              Text(displayName,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: AppColors.textMain)),
              const SizedBox(height: 4),
              Text(email,
                style: const TextStyle(color: AppColors.textMuted, fontSize: 14)),
              if (memberSince != null) ...[
                const SizedBox(height: 8),
                Text('Member since ${memberSince.year}',
                  style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
              ],
              const SizedBox(height: 32),

              // Stats placeholder
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _StatItem(icon: PhosphorIcons.coin(), label: 'Workspaces', value: '1'),
                    _StatItem(icon: PhosphorIcons.target(), label: 'Goals', value: '-'),
                    _StatItem(icon: PhosphorIcons.star(), label: 'Streak', value: '-'),
                  ],
                ),
              ),
              const SizedBox(height: 32),

              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    await auth.signOut();
                  },
                  icon: Icon(PhosphorIcons.signOut(), color: AppColors.danger),
                  label: const Text('Log Out', style: TextStyle(color: AppColors.danger)),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppColors.danger),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _StatItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _StatItem({required this.icon, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(icon, color: AppColors.primaryColor, size: 24),
        const SizedBox(height: 8),
        Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
      ],
    );
  }
}
