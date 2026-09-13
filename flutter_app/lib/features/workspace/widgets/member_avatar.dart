import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/colors.dart';
import '../providers/member_profile_provider.dart';

/// Circular avatar for a workspace member (or the current user) that shows their
/// LIVE profile photo — fetched from their user doc — falling back to the photo
/// snapshot stored on the member, then to an initial. Optionally draws a
/// role-colored ring around it.
class MemberAvatar extends ConsumerWidget {
  final String userId;
  final String? fallbackPhotoURL;
  final String? displayName;
  final String? email;
  final double radius;
  final Color? borderColor;
  final double borderWidth;

  const MemberAvatar({
    super.key,
    required this.userId,
    this.fallbackPhotoURL,
    this.displayName,
    this.email,
    this.radius = 20,
    this.borderColor,
    this.borderWidth = 2,
  });

  ImageProvider? _imageFor(String? url) {
    if (url == null || url.isEmpty || url.contains(r'${')) return null;
    try {
      if (url.startsWith('data')) {
        return MemoryImage(base64Decode(url.split(',').last));
      }
      return NetworkImage(url);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = ref.watch(memberProfileProvider(userId)).valueOrNull;
    final photo = live?.photoURL ?? fallbackPhotoURL;
    final name = displayName ?? live?.displayName ?? email;
    final initial = (name != null && name.isNotEmpty)
        ? name[0].toUpperCase()
        : ((email != null && email!.isNotEmpty) ? email![0].toUpperCase() : 'U');
    final image = _imageFor(photo);

    Widget avatar = CircleAvatar(
      radius: radius,
      backgroundColor: AppColors.primaryColor.withOpacity(0.12),
      backgroundImage: image,
      child: image == null
          ? Text(
              initial,
              style: TextStyle(
                color: AppColors.primaryColor,
                fontWeight: FontWeight.w900,
                fontSize: radius * 0.75,
              ),
            )
          : null,
    );

    if (borderColor != null) {
      avatar = Container(
        padding: EdgeInsets.all(borderWidth),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: borderColor!, width: borderWidth),
        ),
        child: avatar,
      );
    }
    return avatar;
  }
}
