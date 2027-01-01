import 'dart:convert';
import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../database/database_helper.dart';
import '../services/statement.dart';
import '../services/ai_service.dart';
import '../services/notification_handler.dart';
import '../widgets/material_ui.dart';
import 'data_refresh_mixin.dart';

Future<bool> confirm(
  BuildContext context,
  String title,
  String body, {
  String yes = '确认',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: Text(yes),
          ),
        ],
      ),
    ) ??
    false;
Future<String?> prompt(
  BuildContext context,
  String title, {
  bool secret = false,
  String value = '',
  String? hint,
}) async {
  final field = TextEditingController(text: value);
  final route = DialogRoute<String>(
    context: context,
    builder: (d) => AlertDialog(
      scrollable: true,
      title: Text(title),
      content: TextField(
        controller: field,
        autofocus: true,
        obscureText: secret,
        enableSuggestions: !secret,
        autocorrect: !secret,
        decoration: InputDecoration(helperText: hint, helperMaxLines: 4),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('取消')),
        FilledButton(
          onPressed: () => Navigator.pop(d, field.text.trim()),
          child: const Text('确定'),
        ),
      ],
    ),
  );
  final text = await Navigator.push(context, route);
  await route.completed;
  field.dispose();
  return text;
}

class DataScreen extends StatefulWidget {
  const DataScreen({super.key, this.shared = false});
  final bool shared;
  @override
  State<DataScreen> createState() => _DataScreenState();
}

class _DataScreenState extends State<DataScreen>
    with DataRefreshMixin<DataScreen> {
  static const channel = MethodChannel('com.finance/notifications');
  List<RowData> batches = [];
  bool busy = false;
  String result = '';
  late final db = context.read<DatabaseHelper>();
  @override
  void initState() {
    super.initState();
    if (widget.shared) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        if (await confirm(context, '打开分享的账单？', '在本机读取文件并预览，确认后才写入账本。') &&
            mounted) {
          await run(() => chooseFile(true));
        } else {
          await channel.invokeMethod('discard');
        }
      });
    }
  }

  @override
  Future<void> loadData() async {
    final rows = await db.history();
    if (mounted) setState(() => batches = rows);
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      result = '';
    });
    try {
      await task();
    } on PlatformException catch (e) {
      result = e.message ?? '读写失败，请检查密码与存储空间';
    } on FormatException catch (e) {
      result = e.message;
    } catch (_) {
      result = '操作失败，请检查文件格式、大小、密码或存储空间。';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> chooseFile(bool share) async {
    final bytes = await channel.invokeMethod<Uint8List>(
      share ? 'receive' : 'pick',
    );
    if (bytes == null || !mounted) return;
    Object value = await compute(unpack, (bytes: bytes, password: null));
    if (value == 'password') {
      if (!mounted) return;
      final pass = await prompt(
        context,
        '输入账单解压密码',
        secret: true,
        hint: '仅本次解压使用',
      );
      if (pass == null) return;
      value = await compute(unpack, (bytes: bytes, password: pass));
    }
    final Statement statement;
    if (value is Uint8List) {
      String csv;
      try {
        csv = utf8.decode(value);
      } on FormatException {
        csv = (await channel.invokeMethod<String>('gb', value))!;
      }
      statement = await compute(parseCsv, csv);
    } else {
      statement = value as Statement;
    }
    final rows = statement.rows;
    final invalid = statement.invalid;
    final skipped = statement.skipped;
    final detail =
        '共 ${rows.length + skipped + invalid.length} 行 · 失败 ${invalid.length} 行${invalid.isEmpty ? "" : "（行号 ${invalid.take(5).join("、")}）"}';
    if (rows.isEmpty) {
      result = '$detail，未找到可导入的有效收支。已跳过 $skipped 行特殊交易。';
      return;
    }
    final preview = await db.importRows(rows, skipped, preview: true);
    final dates = rows.map((e) => e.timestamp).toList()..sort();
    final fmt = DateFormat('yyyy-MM-dd');
    if (!mounted ||
        !await confirm(
          context,
          '${sources[statement.platform]}账单',
          '${fmt.format(dates.first)} 至 ${fmt.format(dates.last)}\n$detail\n${summaryText(preview)}\n\n退款、失败与特殊资金流不入账。歧义行在「待确认」中核对。',
          yes: '确认导入',
        )) {
      return;
    }
    final summary = await db.importRows(rows, skipped, failed: invalid.length);
    result = '$detail\n${summaryText(summary)}';
  }

  Future<void> backup(bool restore) async {
    final bytes = restore
        ? await channel.invokeMethod<Uint8List>('pick')
        : null;
    if (!mounted || restore && bytes == null) return;
    final pass = await prompt(
      context,
      restore ? '输入备份密码' : '设置备份密码',
      secret: true,
      hint: '至少 8 位。无法找回密码，文件不含 API Key。',
    );
    if (pass == null) return;
    if (pass.length < 8) {
      result = '密码至少需要 8 位';
      return;
    }
    if (!restore) {
      if (!mounted || pass != await prompt(context, '再次输入密码', secret: true)) {
        result = '两次密码不一致，未保存';
        return;
      }
      await AiService().initialize();
      await (await db.database).insert('preferences', {
        'name': 'provider',
        'value': AiService().selectedProvider,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      final data = utf8.encode(await db.snapshot());
      final encrypted = await channel.invokeMethod<Uint8List>('encrypt', {
        'password': pass,
        'data': data,
      });
      if (await channel.invokeMethod<bool>('save', encrypted) == true) {
        result = '已保存加密备份';
      }
      return;
    }
    final decoded = await channel.invokeMethod<Uint8List>('decrypt', {
      'password': pass,
      'data': bytes,
    });
    final data = utf8.decode(decoded!);
    final count = await db.restore(data);
    final before = await db.snapshot();
    final current = (await db.getTransactions()).length;
    if (!mounted ||
        !await confirm(
          context,
          '替换本机账本？',
          '现有 $current 笔将由备份的 $count 笔替换，包括分类、规则、标签、预算及导入记录。本机密钥与未导入通知保留。请先另存当前备份。',
          yes: '替换并恢复',
        )) {
      return;
    }
    if (await db.snapshot() != before) {
      result = '预览期间账本发生变化，请重新预览';
      return;
    }
    await db.restore(data, preview: false, expected: before);
    result = '已恢复 $count 笔，建议检查通知权限和 AI 配置。';
    try {
      final prefs = await (await db.database).query(
        'preferences',
        where: "name='provider'",
      );
      if (prefs.isNotEmpty) {
        await AiService().selectProvider(prefs.first['value'] as String);
      }
      await NotificationHandler().addLog('手动恢复账本完成');
    } catch (_) {
      result += ' 请重新选择 AI 服务。';
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('账单导入与备份')),
    body: ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Paper(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              heading('官方账单'),
              const SizedBox(height: 12),
              const Text(
                '从微信或支付宝导出交易明细，选择 CSV、XLSX 或单文件 ZIP（最大 16 MB）。文件仅在本机处理。',
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: busy ? null : () => run(() => chooseFile(false)),
                icon: const Icon(Icons.file_open_outlined),
                label: const Text('选择账单文件'),
              ),
              Wrap(
                alignment: WrapAlignment.spaceAround,
                children: [
                  TextButton(
                    onPressed: busy ? null : () => run(() => backup(false)),
                    child: const Text('加密备份'),
                  ),
                  TextButton(
                    onPressed: busy ? null : () => run(() => backup(true)),
                    child: const Text('从备份恢复'),
                  ),
                ],
              ),
              if (busy) const LinearProgressIndicator(),
              if (result.isNotEmpty) Text(result, style: bold),
            ],
          ),
        ),
        const SizedBox(height: 24),
        heading('导入记录'),
        const SizedBox(height: 8),
        const Text('90 天内可整批撤销。后续修改或被其他批次引用的记录会保留。'),
        for (final row in batches)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              DateFormat('yyyy-MM-dd HH:mm').format(
                DateTime.fromMillisecondsSinceEpoch(row['created'] as int),
              ),
            ),
            subtitle: Text(row['summary'] as String),
            trailing: row['undone'] == 1
                ? const Text('已撤销')
                : DateTime.now()
                          .difference(
                            DateTime.fromMillisecondsSinceEpoch(
                              row['created'] as int,
                            ),
                          )
                          .inDays >=
                      90
                ? const Text('已过期')
                : TextButton(
                    onPressed: busy
                        ? null
                        : () => run(() async {
                            if (!await confirm(
                              context,
                              '撤销本批导入？',
                              row['summary'] as String,
                            )) {
                              return;
                            }
                            final kept = await db.undoBatch(row['id'] as int);
                            result = '本批已撤销，保留 $kept 项冲突。';
                          }),
                    child: const Text('整批撤销'),
                  ),
          ),
      ],
    ),
  );
}

class NamesScreen extends StatefulWidget {
  const NamesScreen({super.key});
  @override
  State<NamesScreen> createState() => _Names();
}

class _Names extends State<NamesScreen> with DataRefreshMixin<NamesScreen> {
  String kind = 'category';
  List<String> active = [], archived = [];
  late final db = context.read<DatabaseHelper>();
  @override
  Future<void> loadData() async {
    final v = ++loadVersion;
    final a = await db.names(kind), b = await db.names(kind, archived: true);
    if (mounted && v == loadVersion) {
      setState(() {
        active = a;
        archived = b;
      });
    }
  }

  Future<void> apply(String action, [String? name]) async {
    try {
      if (action == '归档' || action == '启用') {
        await db.changeName(kind, name!, archive: action == '归档');
        return;
      }
      if (action == '合并') {
        final to = await showModalBottomSheet<String>(
          context: context,
          builder: (d) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final a in active)
                  if (a != name)
                    ListTile(
                      title: Text('合并至 $a'),
                      onTap: () => Navigator.pop(d, a),
                    ),
              ],
            ),
          ),
        );
        if (to != null &&
            mounted &&
            await confirm(context, '合并 $name 到 $to？', '历史流水和额度会迁移。这项操作无法撤销。')) {
          await db.changeName(kind, name!, to: to, merge: true);
        }
        return;
      }
      final value = await prompt(context, action, value: name ?? '');
      if (value != null) {
        await db.changeName(
          kind,
          name ?? value,
          to: name == null ? null : value,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e is StateError ? e.message : '名称无效或已存在，请换一个名称'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('分类与标签'),
      actions: [
        TextButton(onPressed: () => apply('新增'), child: const Text('新增')),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'category', label: Text('分类')),
            ButtonSegment(value: 'tag', label: Text('标签')),
          ],
          selected: {kind},
          onSelectionChanged: (s) {
            kind = s.first;
            loadData();
          },
        ),
        const SizedBox(height: 12),
        const Text('归档后不再用于新账单，已有记录与额度保留。'),
        for (final item in [...active, ...archived])
          ListTile(
            leading: Sticker(kind == 'tag' ? '#$item' : item),
            title: Text(item),
            subtitle: archived.contains(item) ? const Text('已归档') : null,
            trailing: PopupMenuButton<String>(
              onSelected: (action) => apply(action, item),
              itemBuilder: (_) => [
                for (final action in [
                  '重命名',
                  if (active.length > 1 || archived.contains(item)) '合并',
                  if (archived.contains(item))
                    '启用'
                  else if (kind == 'tag' || active.length > 1)
                    '归档',
                ])
                  PopupMenuItem(value: action, child: Text(action)),
              ],
            ),
          ),
      ],
    ),
  );
}
