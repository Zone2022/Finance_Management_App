/// A persisted substring rule. Longer keywords win; newer IDs break ties.
class MerchantRule {
  const MerchantRule({
    required this.id,
    required this.keyword,
    required this.category,this.priority=3,
  });

  final int id;
  final String keyword;
  final String category;
  final int priority;
  String get origin=>priority==2?'已学习 · 精确匹配':priority==1?'内置':'手动';

  factory MerchantRule.fromMap(Map<String, Object?> row) => MerchantRule(
    id: row['id'] as int,
    keyword: row['keyword'] as String,
    category: row['category'] as String, priority:row['priority'] as int? ?? 3,
  );
}
