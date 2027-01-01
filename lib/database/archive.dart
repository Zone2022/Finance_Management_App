part of 'database_helper.dart';

// Explicit allowlist: never serialize secure storage, notifications or raw files.
const _tables = [
  'categories',
  'merchant_rules',
  'labels',
  'transactions',
  'plans',
  'evidence',
  'signals',
  'batches',
  'journal',
  'preferences',
];

extension LedgerArchive on DatabaseHelper {
  Future<String> snapshot() async => (await database).transaction((db) async {
    final data = jsonEncode({
      for (final name in _tables) name: await db.query(name),
    });
    return jsonEncode({
      'version': 1,
      'sha256': sha256.convert(utf8.encode(data)).toString(),
      'data': data,
    });
  });
  Future<int> restore(
    String text, {
    bool preview = true,
    String? expected,
  }) async {
    final envelope = jsonDecode(text);
    final data = envelope['data'] as String;
    if (envelope['version'] != 1 ||
        sha256.convert(utf8.encode(data)).toString() != envelope['sha256']) {
      throw const FormatException('备份版本或校验值不符');
    }
    final tables = jsonDecode(data) as Map;
    final count = (tables['transactions'] as List)
        .where((r) => r['deleted'] == 0)
        .length;
    try {
      await mutate((db) async {
        if (expected != null) {
          final before = jsonEncode({
            for (final name in _tables) name: await db.query(name),
          });
          if (before != jsonDecode(expected)['data']) {
            throw const FormatException('预览后账本发生变化，请重新核对');
          }
        }
        final transactionColumns = (await db.rawQuery(
          'PRAGMA table_info(transactions)',
        )).map((r) => r['name']).toSet();
        for (final name in _tables) {
          final cols = (await db.rawQuery(
            'PRAGMA table_info($name)',
          )).map((r) => r['name']).toSet();
          await db.delete(name);
          final batch = db.batch();
          for (final row in tables[name] as List) {
            final fields = Map<String, Object?>.from(row);
            if (fields.length != cols.length ||
                !cols.containsAll(fields.keys)) {
              throw const FormatException('备份字段不兼容');
            }
            if (name == 'transactions') {
              final t = Transaction.fromMap(fields);
              if (t.fen <= 0) throw const FormatException('金额无效');
            }
            if (name == 'evidence') {
              final proof = Transaction.fromMap(
                jsonDecode(fields['payload'] as String),
              );
              if (proof.eventId != fields['event'] || proof.fen <= 0) {
                throw const FormatException('交易来源无效');
              }
            }
            if (name == 'journal' && fields['prior'] != null) {
              final prior = Map<String, Object?>.from(
                jsonDecode(fields['prior'] as String),
              );
              if (prior['id'] != fields['tid'] ||
                  !transactionColumns.containsAll(prior.keys)) {
                throw const FormatException('导入历史无效');
              }
            }
            if (name == 'plans' &&
                (!['category', 'tag', 'total'].contains(fields['kind']) ||
                    fields['amount'] != null &&
                        (fields['amount'] as int) < 0)) {
              throw const FormatException('预算无效');
            }
            batch.insert(name, fields);
          }
          await batch.commit(noResult: true);
        }
        if ((await db.rawQuery(
          'SELECT 1 FROM evidence WHERE tid IS NOT NULL AND tid NOT IN (SELECT id FROM transactions) LIMIT 1',
        )).isNotEmpty) {
          throw const FormatException('来源不完整');
        }
        if (preview) throw const _Rollback();
      });
    } on _Rollback {
      return count;
    }
    return count;
  }
}

class _Rollback implements Exception {
  const _Rollback();
}
