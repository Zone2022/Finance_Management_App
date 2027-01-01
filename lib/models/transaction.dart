import 'dart:convert';

const pending = '待分类';

class Transaction {
  final int? id;
  final double amount;
  final String merchantName;
  final String category;
  final String source; // 'wechat' or 'alipay'
  final DateTime timestamp;
  final String? note;
  final String? eventId;
  final bool isExpense;
  final List<String> tags;
  final String basis;
  final bool suspect;
  final int revision;
  int get fen => (amount * 100).round();

  const Transaction({
    this.id,
    required this.amount,
    required this.merchantName,
    required this.category,
    required this.source,
    required this.timestamp,
    this.note,
    this.eventId,
    this.isExpense = true,
    this.tags = const [],
    this.basis = '手动',
    this.suspect = false,
    this.revision = 0,
  });

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'amount': amount,
      'amount_fen': (amount * 100).round(),
      'merchant_name': merchantName,
      'category': category,
      'source': source,
      'timestamp': timestamp.toIso8601String(),
      'note': note,
      'event_id': eventId,
      'is_expense': isExpense ? 1 : 0,
    };
  }

  Map<String, dynamic> ledgerMap() => {
    ...toMap(),
    'basis': basis,
    'tags': jsonEncode(tags.toSet().toList()),
    'suspect': suspect ? 1 : 0,
  };
  factory Transaction.fromMap(Map<String, dynamic> map) {
    return Transaction(
      tags: (jsonDecode(map['tags'] as String? ?? '[]') as List).cast<String>(),
      basis: map['basis'] as String? ?? '手动',
      suspect: map['suspect'] == 1,
      revision: map['rev'] as int? ?? 0,
      id: map['id'] as int?,
      amount: map['amount_fen'] == null
          ? (map['amount'] as num).toDouble()
          : (map['amount_fen'] as num).toInt() / 100,
      merchantName: map['merchant_name'] as String,
      category: map['category'] as String,
      source: map['source'] as String,
      timestamp: DateTime.parse(map['timestamp'] as String),
      note: map['note'] as String?,
      eventId: map['event_id'] as String?,
      isExpense: (map['is_expense'] as int) == 1,
    );
  }

  Transaction copyWith({
    int? id,
    double? amount,
    String? merchantName,
    String? category,
    String? source,
    DateTime? timestamp,
    String? note,
    bool? isExpense,
    List<String>? tags,
    String? basis,
    bool? suspect,
  }) {
    return Transaction(
      id: id ?? this.id,
      tags: tags ?? this.tags,
      basis: basis ?? this.basis,
      suspect: suspect ?? this.suspect,
      revision: revision,
      amount: amount ?? this.amount,
      merchantName: merchantName ?? this.merchantName,
      category: category ?? this.category,
      source: source ?? this.source,
      timestamp: timestamp ?? this.timestamp,
      note: note ?? this.note,
      eventId: eventId,
      isExpense: isExpense ?? this.isExpense,
    );
  }

  @override
  String toString() =>
      'Transaction(amount: \$${amount.toStringAsFixed(2)}, merchant: $merchantName, category: $category)';
}
