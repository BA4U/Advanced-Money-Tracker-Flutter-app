import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/auth_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

enum Feature {
  smartAdvisor,
  unlimitedAI,
  workspaceCollaboration,
  dataExport,
  customCategories,
  smsDetection
}

class CapabilityService {
  final String tier;

  CapabilityService(this.tier);

  bool canAccess(Feature feature) {
    switch (feature) {
      case Feature.smartAdvisor:
        return tier == 'premium' || tier == 'pro';
      case Feature.unlimitedAI:
        return tier == 'pro';
      case Feature.workspaceCollaboration:
        return tier == 'premium' || tier == 'pro';
      case Feature.customCategories:
        return true; // Everyone gets this in current model
      case Feature.dataExport:
        return tier == 'pro';
      case Feature.smsDetection:
        return tier == 'premium' || tier == 'pro';
    }
  }

  int get dailyAiLimit {
    if (tier == 'pro') return 999; // Unlimited for practical purposes
    if (tier == 'premium') return 20;
    return 5;
  }
}

final capabilityProvider = FutureProvider<CapabilityService>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return CapabilityService('free');
  
  final doc = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
  final tier = doc.data()?['tier'] ?? 'free';
  return CapabilityService(tier);
});
