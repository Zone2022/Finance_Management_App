part of 'database_helper.dart';

Future<void> _upgradeLedger(Database db, {required bool legacy}) async {
  for (final statement in [
    "CREATE TABLE IF NOT EXISTS categories(id INTEGER PRIMARY KEY,name TEXT,icon TEXT,color_value INTEGER)",
    "CREATE TABLE IF NOT EXISTS merchant_rules(id INTEGER PRIMARY KEY,keyword TEXT,category TEXT)",
    "ALTER TABLE categories ADD COLUMN archived INTEGER DEFAULT 0",
    "CREATE UNIQUE INDEX category_name ON categories(name)",
    "ALTER TABLE merchant_rules ADD COLUMN priority INTEGER DEFAULT 3",
    "CREATE TABLE labels(id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT UNIQUE,archived INTEGER DEFAULT 0)",
    "ALTER TABLE transactions ADD COLUMN tags TEXT DEFAULT '[]'",
    "ALTER TABLE transactions ADD COLUMN basis TEXT DEFAULT '历史记录'",
    "ALTER TABLE transactions ADD COLUMN rev INTEGER DEFAULT 0",
    "ALTER TABLE transactions ADD COLUMN suspect INTEGER DEFAULT 0",
    "ALTER TABLE transactions ADD COLUMN deleted INTEGER DEFAULT 0",
    "ALTER TABLE transactions ADD COLUMN learned INTEGER DEFAULT 0",
    "CREATE INDEX candidates ON transactions(amount_fen,is_expense,timestamp)",
    "CREATE TABLE plans(kind TEXT,name TEXT,month TEXT,recurring INTEGER,amount INTEGER,PRIMARY KEY(kind,name,month,recurring))",
    "INSERT INTO plans SELECT 'category',category,month,0,limit_fen FROM monthly_budgets",
    "DROP TABLE monthly_budgets",
    "CREATE TABLE evidence(event TEXT PRIMARY KEY,tid INTEGER,source TEXT,payload TEXT,batch INTEGER)",
    "CREATE INDEX by_transaction ON evidence(tid)",
    "CREATE TABLE batches(id INTEGER PRIMARY KEY AUTOINCREMENT,digest TEXT,created INTEGER,summary TEXT,undone INTEGER DEFAULT 0)",
    "CREATE TABLE journal(batch INTEGER,event TEXT,tid INTEGER,prior TEXT,revision INTEGER,PRIMARY KEY(batch,event))",
    "CREATE INDEX journal_transaction ON journal(tid)",
    "CREATE TABLE signals(event TEXT PRIMARY KEY,word TEXT)",
    "CREATE TABLE preferences(name TEXT PRIMARY KEY,value TEXT)",
  ]) {
    await db.execute(statement);
  }
  if (legacy) {
    // v4 lacked provenance. Only exact unchanged seed rows can be promoted.
    for (final (i, rule) in DatabaseHelper._builtins.indexed) {
      await db.update(
        'merchant_rules',
        {'priority': 1},
        where: 'id=? AND keyword=? AND category=?',
        whereArgs: [i + 1, rule['keyword']!, rule['category']!],
      );
    }
  }
  if (!legacy) {
    await db.execute('UPDATE merchant_rules SET priority=1');
  } else {
    await db.execute(
      "INSERT OR IGNORE INTO categories(name,icon,color_value) SELECT category,'0',4286663543 FROM transactions",
    );
    final rows = await db.query('transactions', where: 'event_id IS NOT NULL');
    for (final r in rows) {
      await _attach(db, Transaction.fromMap(r), r['id'] as int, null);
    }
  }
}

String normalize(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[\s·（）()\-]'), '')
    .replaceAll('咖啡店', '咖啡')
    .replaceAll('coffee', '咖啡');
bool reliable(String s) =>
    s.isNotEmpty &&
    !RegExp('未知|微信|支付宝|银行|淘宝|美团|京东|拼多多|天猫|抖音|手动记账|未填写').hasMatch(s);

Future<(String?, String)> _classify(
  DatabaseExecutor db,
  String merchant,
) async {
  final key = normalize(merchant);
  if (key.isEmpty || key == '未知商户') return (null, '信息不足');
  final rules = await db.rawQuery(
    """SELECT r.* FROM merchant_rules r LEFT JOIN categories c ON c.name=r.category
 WHERE COALESCE(c.archived,0)=0 AND length(trim(keyword))>0 AND (priority=2 AND keyword=? OR priority!=2 AND instr(lower(?),lower(keyword))>0)
 ORDER BY priority DESC,length(keyword) DESC,id DESC""",
    [key, merchant],
  );
  for (final r in rules) {
    if (r['priority'] != 3 && !reliable(key)) continue;
    return (
      r['category'] as String,
      {1: '内置规则', 2: '学习规则', 3: '商户规则'}[r['priority']]!,
    );
  }
  return (null, '待确认');
}

// Learning is derived from the most recent distinct confirmed transactions.
// Undo, deletion and correction invalidate the old vote before recomputation.
Future<void> _learn(DatabaseExecutor db, String merchant) async {
  final key = normalize(merchant);
  if (!reliable(key)) return;
  if ((await db.query(
    'preferences',
    where: 'name=?',
    whereArgs: ['blocked:$key'],
    limit: 1,
  )).isNotEmpty) {
    return;
  }
  await db.delete(
    'merchant_rules',
    where: 'priority=2 AND keyword=?',
    whereArgs: [key],
  );
  final rows = await db.query(
    'transactions',
    columns: ['merchant_name', 'category'],
    where: 'learned=1 AND deleted=0 AND category!=?',
    whereArgs: [pending],
    orderBy: 'timestamp DESC,id DESC',
  );
  final recent = rows
      .where((r) => normalize(r['merchant_name'] as String) == key)
      .take(3)
      .toList();
  if (recent.length == 3 &&
      recent.map((e) => e['category']).toSet().length == 1) {
    await db.insert('merchant_rules', {
      'keyword': key,
      'category': recent.first['category'],
      'priority': 2,
    });
  }
}

Future<int> _edit(
  DatabaseExecutor db,
  Transaction t, {
  bool vote = true,
}) async {
  final old = (await db.query(
    'transactions',
    where: 'id=? AND deleted=0',
    whereArgs: [t.id],
  )).single;
  if (old['rev'] != t.revision) {
    throw StateError('流水已更新，请重新打开');
  }
  final count = await db.update(
    'transactions',
    {
      ...t.ledgerMap(),
      'basis': vote ? '人工确认' : t.basis,
      'rev': (old['rev'] as int) + 1,
      'learned': vote ? 1 : old['learned'],
      'suspect': old['suspect'],
    },
    where: 'id=?',
    whereArgs: [t.id],
  );
  if (vote) {
    for (final name in {old['merchant_name'] as String, t.merchantName}) {
      await _learn(db, name);
    }
  }
  return count;
}

Future<void> _attach(
  DatabaseExecutor db,
  Transaction t,
  int? id,
  int? batch,
) async {
  if (t.eventId == null) return;
  await db.insert('evidence', {
    'event': t.eventId,
    'tid': id,
    'batch': batch,
    'source': t.source,
    'payload': jsonEncode(t.ledgerMap()..remove('id')),
  });
}

Future<List<RowData>> _candidates(
  DatabaseExecutor db,
  Transaction t,
  bool statement,
) async {
  final range = Duration(seconds: statement ? 120 : 12);
  final rows = await db.rawQuery(
    """SELECT t.* FROM transactions t
 WHERE deleted=0 AND amount_fen=? AND is_expense=? AND timestamp BETWEEN ? AND ?
 AND EXISTS(SELECT 1 FROM evidence e WHERE e.tid=t.id AND e.source!= 'manual')
 AND NOT EXISTS(SELECT 1 FROM evidence e WHERE e.tid=t.id AND e.source=? AND (e.batch IS NOT NULL OR ?=0))""",
    [
      t.fen,
      t.isExpense ? 1 : 0,
      t.timestamp.subtract(range).toIso8601String(),
      t.timestamp.add(range).toIso8601String(),
      t.source,
      statement ? 1 : 0,
    ],
  );
  return rows.where((row) {
    final source = row['source'];
    if (statement) {
      return source == t.source || source == 'bank';
    }
    return (source == 'bank') != (t.source == 'bank');
  }).toList();
}

Future<Transaction> _automatic(
  DatabaseExecutor db,
  Transaction t, {
  int? currentId,
}) async {
  final (category, basis) = await _classify(db, t.merchantName);
  final text = normalize(t.merchantName + (t.note ?? ''));
  final word = RegExp('咖啡|外卖|地铁|打车|奶茶|电影|早餐|午餐|晚餐').firstMatch(text)?.group(0);
  if (word != null &&
      reliable(normalize(t.merchantName)) &&
      t.eventId != null) {
    await db.insert('signals', {
      'event': t.eventId,
      'word': word,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    final count = Sqflite.firstIntValue(
      await db.rawQuery(
        """SELECT COUNT(DISTINCT COALESCE(e.tid,?)) FROM signals s
        LEFT JOIN evidence e ON e.event=s.event LEFT JOIN transactions t ON t.id=e.tid
        WHERE s.word=? AND (t.deleted=0 OR s.event=?)""",
        [currentId ?? -1, word, t.eventId!],
      ),
    )!;
    if (count >= 3 &&
        !(await db.query(
          'labels',
        )).any((r) => normalize(r['name'] as String) == word)) {
      await db.insert('labels', {
        'name': word,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  }
  final tags = [
    for (final row in await db.query('labels', where: 'archived=0'))
      if (text.contains(normalize(row['name'] as String)))
        row['name'] as String,
  ];
  return t.copyWith(category: category ?? pending, basis: basis, tags: tags);
}

typedef ImportSummary = ({
  int added,
  int linked,
  int waiting,
  int skipped,
  int repeated,
});
String summaryText(ImportSummary s) =>
    '新增 ${s.added} · 补全 ${s.linked} · 待核对 ${s.waiting} · 跳过 ${s.skipped} · 重复 ${s.repeated}';

extension Ledger on DatabaseHelper {
  Future<List<RowData>> evidence(int? id) async => (await database).query(
    'evidence',
    where: id == null ? 'tid IS NULL' : 'tid=?',
    whereArgs: id == null ? null : [id],
  );
  Future<List<RowData>> history() async =>
      (await database).query('batches', orderBy: 'id DESC');
  Future<List<RowData>> candidates(Transaction t) async =>
      _candidates(await database, t, true);

  Future<void> capture(Transaction t) => mutate((db) async {
    await _receive(db, t, null);
  });
  Future<ImportSummary> importRows(
    List<Transaction> rows,
    int skipped, {
    bool preview = false,
    int failed = 0,
  }) async {
    final digest = sha256
        .convert(utf8.encode(rows.map((t) => t.eventId).join('|')))
        .toString();
    try {
      return await mutate((db) async {
        final old = await db.query(
          'batches',
          where: 'digest=? AND undone=0',
          whereArgs: [digest],
        );
        if (old.isNotEmpty) {
          return (
            added: 0,
            linked: 0,
            waiting: 0,
            skipped: skipped,
            repeated: rows.length,
          );
        }
        final batch = await db.insert('batches', {
          'created': DateTime.now().millisecondsSinceEpoch,
          'digest': digest,
        });
        final counts = [0, 0, 0, 0];
        int net = 0;
        for (final row in rows) {
          final status = await _receive(db, row, batch);
          counts[status]++;
          if (status == 0) {
            net += row.isExpense ? -row.fen : row.fen;
          }
        }
        final summary = (
          added: counts[0],
          linked: counts[1],
          waiting: counts[2],
          skipped: skipped,
          repeated: counts[3],
        );
        if (preview) throw _Preview(summary);
        await db.update(
          'batches',
          {
            'summary':
                '${summaryText(summary)} · 失败 $failed · 净变动 ${net >= 0 ? "+" : "-"}¥${(net.abs() / 100).toStringAsFixed(2)}',
          },
          where: 'id=?',
          whereArgs: [batch],
        );
        await db.delete(
          'journal',
          where: 'batch IN (SELECT id FROM batches WHERE created<?)',
          whereArgs: [
            DateTime.now()
                .subtract(const Duration(days: 90))
                .millisecondsSinceEpoch,
          ],
        );
        return summary;
      });
    } on _Preview catch (result) {
      return result.summary;
    }
  }

  // Evidence owns replay identity. A missing tid is an unresolved statement
  // row; it must not contribute to spending until the user links or adds it.
  Future<int> _receive(DatabaseExecutor db, Transaction raw, int? batch) async {
    if (!raw.amount.isFinite ||
        raw.amount < 0.01 ||
        raw.amount > 9999999999.99 ||
        ((raw.amount * 100) - raw.fen).abs() > 0.00001) {
      throw const FormatException('无效金额');
    }
    final event = raw.eventId!;
    final old = await db.query(
      'evidence',
      where: 'event=?',
      whereArgs: [event],
    );
    if (old.isNotEmpty) {
      if (batch != null) {
        await db.insert('journal', {
          'event': event,
          'batch': batch,
          'tid': old.first['tid'],
          'revision': -1,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      return 3;
    }
    final rows = await _candidates(db, raw, batch != null);
    // A split wallet and bank pair must never be recombined by reimport.
    // Prefer the original wallet channel over a generic bank observation.
    if (batch != null && rows.any((r) => r['source'] == raw.source)) {
      rows.removeWhere((r) => r['source'] != raw.source);
    }
    final candidate = rows.length == 1 ? Transaction.fromMap(rows.first) : null;
    final conflict =
        candidate != null &&
        reliable(normalize(candidate.merchantName)) &&
        reliable(normalize(raw.merchantName)) &&
        normalize(candidate.merchantName) != normalize(raw.merchantName);
    final weakTimeMatch =
        batch != null &&
        candidate != null &&
        candidate.timestamp.difference(raw.timestamp).abs() >
            const Duration(seconds: 12) &&
        (!reliable(normalize(raw.merchantName)) ||
            !reliable(normalize(candidate.merchantName)));
    final ambiguous = rows.length > 1 || conflict || weakTimeMatch;
    // A statement may enrich an already paired notification, without
    // resolving the bank-versus-wallet question on the user's behalf.
    final sameChannel = batch != null && candidate?.source == raw.source;
    int? id;
    String? prior;
    int rev = 0;
    int status;
    if (ambiguous && batch != null) {
      status = 2;
    } else if (candidate != null &&
        !conflict &&
        (!candidate.suspect || sameChannel)) {
      id = candidate.id!;
      final previous = rows.first;
      prior = jsonEncode(previous);
      rev = (previous['rev'] as int) + 1;
      final update = <String, Object?>{
        'rev': rev,
        if (batch == null || candidate.source == 'bank') 'suspect': 1,
      };
      if (previous['learned'] == 0) {
        final enriched = await _automatic(db, raw, currentId: id);
        if (candidate.merchantName == '未知商户' ||
            candidate.merchantName.isEmpty) {
          update['merchant_name'] = raw.merchantName;
        }
        if (candidate.note?.isNotEmpty != true) update['note'] = raw.note;
        if (candidate.category == pending && enriched.category != pending) {
          update['category'] = enriched.category;
          update['basis'] = enriched.basis;
        }
        if (candidate.tags.isEmpty && previous['rev'] == 0) {
          update['tags'] = jsonEncode(enriched.tags);
        }
      }
      if (previous['learned'] == 0 &&
          raw.source != 'bank' &&
          candidate.source == 'bank') {
        update['source'] = raw.source;
      }
      await db.update('transactions', update, where: 'id=?', whereArgs: [id]);
      status = 1;
    } else if (batch != null && candidate != null) {
      status = 2;
    } else {
      final t = await _automatic(db, raw);
      id = await db.insert(
        'transactions',
        t.copyWith(suspect: ambiguous || candidate != null).ledgerMap(),
      );
      status = 0;
    }
    await _attach(db, raw, id, batch);
    if (batch != null) {
      await db.insert('journal', {
        'batch': batch,
        'event': event,
        'tid': id,
        'prior': prior,
        'revision': rev,
      });
    }
    return status;
  }

  Future<int> undoBatch(int batch) => mutate((db) async {
    final active = await db.query(
      'batches',
      where: 'id=? AND undone=0 AND created>=?',
      whereArgs: [
        batch,
        DateTime.now()
            .subtract(const Duration(days: 90))
            .millisecondsSinceEpoch,
      ],
    );
    if (active.isEmpty) return 0;
    // Resolve all conflicts in one SQLite read. Avoid a platform-channel
    // round trip for every field of every statement row during a rollback.
    final entries = await db.rawQuery(
      """
      SELECT j.*, t.rev AS current_rev, e.tid AS owner, e.event AS attached,
        EXISTS (SELECT 1 FROM journal x JOIN batches b ON b.id=x.batch
          WHERE b.undone=0 AND x.batch!=j.batch
          AND (x.event=j.event OR (x.tid=j.tid AND x.batch>j.batch))) AS referenced
      FROM journal j LEFT JOIN transactions t ON t.id=j.tid
      LEFT JOIN evidence e ON e.event=j.event
      WHERE j.batch=? AND j.revision>=0 ORDER BY j.rowid DESC
    """,
      [batch],
    );
    var kept = 0;
    final changes = db.batch();
    for (final row in entries) {
      final id = row['tid'];
      final event = row['event'];
      if (row['referenced'] == 1 ||
          row['attached'] == null ||
          row['owner'] != id ||
          (id != null && row['current_rev'] != row['revision'])) {
        kept++;
        continue;
      }
      if (id != null) {
        if (row['prior'] == null) {
          changes.delete('transactions', where: 'id=?', whereArgs: [id]);
        } else {
          final prior = Map<String, Object?>.from(
            jsonDecode(row['prior'] as String),
          );
          if (prior['id'] != id) {
            throw const FormatException('导入撤销记录无效');
          }
          changes.update('transactions', prior, where: 'id=?', whereArgs: [id]);
        }
      }
      changes.delete('evidence', where: 'event=?', whereArgs: [event]);
      changes.delete('signals', where: 'event=?', whereArgs: [event]);
    }
    await changes.commit(noResult: true);
    await db.update(
      'batches',
      {'undone': 1},
      where: 'id=?',
      whereArgs: [batch],
    );
    return kept;
  });
  Future<void> resolve(String event, int? target) => mutate((db) async {
    final e = (await db.query(
      'evidence',
      where: 'event=?',
      whereArgs: [event],
    )).single;
    final raw = Transaction.fromMap(jsonDecode(e['payload'] as String));
    final old = e['tid'];
    if (old != null) {
      await db.rawUpdate(
        'UPDATE transactions SET suspect=0,rev=rev+1 WHERE id=?',
        [old],
      );
      if (target == old) return;
      final rest = await db.query(
        'evidence',
        where: 'tid=? AND event!=?',
        whereArgs: [old, event],
      );
      if (rest.isEmpty) {
        if (target == null) return;
        await db.delete('transactions', where: 'id=?', whereArgs: [old]);
      } else {
        final representative = rest.firstWhere(
          (r) => r['batch'] != null,
          orElse: () => rest.first,
        );
        final remaining = Transaction.fromMap(
          jsonDecode(representative['payload'] as String),
        );
        final previous = (await db.query(
          'transactions',
          where: 'id=?',
          whereArgs: [old],
        )).single;
        final base = await _automatic(db, remaining);
        await db.update(
          'transactions',
          previous['learned'] == 1
              ? {'event_id': remaining.eventId, 'source': remaining.source}
              : (base.ledgerMap()..remove('id')),
          where: 'id=?',
          whereArgs: [old],
        );
      }
    }
    if (target == null) {
      target = await db.insert(
        'transactions',
        (await _automatic(db, raw)).ledgerMap()..remove('id'),
      );
    } else {
      if (await db.rawUpdate(
            'UPDATE transactions SET suspect=0,rev=rev+1 WHERE id=? AND deleted=0 AND amount_fen=? AND is_expense=?',
            [target, raw.fen, raw.isExpense ? 1 : 0],
          ) !=
          1) {
        throw StateError('关联已变化');
      }
    }
    if (old == null) {
      final row = (await db.query(
        'transactions',
        where: 'id=?',
        whereArgs: [target],
      )).single;
      if (row['learned'] == 0) {
        final enriched = await _automatic(db, raw, currentId: target);
        await db.update(
          'transactions',
          {
            if (row['merchant_name'] == '未知商户' || row['merchant_name'] == '')
              'merchant_name': raw.merchantName,
            if ((row['note'] as String?)?.isNotEmpty != true) 'note': raw.note,
            if (row['category'] == pending) ...{
              'category': enriched.category,
              'basis': enriched.basis,
            },
            'suspect': 0,
          },
          where: 'id=?',
          whereArgs: [target],
        );
      }
    }
    await db.update(
      'evidence',
      {'tid': target},
      where: 'event=?',
      whereArgs: [event],
    );
  });

  Future<List<RowData>> editMany(List<Transaction> items, {bool vote = true}) =>
      mutate((db) async {
        final saved = <RowData>[];
        for (final t in items) {
          saved.add(
            (await db.query(
              'transactions',
              where: 'id=?',
              whereArgs: [t.id],
            )).single,
          );
          await _edit(db, t, vote: vote);
        }
        return saved;
      });
  Future<int> undoMany(List<RowData> before) => mutate((db) async {
    int skipped = 0;
    for (final r in before) {
      final n = await db.update(
        'transactions',
        r,
        where: 'id=? AND rev=?',
        whereArgs: [r['id'], (r['rev'] as int) + 1],
      );
      if (n == 0) {
        skipped++;
        continue;
      }
      await _learn(db, r['merchant_name'] as String);
    }
    return skipped;
  });
}

class _Preview implements Exception {
  final ImportSummary summary;
  _Preview(this.summary);
}
