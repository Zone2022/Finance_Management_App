import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:xml/xml.dart';
import '../models/transaction.dart';

typedef Statement = ({
  String platform,
  List<Transaction> rows,
  int skipped,
  List<int> invalid,
});
typedef FileInput = ({Uint8List bytes, String? password});

/// ZIP entries stay in memory; no archive path is written to the filesystem.
Object unpack(FileInput input) {
  var data = input.bytes;
  for (int depth = 0; depth < 2; depth++) {
    if (data.length < 4 || data[0] != 80 || data[1] != 75) return data;
    if (data.length > 7 && data[6] & 1 != 0 && input.password == null) {
      return 'password';
    }
    final archive = ZipDecoder().decodeBytes(data, password: input.password);
    if (archive.length > 300 ||
        archive.fold<int>(0, (s, f) => s + f.size) > 32 * 1024 * 1024) {
      throw const FormatException('解压内容过大，请按月导出');
    }
    Uint8List read(ArchiveFile f) {
      final bytes = Uint8List.fromList(f.content as List<int>);
      if (f.crc32 != 0 && getCrc32(bytes) != f.crc32) {
        throw const FormatException('文件损坏或密码错误');
      }
      return bytes;
    }

    final sheet = archive.findFile('xl/worksheets/sheet1.xml');
    if (sheet != null) {
      final strings = archive.findFile('xl/sharedStrings.xml');
      XmlDocument xml(ArchiveFile file) =>
          XmlDocument.parse(utf8.decode(read(file)));
      final pool = strings == null
          ? <String>[]
          : xml(strings).findAllElements('si').map((s) => s.innerText).toList();
      final rows = <List<String>>[];
      for (final row in xml(sheet).findAllElements('row')) {
        final values = <String>[];
        for (final cell in row.findElements('c')) {
          final ref = cell.getAttribute('r') ?? '';
          int column = 0;
          for (final letter in ref.codeUnits.takeWhile(
            (n) => n >= 65 && n <= 90,
          )) {
            column = 26 * column + letter - 64;
          }
          if (column > 100) break;
          while (values.length < column - 1) {
            values.add('');
          }
          final v = cell.getElement('v')?.innerText ?? cell.innerText;
          values.add(cell.getAttribute('t') == 's' ? pool[int.parse(v)] : v);
        }
        rows.add(values);
      }
      return parseTable(rows);
    }
    final files = archive.files
        .where(
          (f) =>
              RegExp(
                r'\.(csv|xlsx|txt)$',
                caseSensitive: false,
              ).hasMatch(f.name) &&
              !f.name.startsWith('__MACOSX'),
        )
        .toList();
    if (files.length != 1) throw const FormatException('请一次导入一份 CSV 或 XLSX');
    data = read(files.single);
  }
  throw const FormatException('请先解压嵌套文件');
}

Statement parseCsv(String text) {
  final lines = <List<String>>[];
  var row = <String>[];
  var buffer = StringBuffer();
  bool quoted = false;
  text = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final sep =
      text.split('\n').any((s) => s.contains('交易时间\t') && !s.contains(','))
      ? '\t'
      : ',';
  for (int i = 0; i < text.length; i++) {
    final c = text[i];
    if (c == '"') {
      if (quoted && i + 1 < text.length && text[i + 1] == '"') {
        buffer.write('"');
        i++;
      } else {
        quoted = !quoted;
      }
    } else if (!quoted && (c == sep || c == '\n')) {
      row.add(buffer.toString());
      buffer.clear();
      if (c == '\n') {
        lines.add(row);
        row = [];
      }
    } else {
      buffer.write(c);
    }
  }
  if (quoted) throw const FormatException('CSV 引号未闭合');
  lines.add([...row, buffer.toString()]);
  return parseTable(lines);
}

DateTime? _statementTime(String raw) {
  final serial = double.tryParse(raw);
  if (serial != null && serial > 30000 && serial < 90000) {
    final v = DateTime.utc(
      1899,
      12,
      30,
    ).add(Duration(seconds: (serial * 86400).round()));
    return DateTime(v.year, v.month, v.day, v.hour, v.minute, v.second);
  }
  final match = RegExp(
    r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})[ T](\d{1,2}):(\d{2})(?::(\d{2}))?(?:\.(\d{1,3}))?$',
  ).firstMatch(raw);
  if (match == null) return null;
  int n(int i) => int.parse(match[i] ?? '0');
  final date = DateTime(
    n(1),
    n(2),
    n(3),
    n(4),
    n(5),
    n(6),
    int.parse((match[7] ?? '').padRight(3, '0')),
  );
  if (date.year != n(1) ||
      date.month != n(2) ||
      date.day != n(3) ||
      date.hour != n(4) ||
      date.minute != n(5) ||
      date.second != n(6)) {
    return null;
  }
  return date;
}

Statement parseTable(List<List<String>> table) {
  final at = table.indexWhere(
    (r) => r.any((v) => v.contains('交易时间')) && r.any((v) => v.contains('收/支')),
  );
  if (at < 0) throw const FormatException('未找到微信或支付宝交易表头');
  final head = table[at]
      .map((s) => s.replaceAll(RegExp(r'[\s﻿]'), ''))
      .toList();
  int key(List<String> names, {bool optional = false}) {
    final k = head.indexWhere(names.contains);
    if (k < 0 && !optional) throw FormatException('缺少字段 · ${names.first}');
    return k;
  }

  final wx = head.contains('交易单号') || head.contains('当前状态');
  final platform = wx ? 'wechat' : 'alipay';
  final time = key(['交易时间']),
      amount = key(['金额(元)', '金额（元）', '金额']),
      dir = key(['收/支', '收/支/不计收支']),
      merchant = key(['交易对方']),
      state = key(wx ? ['当前状态', '交易状态'] : ['交易状态']),
      order = key(wx ? ['交易单号'] : ['交易订单号', '交易号'], optional: true),
      item = key(['商品', '商品说明', '商品名称'], optional: true),
      type = key(['交易类型', '交易分类'], optional: true);
  final rows = <Transaction>[];
  final errors = <int>[];
  final seen = <String, int>{};
  int skipped = 0;
  for (int i = at + 1; i < table.length; i++) {
    final r = table[i];
    String field(int n) => n < 0 || n >= r.length ? '' : r[n].trim();
    if (r.every((v) => v.trim().isEmpty)) continue;
    final status = field(state);
    final description = field(item);
    if (RegExp(
          '退款|转账|红包|提现|充值|理财|还款|撤销|失败|关闭|取消|不计收支',
        ).hasMatch(status + field(type) + description) ||
        ['/', '不计收支', '不计收/支', '中性交易'].contains(field(dir))) {
      skipped++;
      continue;
    }
    if (!['支出', '收入'].contains(field(dir)) ||
        ![
          '交易成功',
          '支付成功',
          '已转账',
          '已收钱',
          '收款成功',
          '已支付',
          '已存入零钱',
        ].contains(status)) {
      errors.add(i + 1);
      continue;
    }
    final date = _statementTime(field(time));
    final valueText = field(amount).replaceFirst(RegExp(r'^[￥¥]\s*'), '');
    if (valueText.contains(',') &&
        !RegExp(r'^\d{1,3}(,\d{3})+(\.\d{1,2})?$').hasMatch(valueText)) {
      errors.add(i + 1);
      continue;
    }
    final raw = valueText.replaceAll(',', '');
    if (date == null ||
        date.year < 2000 ||
        date.year > 2100 ||
        !RegExp(r'^\d{1,10}(\.\d{1,2})?$').hasMatch(raw) ||
        double.parse(raw) <= 0) {
      errors.add(i + 1);
      continue;
    }
    final value = double.parse(raw);
    final name = field(merchant);
    final expense = field(dir) == '支出';
    final id = field(order);
    final fallback = jsonEncode([
      date.toIso8601String(),
      name,
      expense,
      value,
      description,
    ]);
    final serialNumber = seen.update(fallback, (n) => n + 1, ifAbsent: () => 1);
    final identity = id.isEmpty || id == '/'
        ? '$fallback#$serialNumber'
        : 'id:$id';
    rows.add(
      Transaction(
        amount: value,
        merchantName: name.isEmpty || name == '/' ? '未知商户' : name,
        category: pending,
        source: platform,
        timestamp: date,
        isExpense: expense,
        note: description == '/' ? null : description,
        eventId: '$platform:${sha256.convert(utf8.encode(identity))}',
      ),
    );
  }
  return (platform: platform, rows: rows, skipped: skipped, invalid: errors);
}
