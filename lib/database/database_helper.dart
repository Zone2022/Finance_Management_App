import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart' hide Transaction;
import 'package:path/path.dart';
import '../models/transaction.dart';
import '../models/category.dart';
import '../models/merchant_rule.dart';

part 'ledger.dart';
part 'plans.dart';
part 'archive.dart';

typedef CategoryBudget = ({String category, int spentFen, int? limitFen});

class DatabaseHelper {
  static final DatabaseHelper _instance = DatabaseHelper._();
  factory DatabaseHelper() => _instance;
  DatabaseHelper._() : _factory = null, _path = null;
  DatabaseHelper.forTesting(this._factory, this._path);
  final DatabaseFactory? _factory;
  final String? _path;

  Database? _database;
  Future<Database>? _opening;
  final _changes = StreamController<void>.broadcast();
  Stream<void> get changes => _changes.stream;

  Future<Database> get database async {
    if (_database != null) return _database!;
    try {
      _database = await (_opening ??= _initDatabase());
      return _database!;
    } finally {
      _opening = null;
    }
  }

  Future<Database> _initDatabase() async {
    final factory = _factory ?? databaseFactory;
    final dbPath = _path == null ? await factory.getDatabasesPath() : '';
    final path = join(dbPath, 'finance.db');

    return await factory.openDatabase(
      _path ?? path,
      options: OpenDatabaseOptions(
        version: 5,
        onCreate: _onCreate,
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            await db.execute(
              'ALTER TABLE transactions ADD COLUMN event_id TEXT',
            );
            await db.execute(
              'CREATE UNIQUE INDEX idx_transactions_event ON transactions(event_id)',
            );
          }
          if (oldVersion < 3) {
            await db.execute(
              'ALTER TABLE transactions ADD COLUMN amount_fen INTEGER',
            );
            await db.execute(
              'UPDATE transactions SET amount_fen = CAST(ROUND(amount * 100) AS INTEGER)',
            );
          }
          if (oldVersion < 4) await _createBudgets(db);
          if (oldVersion < 5) await _upgradeLedger(db, legacy: true);
        },
      ),
    );
  }

  Future<void> close() async {
    final db = _database ?? await _opening;
    await db?.close();
    _database = null;
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE transactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        amount REAL NOT NULL,
        amount_fen INTEGER NOT NULL,
        merchant_name TEXT NOT NULL,
        category TEXT NOT NULL,
        source TEXT NOT NULL,
        timestamp TEXT NOT NULL,
        note TEXT,
        event_id TEXT,
        is_expense INTEGER NOT NULL DEFAULT 1
      )
    ''');

    await db.execute('''
      CREATE TABLE categories (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        icon TEXT NOT NULL,
        color_value INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE merchant_rules (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        keyword TEXT NOT NULL,
        category TEXT NOT NULL
      )
    ''');

    await db.execute(
      'CREATE UNIQUE INDEX idx_transactions_event ON transactions(event_id)',
    );
    await db.execute(
      'CREATE INDEX idx_transactions_timestamp ON transactions(timestamp)',
    );
    await db.execute(
      'CREATE INDEX idx_transactions_category ON transactions(category)',
    );
    await db.execute(
      'CREATE INDEX idx_merchant_rules_keyword ON merchant_rules(keyword)',
    );

    await _insertDefaults(db);
    await _createBudgets(db);
    await _upgradeLedger(db, legacy: false);
  }

  Future<void> _createBudgets(Database db) => db.execute('''
    CREATE TABLE monthly_budgets (
      month TEXT NOT NULL,
      category TEXT NOT NULL,
      limit_fen INTEGER NOT NULL CHECK (limit_fen >= 0),
      PRIMARY KEY (month, category)
    )
  ''');

  String _monthKey(DateTime month) =>
      DateTime(month.year, month.month).toIso8601String().substring(0, 7);

  Future<List<CategoryBudget>> getMonthlyBudgets(DateTime month) async {
    return (await plans(month, 'category'))
        .map((p) => (category: p.name, spentFen: p.used, limitFen: p.limit))
        .toList();
  }

  Future<void> setMonthlyBudget(
    DateTime month,
    String category,
    int? limitFen,
  ) => setPlan(month, 'category', category, limitFen, reset: limitFen == null);

  Future<void> _insertDefaults(Database db) async {
    for (final cat in Category.defaults) {
      await db.insert('categories', cat.toMap());
    }

    for (final rule in _builtins) {
      await db.insert('merchant_rules', rule);
    }
  }

  static const _builtins = [
    {'keyword': '美团', 'category': '餐饮'},
    {'keyword': '饿了么', 'category': '餐饮'},
    {'keyword': '大众点评', 'category': '餐饮'},
    {'keyword': '肯德基', 'category': '餐饮'},
    {'keyword': '麦当劳', 'category': '餐饮'},
    {'keyword': '星巴克', 'category': '餐饮'},
    {'keyword': '瑞幸', 'category': '餐饮'},
    {'keyword': '奈雪', 'category': '餐饮'},
    {'keyword': '喜茶', 'category': '餐饮'},
    {'keyword': '滴滴', 'category': '交通'},
    {'keyword': '高德', 'category': '交通'},
    {'keyword': '铁路', 'category': '交通'},
    {'keyword': '航空', 'category': '交通'},
    {'keyword': '地铁', 'category': '交通'},
    {'keyword': '公交', 'category': '交通'},
    {'keyword': '加油', 'category': '交通'},
    {'keyword': '充电', 'category': '交通'},
    {'keyword': '淘宝', 'category': '购物'},
    {'keyword': '京东', 'category': '购物'},
    {'keyword': '拼多多', 'category': '购物'},
    {'keyword': '天猫', 'category': '购物'},
    {'keyword': '唯品会', 'category': '购物'},
    {'keyword': '得物', 'category': '购物'},
    {'keyword': '水电', 'category': '居住'},
    {'keyword': '房租', 'category': '居住'},
    {'keyword': '物业', 'category': '居住'},
    {'keyword': '燃气', 'category': '居住'},
    {'keyword': '暖气', 'category': '居住'},
    {'keyword': '腾讯视频', 'category': '娱乐'},
    {'keyword': '爱奇艺', 'category': '娱乐'},
    {'keyword': '网易云', 'category': '娱乐'},
    {'keyword': 'QQ音乐', 'category': '娱乐'},
    {'keyword': '电影院', 'category': '娱乐'},
    {'keyword': 'B站', 'category': '娱乐'},
    {'keyword': '哔哩哔哩', 'category': '娱乐'},
    {'keyword': '游戏', 'category': '娱乐'},
    {'keyword': '医院', 'category': '医疗'},
    {'keyword': '药店', 'category': '医疗'},
    {'keyword': '诊所', 'category': '医疗'},
    {'keyword': '挂号', 'category': '医疗'},
    {'keyword': '课程', 'category': '教育'},
    {'keyword': '培训', 'category': '教育'},
    {'keyword': '书本', 'category': '教育'},
    {'keyword': '学费', 'category': '教育'},
    {'keyword': '话费', 'category': '通讯'},
    {'keyword': '流量', 'category': '通讯'},
    {'keyword': '宽带', 'category': '通讯'},
  ];

  Future<void> savePlan(
    DateTime date,
    String kind,
    String name,
    int? limit, {
    bool recurring = false,
    bool reset = false,
  }) => setPlan(date, kind, name, limit, recurring: recurring, reset: reset);
  Future<List<Plan>> budgetView(DateTime date, String kind) =>
      plans(date, kind);
  Future<List<String>> choices(String kind) => names(kind);
  Future<List<RowData>> links(int? id) => evidence(id);
  Future<({int count, int amount})> inboxSize() async {
    final result = (await (await database).rawQuery(
      """SELECT COUNT(*)+(SELECT COUNT(*) FROM evidence WHERE tid IS NULL) AS n,
 COALESCE(SUM(CASE WHEN category=? AND is_expense=1 THEN amount_fen ELSE 0 END),0) AS amount
 FROM transactions WHERE deleted=0 AND (category=? OR suspect=1)""",
      [pending, pending],
    )).single;
    return (count: result['n'] as int, amount: result['amount'] as int);
  }
  // ─── Transaction CRUD ───

  Future<int> insertTransaction(Transaction t) async {
    if (!t.amount.isFinite ||
        t.amount < 0.01 ||
        t.amount > 9999999999.99 ||
        ((t.amount * 100) - (t.amount * 100).round()).abs() > 0.00001) {
      throw ArgumentError.value(t.amount, 'amount', '必须为有效金额，最多两位小数');
    }
    return mutate((db) async {
      if (t.eventId != null) {
        final old = await db.query(
          'evidence',
          where: 'event=?',
          whereArgs: [t.eventId],
        );
        if (old.isNotEmpty) return old.first['tid'] as int? ?? 0;
      }
      final manual = t.source == 'manual' && t.category != pending;
      final id = await db.insert('transactions', {
        ...t.ledgerMap(),
        if (manual) 'learned': 1,
      });
      if (manual) await _learn(db, t.merchantName);
      await _attach(db, t, id, null);
      return id;
    });
  }

  // Inbox queries stay independent of the selected month. Bound the local
  // recommendation sample instead of loading the entire ledger per keystroke.
  Future<List<Transaction>> inboxRows({
    String? category,
    String? source,
  }) async {
    final db = await database;
    final rows = await db.query(
      'transactions',
      where:
          'deleted=0 AND (suspect=1 OR category=?) ${source == null ? "" : "AND source=?"} ${category == null ? "" : "AND category=?"}',
      whereArgs: [
        pending,
        if (source != null) source,
        if (category != null) category,
      ],
      orderBy: 'timestamp DESC,id DESC',
    );
    return rows.map(Transaction.fromMap).toList();
  }

  Future<List<Transaction>> getTransactions({
    DateTime? startDate,
    DateTime? endDate,
    String? category,
    String? source,
    int? limit,
    int? offset,
  }) async {
    final db = await database;
    final conditions = <String>['deleted=0'];
    final args = <dynamic>[];

    if (startDate != null) {
      conditions.add('timestamp >= ?');
      args.add(startDate.toIso8601String());
    }
    if (endDate != null) {
      conditions.add('timestamp < ?');
      args.add(endDate.toIso8601String());
    }
    if (category != null) {
      conditions.add('category = ?');
      args.add(category);
    }
    if (source != null) {
      conditions.add('source = ?');
      args.add(source);
    }

    final maps = await db.query(
      'transactions',
      where: conditions.join(' AND '),
      whereArgs: args,
      orderBy: 'timestamp DESC,id DESC',
      limit: limit,
      offset: offset,
    );

    return maps.map((m) => Transaction.fromMap(m)).toList();
  }

  Future<int> updateTransaction(Transaction t) async {
    if (t.id == null ||
        !t.amount.isFinite ||
        t.amount < 0.01 ||
        t.amount > 9999999999.99 ||
        ((t.amount * 100) - (t.amount * 100).round()).abs() > 0.00001) {
      throw ArgumentError('更新需要有效 ID 和有限正金额');
    }
    return mutate((db) => _edit(db, t));
  }

  Future<int> _deleted(int id, int flag) => mutate((db) async {
    final n = await db.rawUpdate(
      'UPDATE transactions SET deleted=?,rev=rev+1 WHERE id=? AND deleted!=?',
      [flag, id, flag],
    );
    if (n > 0) {
      await _learn(
        db,
        (await db.query(
              'transactions',
              where: 'id=?',
              whereArgs: [id],
            )).single['merchant_name']
            as String,
      );
    }
    return n;
  });
  Future<int> deleteTransaction(int id) => _deleted(id, 1);
  Future<void> restoreDeleted(int id) => _deleted(id, 0);

  // ─── Category CRUD ───

  Future<List<Category>> getCategories() async {
    final db = await database;
    final maps = await db.query(
      'categories',
      where: 'archived=0',
      orderBy: 'name',
    );
    return maps.map((m) => Category.fromMap(m)).toList();
  }

  // ─── Aggregation ───

  Future<double> getTotalExpense({
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final db = await database;
    final conditions = <String>['deleted=0 AND is_expense = 1'];
    final args = <dynamic>[];

    if (startDate != null) {
      conditions.add('timestamp >= ?');
      args.add(startDate.toIso8601String());
    }
    if (endDate != null) {
      conditions.add('timestamp < ?');
      args.add(endDate.toIso8601String());
    }

    final result = await db.rawQuery(
      'SELECT COALESCE(SUM(amount_fen), 0) / 100.0 as total FROM transactions WHERE ${conditions.join(' AND ')}',
      args,
    );
    return (result.first['total'] as num).toDouble();
  }

  Future<Map<String, double>> getExpenseByCategory({
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final db = await database;
    final conditions = <String>['deleted=0 AND is_expense = 1'];
    final args = <dynamic>[];

    if (startDate != null) {
      conditions.add('timestamp >= ?');
      args.add(startDate.toIso8601String());
    }
    if (endDate != null) {
      conditions.add('timestamp < ?');
      args.add(endDate.toIso8601String());
    }

    final result = await db.rawQuery(
      'SELECT category, SUM(amount_fen) / 100.0 as total FROM transactions WHERE ${conditions.join(' AND ')} GROUP BY category',
      args,
    );

    return {
      for (final row in result)
        row['category'] as String: (row['total'] as num).toDouble(),
    };
  }

  Future<List<Map<String, dynamic>>> getMonthlyExpense(int year) async {
    final db = await database;
    return await db.rawQuery(
      '''
      SELECT substr(timestamp, 1, 7) as month,
             SUM(amount_fen) / 100.0 as total
      FROM transactions
      WHERE deleted=0 AND is_expense = 1 AND substr(timestamp, 1, 4) = ?
      GROUP BY month ORDER BY month
    ''',
      [year.toString()],
    );
  }

  Future<double> getDailyAverage({
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final db = await database;
    final conditions = <String>['deleted=0 AND is_expense = 1'];
    final args = <dynamic>[];

    if (startDate != null) {
      conditions.add('timestamp >= ?');
      args.add(startDate.toIso8601String());
    }
    if (endDate != null) {
      conditions.add('timestamp < ?');
      args.add(endDate.toIso8601String());
    }

    final result = await db.rawQuery(
      'SELECT COUNT(DISTINCT substr(timestamp, 1, 10)) as days, COALESCE(SUM(amount_fen), 0) / 100.0 as total FROM transactions WHERE ${conditions.join(' AND ')}',
      args,
    );

    final days = startDate != null && endDate != null
        ? DateTime.utc(endDate.year, endDate.month, endDate.day)
              .difference(
                DateTime.utc(startDate.year, startDate.month, startDate.day),
              )
              .inDays
        : (result.first['days'] as int?) ?? 0;
    final total = (result.first['total'] as num).toDouble();
    return days > 0 ? total / days : 0.0;
  }

  // ─── Merchant Rules ───

  /// Return all rules in the same precedence order used for classification.
  Future<List<MerchantRule>> getMerchantRules() async {
    final db = await database;
    final rows = await db.query(
      'merchant_rules',
      orderBy: 'priority DESC,length(keyword) DESC, id DESC',
    );
    return rows.map(MerchantRule.fromMap).toList();
  }

  Future<int> updateMerchantRule(
    int id,
    String keyword,
    String category,
  ) async {
    final normalized = keyword.trim();
    if (normalized.isEmpty ||
        !(await getCategories()).any((item) => item.name == category)) {
      throw ArgumentError('请输入关键词并选择有效分类');
    }
    final db = await database;
    return db.update(
      'merchant_rules',
      {'keyword': normalized, 'category': category, 'priority': 3},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> deleteMerchantRule(int id) async {
    return mutate((db) async {
      final rules = await db.query(
        'merchant_rules',
        where: 'id=? AND priority=2',
        whereArgs: [id],
      );
      if (rules.isNotEmpty) {
        await db.insert('preferences', {
          'name': 'blocked:${rules.first["keyword"]}',
          'value': '1',
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      return db.delete('merchant_rules', where: 'id=?', whereArgs: [id]);
    });
  }

  Future<void> createMerchantRule(String keyword, String category) async {
    final normalized = keyword.trim();
    if (normalized.isEmpty ||
        !(await getCategories()).any((item) => item.name == category)) {
      throw ArgumentError('请输入关键词并选择有效分类');
    }
    await addMerchantRule(normalized, category);
  }

  Future<String?> matchCategory(String merchantName) async {
    final db = await database;
    return (await _classify(db, merchantName)).$1;
  }

  Future<void> addMerchantRule(String keyword, String category) async {
    final db = await database;
    await db.insert('merchant_rules', {
      'keyword': keyword,
      'category': category,
    });
  }
}
