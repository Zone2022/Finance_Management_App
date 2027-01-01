part of 'database_helper.dart';

typedef RowData = Map<String, Object?>;
typedef Plan = ({
  String kind,
  String name,
  int used,
  int? limit,
  bool override,
  bool recurring,
});
int priority(Plan a, Plan b) {
  double score(Plan p) => p.limit == null
      ? -1
      : p.limit == 0
      ? (p.used == 0 ? 1 : double.infinity)
      : p.used / p.limit!;
  final diff = score(b).compareTo(score(a));
  return diff != 0 ? diff : b.used.compareTo(a.used);
}

int dailyAvailable(int left, DateTime today) => left <= 0
    ? 0
    : left ~/ (DateTime(today.year, today.month + 1, 0).day - today.day + 1);

extension Plans on DatabaseHelper {
  Future<T> mutate<T>(Future<T> Function(DatabaseExecutor) action) async {
    final result = await (await database).transaction(action);
    _changes.add(null);
    return result;
  }

  Future<List<String>> names(String kind, {bool archived = false}) async => [
    for (final r in await (await database).query(
      kind == 'tag' ? 'labels' : 'categories',
      where: 'archived=?',
      whereArgs: [archived ? 1 : 0],
      orderBy: 'id',
    ))
      r['name'] as String,
  ];

  Future<void> changeName(
    String kind,
    String name, {
    String? to,
    bool? archive,
    bool merge = false,
  }) => mutate((db) async {
    final table = kind == 'tag' ? 'labels' : 'categories';
    if (normalize(name).isEmpty ||
        name == pending ||
        name.length > 24 ||
        to == pending ||
        to != null && (normalize(to).isEmpty || to.length > 24 || to == name)) {
      throw ArgumentError('名称无效');
    }
    if (archive != null) {
      await db.update(
        table,
        {'archived': archive ? 1 : 0},
        where: 'name=?',
        whereArgs: [name],
      );
      return;
    }
    if (kind == 'tag' && !merge) {
      final key = normalize(to ?? name);
      final others = await db.query(table, columns: ['name']);
      if (others.any(
        (r) =>
            normalize(r['name'] as String) == key &&
            (to == null || r['name'] != name),
      )) {
        throw StateError('已有同义标签，请使用合并');
      }
    }
    if (to == null) {
      await db.insert(table, {
        'name': name,
        if (kind != 'tag') ...{'color_value': 0xff815577, 'icon': '0'},
      });
      return;
    }
    if (merge) {
      final occupied = await db.rawQuery(
        'SELECT DISTINCT name FROM plans WHERE kind=? AND name IN (?,?)',
        [kind, name, to],
      );
      if (occupied.length > 1) throw StateError('两项都有预算，请先处理额度冲突');
      if ((await db.query(
        table,
        where: 'name=? AND archived=0',
        whereArgs: [to],
      )).isEmpty) {
        throw ArgumentError();
      }
      await db.delete(table, where: 'name=?', whereArgs: [name]);
    } else {
      await db.update(table, {'name': to}, where: 'name=?', whereArgs: [name]);
    }
    await db.update(
      'plans',
      {'name': to},
      where: 'kind=? AND name=?',
      whereArgs: [kind, name],
    );
    if (kind == 'category') {
      await db.rawUpdate(
        'UPDATE transactions SET category=?,rev=rev+1 WHERE category=?',
        [to, name],
      );
      await db.update(
        'merchant_rules',
        {'category': to},
        where: 'category=?',
        whereArgs: [name],
      );
    } else {
      for (final row in await db.query('transactions', where: "tags!='[]'")) {
        final tags = (jsonDecode(row['tags'] as String) as List).toSet();
        if (tags.remove(name)) {
          await db.rawUpdate(
            'UPDATE transactions SET tags=?,rev=rev+1 WHERE id=?',
            [jsonEncode((tags..add(to)).toList()), row['id']],
          );
        }
      }
    }
  });
  Future<void> setPlan(
    DateTime month,
    String kind,
    String name,
    int? limit, {
    bool recurring = false,
    bool reset = false,
  }) => mutate((db) async {
    if (limit != null && (limit < 0 || limit > 999999999999)) {
      throw ArgumentError.value(limit);
    }
    final key = {
      'month': _monthKey(month),
      'kind': kind,
      'name': name,
      'recurring': recurring ? 1 : 0,
    };
    if (reset) {
      await db.delete(
        'plans',
        where: 'month=? AND kind=? AND name=? AND recurring=?',
        whereArgs: key.values.toList(),
      );
    } else {
      await db.insert('plans', {
        ...key,
        'amount': limit,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  });
  Future<List<Plan>> plans(DateTime month, String kind) async {
    final db = await database;
    final k = _monthKey(month);
    final limits = await db.query(
      'plans',
      where: 'kind=? AND (month=? OR (recurring=1 AND month<?))',
      whereArgs: [kind, k, k],
      orderBy: 'month,recurring DESC',
    );
    final latest = {for (final r in limits) r['name'] as String: r};
    final totals = <String, int>{if (kind == 'total') '总预算': 0};
    final column = kind == 'tag'
        ? 'tags'
        : kind == 'total'
        ? "'总预算'"
        : 'category';
    final sums = await db.rawQuery(
      'SELECT $column AS bucket,SUM(amount_fen) AS spent FROM transactions WHERE deleted=0 AND is_expense=1 AND timestamp>=? AND timestamp<? GROUP BY bucket',
      [
        DateTime(month.year, month.month).toIso8601String(),
        DateTime(month.year, month.month + 1).toIso8601String(),
      ],
    );
    for (final row in sums) {
      final value = row['bucket'] as String;
      for (final name
          in kind == 'tag'
              ? (jsonDecode(value) as List).cast<String>()
              : [value]) {
        if (name != pending) {
          totals[name] = (totals[name] ?? 0) + (row['spent'] as int);
        }
      }
    }
    final all = {
      if (kind != 'total') ...await names(kind),
      ...totals.keys,
      ...latest.keys,
    };
    return [
      for (final name in all)
        (
          kind: kind,
          name: name,
          used: totals[name] ?? 0,
          limit: latest[name]?['amount'] as int?,
          override: latest[name]?['recurring'] == 0,
          recurring: latest[name]?['recurring'] == 1,
        ),
    ]..sort(priority);
  }
}
