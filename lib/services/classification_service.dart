import '../models/transaction.dart';
import '../database/database_helper.dart';

/// Only offer local suggestions. A missing label is never a reason to prompt.
String? suggest(Transaction t, Iterable<Transaction> history) {
  final votes = <String, int>{};
  for (final old in history) {
    if (old.category == pending ||
        old.isExpense != t.isExpense ||
        old.id == t.id) {
      continue;
    }
    if ((old.timestamp.hour - t.timestamp.hour).abs() > 2 ||
        (old.fen - t.fen).abs() > t.fen * .25) {
      continue;
    }
    votes.update(old.category, (v) => v + 1, ifAbsent: () => 1);
  }
  final sorted = votes.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  if (sorted.isEmpty ||
      sorted.first.value < 2 ||
      sorted.length > 1 && sorted.first.value == sorted[1].value) {
    return null;
  }
  return sorted.first.key;
}

String? safeMerchant(String name) {
  final clean = name.trim();
  if (!reliable(normalize(clean)) ||
      !RegExp(r'^[a-zA-Z\u4e00-\u9fa5· ]{2,32}$').hasMatch(clean)) {
    return null;
  }
  return clean;
}
