import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../services/firestore_service.dart';
import '../services/auth_service.dart';

final userCurrencyProvider = FutureProvider<String>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return 'INR';
  final firestore = ref.read(firestoreServiceProvider);
  final doc = await firestore.userDoc(user.uid).get();
  return doc.data()?['currency'] as String? ?? 'INR';
});

IconData currencyIcon(String code) {
  switch (code.toUpperCase()) {
    case 'INR': return PhosphorIcons.currencyInr();
    case 'EUR': return PhosphorIcons.currencyEur();
    case 'GBP': return PhosphorIcons.currencyGbp();
    case 'JPY':
    case 'CNY': return PhosphorIcons.currencyJpy();
    case 'KRW': return PhosphorIcons.currencyKrw();
    case 'RUB': return PhosphorIcons.currencyRub();
    case 'BTC': return PhosphorIcons.currencyBtc();
    default: return PhosphorIcons.currencyDollar();
  }
}
