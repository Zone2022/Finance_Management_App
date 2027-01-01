import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Transaction;
import 'package:flutter_finance/database/database_helper.dart';
import 'package:flutter_finance/models/transaction.dart';
import 'package:flutter_finance/services/statement.dart';
import 'package:flutter_finance/services/classification_service.dart';
import 'package:flutter_finance/screens/transaction_editor.dart';

void main() {
  sqfliteFfiInit();
  late DatabaseHelper db;
  setUp(
    () => db = DatabaseHelper.forTesting(
      databaseFactoryFfi,
      inMemoryDatabasePath,
    ),
  );
  tearDown(() => db.close());
  final time = DateTime(2024, 2, 29, 23, 59, 57);
  Transaction tx(
    String event, {
    String source = 'wechat',
    String name = '未知商户',
    int delta = 0,
    double amount = 28,
  }) => Transaction(
    amount: amount,
    merchantName: name,
    category: pending,
    source: source,
    timestamp: time.add(Duration(seconds: delta)),
    eventId: event,
  );
  test('AC01 v4 upgrade keeps exact values after two restarts', () async {
    final folder = await Directory.systemTemp.createTemp('finance-v4');
    final path = '${folder.path}/v4.db';
    final source = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 4,
        onCreate: (d, _) async {
          await d.execute(
            'CREATE TABLE transactions (id INTEGER PRIMARY KEY AUTOINCREMENT, amount REAL,amount_fen INTEGER,merchant_name TEXT,category TEXT,source TEXT,timestamp TEXT,note TEXT,event_id TEXT UNIQUE,is_expense INTEGER)',
          );
          await d.execute(
            'CREATE TABLE categories(id INTEGER PRIMARY KEY,name TEXT,icon TEXT,color_value INTEGER)',
          );
          await d.execute(
            'CREATE TABLE merchant_rules(id INTEGER PRIMARY KEY,keyword TEXT,category TEXT)',
          );
          await d.execute(
            'CREATE TABLE monthly_budgets(month TEXT,category TEXT,limit_fen INTEGER)',
          );
          await d.insert(
            'transactions',
            tx('existing', amount: 42.01).copyWith(category: '交通').toMap(),
          );
          await d.insert(
            'transactions',
            tx(
              'income',
              amount: 500,
            ).copyWith(category: '工资', isExpense: false).toMap(),
          );
          await d.insert('monthly_budgets', {
            'month': '2024-02',
            'category': '交通',
            'limit_fen': 9999,
          });
          await d.insert('merchant_rules', {
            'keyword': '旧规则',
            'category': '交通',
          });
        },
      ),
    );
    await source.close();
    final target = DatabaseHelper.forTesting(databaseFactoryFfi, path);
    try {
      for (int i = 0; i < 2; i++) {
        await target.capture(tx('existing', amount: 42.01));
        await target.capture(tx('queue', amount: 9.99));
        expect((await target.getTransactions()).length, 3);
        expect(await target.getTotalExpense(), 52);
        expect((await target.plans(time, 'category')).first.limit, 9999);
        expect(
          (await target.plans(DateTime(2024, 3), 'category')).first.limit,
          isNull,
        );
        expect(await target.matchCategory('旧规则'), '交通');
        await target.close();
      }
    } finally {
      await target.close();
      await folder.delete(recursive: true);
    }
  });
  test(
    'AC02/03 replay, split across midnight, repeated event and soft delete',
    () async {
      await db.capture(tx('bank', source: 'bank', delta: 6));
      await db.capture(tx('wx'));
      await db.capture(tx('wx'));
      expect(await db.getTotalExpense(), 28);
      expect(await db.inboxSize(), (count: 1, amount: 2800));
      final original = (await db.getTransactions()).single;
      expect(original.suspect, true);
      await db.resolve('wx', null);
      await db.capture(tx('bank', source: 'bank', delta: 6));
      expect(await db.getTotalExpense(), 56);
      final id = (await db.getTransactions()).first.id!;
      await db.deleteTransaction(id);
      await db.capture(tx('bank', source: 'bank', delta: 6));
      expect(await db.getTotalExpense(), 28);
      await db.restoreDeleted(id);
      expect(await db.getTotalExpense(), 56);
    },
  );
  test(
    'AC03 wallet statement enriches only the correct side of a split',
    () async {
      await db.capture(tx('b', source: 'bank', delta: 4));
      await db.capture(tx('w'));
      await db.resolve('b', null);
      final summary = await db.importRows([tx('statement', name: '麦当劳')], 0);
      expect(summary.linked, 1);
      expect(
        (await db.getTransactions())
            .firstWhere((e) => e.source == 'wechat')
            .category,
        '餐饮',
      );
      expect(await db.getTotalExpense(), 56);
      expect((await db.links(null)), isEmpty);
    },
  );
  test(
    'multiple sources for a single purchase do not count as separate tag votes',
    () async {
      await db.capture(tx('w', name: '街角咖啡'));
      await db.capture(tx('b', source: 'bank', name: '街角咖啡'));
      await db.importRows([tx('i', name: '街角咖啡')], 0);
      expect(await db.names('tag'), isEmpty);
      expect(await db.getTotalExpense(), 28);
    },
  );
  test('stale batch selection must not overwrite later edits', () async {
    await db.capture(tx('w'));
    final original = (await db.getTransactions()).single;
    await db.updateTransaction(original.copyWith(note: '最新备注'));
    await expectLater(
      db.editMany([original.copyWith(category: '餐饮')]),
      throwsStateError,
    );
    expect((await db.getTransactions()).single.note, '最新备注');
  });
  test(
    'AC04 transactional preview, duplicate, ambiguity, rollback preserving edits',
    () async {
      await db.capture(tx('a'));
      await db.capture(tx('b', amount: 15));
      await db.capture(tx('c', amount: 15, delta: 1));
      final input = [
        tx('order1', name: '麦当劳'),
        tx('order2', amount: 20),
        tx('order3', amount: 15),
      ];
      final preview = await db.importRows(input, 1, preview: true);
      expect(preview, (
        added: 1,
        linked: 1,
        waiting: 1,
        skipped: 1,
        repeated: 0,
      ));
      expect(await db.history(), isEmpty);
      expect(await db.getTotalExpense(), 58);
      expect(await db.importRows(input, 1), preview);
      expect((await db.importRows(input, 1)).repeated, 3);
      expect((await db.links(null)).length, 1);
      expect(await db.getTotalExpense(), 78);
      final item = (await db.getTransactions()).singleWhere(
        (t) => t.amount == 20,
      );
      await db.updateTransaction(item.copyWith(note: '保留'));
      final batch = (await db.history()).single['id'] as int;
      expect(await db.undoBatch(batch), 1);
      expect(await db.undoBatch(batch), 0);
      expect((await db.links(null)), isEmpty);
      expect(
        (await db.getTransactions()).where((t) => t.merchantName == '麦当劳'),
        isEmpty,
      );
      expect((await db.getTransactions()).any((t) => t.note == '保留'), true);
    },
  );
  test(
    'overlapping statement preserves later references, failed transaction rolls back',
    () async {
      await db.importRows([tx('x'), tx('y', amount: 14)], 0);
      await db.importRows([tx('y', amount: 14), tx('z', amount: 17)], 0);
      expect(await db.undoBatch(1), 1);
      expect(await db.getTotalExpense(), 31);
      await expectLater(
        db.importRows([
          tx('new', amount: 22),
          Transaction(
            amount: 22,
            merchantName: '',
            category: pending,
            source: 'wechat',
            timestamp: time,
          ),
        ], 0),
        throwsA(anything),
      );
      expect(await db.getTotalExpense(), 31);
    },
  );
  test(
    'AC05/06/10 independent plans, recurring, override, suspension, merge and deletion',
    () async {
      for (final label in ['外卖', '咖啡']) {
        await db.changeName('tag', label);
      }
      final id = await db.insertTransaction(
        tx('a', amount: 25).copyWith(category: '餐饮', tags: ['外卖', '咖啡', '咖啡']),
      );
      for (final spec in [
        ('total', '总预算'),
        ('category', '餐饮'),
        ('tag', '外卖'),
        ('tag', '咖啡'),
      ]) {
        await db.setPlan(
          DateTime(2023, 12),
          spec.$1,
          spec.$2,
          2501,
          recurring: true,
        );
        final p = (await db.plans(
          time,
          spec.$1,
        )).firstWhere((p) => p.name == spec.$2);
        expect(p.used, 2500);
        expect(p.limit, 2501);
      }
      expect(dailyAvailable(131, time), 131);
      await db.setPlan(time, 'total', '总预算', 0);
      expect((await db.plans(time, 'total')).single.limit, 0);
      await db.setPlan(time, 'total', '总预算', null);
      expect((await db.plans(time, 'total')).single.limit, isNull);
      expect((await db.plans(DateTime(2024, 3), 'total')).single.limit, 2501);
      await db.changeName('category', '餐饮', to: '用餐');
      expect((await db.plans(time, 'category')).first.used, 2500);
      await expectLater(
        db.changeName('tag', '外卖', to: '咖啡', merge: true),
        throwsStateError,
      );
      await db.deleteTransaction(id);
      expect((await db.plans(time, 'tag')).first.used, 0);
    },
  );
  test(
    'AC07 independent manual confirmations, undo, rule precedence and privacy',
    () async {
      for (int i = 0; i < 3; i++) {
        await db.capture(tx('a$i', name: '胡同咖啡', delta: i));
      }
      expect(await db.names('tag'), contains('咖啡'));
      final list = await db.getTransactions();
      final before = await db.editMany([
        for (final t in list) t.copyWith(category: '娱乐'),
      ]);
      expect(await db.matchCategory('胡同咖啡'), '娱乐');
      await db.createMerchantRule('胡同', '餐饮');
      expect(await db.matchCategory('胡同咖啡'), '餐饮');
      await db.undoMany(before);
      expect(
        (await db.getMerchantRules()).where((r) => r.keyword == '胡同咖啡'),
        isEmpty,
      );
      expect(await db.matchCategory('京东'), isNull);
      expect(safeMerchant('用户13800001111'), isNull);
      expect(safeMerchant('未知商户'), isNull);
    },
  );
  test('AC04 xlsx serial dates', () {
    final sheet =
        '<worksheet><sheetData><row>${['交易时间', '交易分类', '交易对方', '商品说明', '收/支', '金额', '交易状态', '交易订单号'].map((v) => "<c><v>$v</v></c>").join()}</row><row>${['45292.5', '消费', '地铁', '车票', '支出', '2.01', '交易成功', 'abc'].map((v) => "<c><v>$v</v></c>").join()}</row></sheetData></worksheet>';
    final bytes = utf8.encode(sheet);
    final zip = ZipEncoder().encode(
      Archive()
        ..addFile(ArchiveFile('xl/worksheets/sheet1.xml', bytes.length, bytes)),
    )!;
    final parsed =
        unpack((bytes: Uint8List.fromList(zip), password: null)) as Statement;
    expect(parsed.rows.single.fen, 201);
    expect(parsed.rows.single.timestamp.hour, 12);
    expect(parsed.platform, 'alipay');
  });
  test(
    'AC04 encrypted ZIP prompts for password and rejects incorrect password',
    () {
      final csv = utf8.encode(
        '交易时间,交易类型,交易对方,商品,收/支,金额(元),当前状态,交易单号\n2026-12-31 01:00:00,消费,店铺,茶,支出,¥0.01,支付成功,a',
      );
      final zip = Uint8List.fromList(
        ZipEncoder(
          password: 'sample-pass',
        ).encode(Archive()..addFile(ArchiveFile('bill.csv', csv.length, csv)))!,
      );
      expect(unpack((bytes: zip, password: null)), 'password');
      expect(
        () => unpack((bytes: zip, password: 'bad-password')),
        throwsA(anything),
      );
      expect(unpack((bytes: zip, password: 'sample-pass')), csv);
    },
  );
  test(
    'AC13 concurrent capture cancels restore and keeps both transactions',
    () async {
      await db.capture(tx('existing'));
      final before = await db.snapshot();
      await db.capture(tx('new-event', amount: 1.01));
      await expectLater(
        db.restore(before, preview: false, expected: before),
        throwsFormatException,
      );
      expect(await db.getTotalExpense(), 29.01);
    },
  );
  test(
    'AC07 deleting a learned rule survives subsequent confirmations',
    () async {
      for (int i = 0; i < 4; i++) {
        await db.insertTransaction(
          tx('t$i', name: '老巷书屋', source: 'manual').copyWith(category: '教育'),
        );
        if (i == 2) {
          final rule = (await db.getMerchantRules()).singleWhere(
            (r) => r.keyword == '老巷书屋',
          );
          expect(rule.priority, 2);
          await db.deleteMerchantRule(rule.id);
        }
      }
      expect(await db.matchCategory('老巷书屋'), isNull);
    },
  );
  test('AC02 prior month pending expenses remain in the inbox', () async {
    await db.capture(tx('old'));
    await db.capture(tx('known', name: '麦当劳'));
    final pendingItems = await db.inboxRows(source: 'wechat');
    expect(pendingItems.single.eventId, 'old');
    await db.editMany([pendingItems.single.copyWith(category: '购物')]);
    expect(await db.inboxRows(), isEmpty);
    expect(await db.getTotalExpense(), 56);
  });
  test('AC13 archive dry-run, corrupt input and complete round trip', () async {
    await db.importRows([tx('id')], 0);
    final dump = await db.snapshot();
    await db.capture(tx('new', amount: 2));
    expect(await db.restore(dump), 1);
    expect(await db.getTotalExpense(), 30);
    await expectLater(
      db.restore(dump.replaceFirst('wechat', 'oops'), preview: false),
      throwsFormatException,
    );
    expect(await db.getTotalExpense(), 30);
    await db.restore(dump, preview: false);
    expect(await db.getTotalExpense(), 28);
    await db.undoBatch(1);
    expect(await db.getTotalExpense(), 0);
  });
  test(
    'two CSV dialects, quotes, duplicate id, refunds and invalid directions',
    () {
      const wx =
          '交易时间,交易类型,交易对方,商品,收/支,金额(元),当前状态,交易单号\n2026-12-31 01:00:00,消费,"店,铺",茶,支出,¥0.01,支付成功,a';
      expect(parseCsv(wx).rows.single.fen, 1);
      expect(parseCsv(wx.replaceFirst('12-31', '02-30')).invalid, [2]);
      expect(
        parseCsv(wx.replaceFirst('12-31', '2-3')).rows.single.timestamp,
        DateTime(2026, 2, 3, 1),
      );
      expect(parseCsv(wx.replaceFirst('¥0.01', '"1,00"')).invalid, [2]);
      expect(parseCsv(wx).rows.single.merchantName, '店,铺');
      final ali = wx
          .replaceAll('当前状态', '交易状态')
          .replaceAll('交易单号', '交易订单号')
          .replaceAll('支付成功', '交易成功');
      expect(parseCsv(ali).platform, 'alipay');
      expect(parseCsv(ali.replaceFirst('支出', '未知')).invalid, [2]);
      expect(parseCsv(ali.replaceFirst('交易成功', '部分退款')).rows, isEmpty);
      expect(() => parseCsv('坏文件'), throwsFormatException);
      final csv = utf8.encode(wx);
      final zip = ZipEncoder().encode(
        Archive()..addFile(ArchiveFile('bill.csv', csv.length, csv)),
      )!;
      expect(
        parseCsv(
          utf8.decode(
            unpack((bytes: Uint8List.fromList(zip), password: null))
                as Uint8List,
          ),
        ).rows.single.fen,
        1,
      );
      expect(calculate('25.02-0.03+1'), 2599);
      expect(calculate('1-2'), isNull);
    },
  );
}
