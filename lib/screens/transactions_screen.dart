import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../database/database_helper.dart';
import '../models/transaction.dart';
import '../services/ai_service.dart';
import '../services/classification_service.dart';
import '../widgets/material_ui.dart';
import 'data_refresh_mixin.dart';
import 'data_screen.dart';
import 'transaction_editor.dart';

final _clock = DateFormat('HH:mm');

class EntryLine extends StatelessWidget {
  const EntryLine(
    this.t, {
    super.key,
    required this.onTap,
    this.onIcon,
    this.onHold,
    this.checked = false,
    this.hint,
  });
  final Transaction t;
  final VoidCallback onTap;
  final VoidCallback? onIcon, onHold;
  final bool checked;
  final String? hint;
  @override
  Widget build(BuildContext context) {
    final label = t.merchantName.isEmpty ? t.category : t.merchantName;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onHold,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Semantics(
              label: '快速分类',
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onIcon ?? onTap,
                child: SizedBox.square(
                  dimension: 50,
                  child: Center(
                    child: checked
                        ? const Icon(Icons.check_circle)
                        : Sticker(t.category, size: 39),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: bold,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    '${sources[t.source] ?? t.source} · ${_clock.format(t.timestamp)} · ${t.category}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (t.suspect || hint != null)
                    Text(
                      t.suspect ? '暂计 · 核对来源' : '建议 · $hint',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                ],
              ),
            ),
            Flexible(
              flex: 2,
              child: Align(
                alignment: Alignment.centerRight,
                child: number('${t.isExpense ? "-" : "+"}${money(t.fen)}', 19),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({
    super.key,
    this.inbox = false,
    this.month,
    this.plan,
  });
  final bool inbox;
  final DateTime? month;
  final Plan? plan;
  @override
  State<TransactionsScreen> createState() => _Timeline();
}

class _Timeline extends State<TransactionsScreen>
    with DataRefreshMixin<TransactionsScreen> {
  late final db = context.read<DatabaseHelper>();
  late DateTime month = widget.month ?? DateTime.now();
  late int mode = widget.inbox ? 1 : 0;
  String query = '';
  bool filters = false, search = false;
  String? source, category;
  List<String> categories = [];
  List<Transaction> rows = [], waiting = [];
  List<Object> lines = [];
  Map<int, String> hints = {};
  final selected = <int>{}, skipped = <int>{};
  int spent = 0, income = 0, todo = 0;
  final scroll = ScrollController();
  final searchField = TextEditingController();
  Timer? debounce;
  void top() {
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  @override
  void dispose() {
    debounce?.cancel();
    searchField.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  Future<void> loadData() async {
    final version = ++loadVersion;
    final scope = widget.plan;
    final all = mode != 0 && scope == null;
    try {
      final data = all
          ? await db.inboxRows(source: source, category: category)
          : await db.getTransactions(
              startDate: DateTime(month.year, month.month),
              endDate: DateTime(month.year, month.month + 1),
              source: source,
              category: category,
            );
      final choices = await db.choices('category');
      final pendingCount = await db.inboxSize();
      final unresolved = all ? await db.links(null) : <RowData>[];
      final sample = mode == 1
          ? await db.getTransactions(limit: 500)
          : <Transaction>[];
      if (!mounted || version != loadVersion) return;
      final inbox = [
        for (final e in unresolved)
          Transaction.fromMap(jsonDecode(e['payload'] as String)),
      ];
      final visible = data.where((t) {
        if (scope != null &&
            (!t.isExpense ||
                scope.kind == 'category' && t.category != scope.name ||
                scope.kind == 'tag' && !t.tags.contains(scope.name))) {
          return false;
        }
        if (mode == 1 && !t.suspect && t.category != pending ||
            mode == 2 && !t.suspect) {
          return false;
        }
        return matches(t);
      }).toList();
      if (mode != 0) {
        visible.sort((a, b) {
          int rank(Transaction t) => skipped.contains(t.id)
              ? 2
              : t.suspect
              ? 0
              : 1;
          final diff = rank(a).compareTo(rank(b));
          return diff == 0 ? b.timestamp.compareTo(a.timestamp) : diff;
        });
      }
      final days = <String, List<Transaction>>{};
      int out = 0, inc = 0;
      for (final t in visible) {
        final day = t.timestamp.toIso8601String().substring(0, 10);
        final group = mode == 0
            ? day
            : skipped.contains(t.id)
            ? '稍后处理'
            : t.suspect
            ? '优先核对来源'
            : '待分类';
        (days[group] ??= []).add(t);
        if (t.isExpense) {
          out += t.fen;
        } else {
          inc += t.fen;
        }
      }
      final items = <Object>[];
      for (final entry in days.entries) {
        final sum = entry.value.fold<int>(
          0,
          (n, t) => n + (t.isExpense ? t.fen : 0),
        );
        final now = DateTime.now();
        final day = entry.key == now.toIso8601String().substring(0, 10)
            ? '今天'
            : entry.key ==
                  DateTime(
                    now.year,
                    now.month,
                    now.day - 1,
                  ).toIso8601String().substring(0, 10)
            ? '昨天'
            : entry.key;
        items.add((day, sum));
        items.addAll(entry.value);
      }
      final history = sample
          .where((e) => e.category != pending && !e.suspect)
          .take(300)
          .toList();
      final recommended = <int, String>{};
      if (mode == 1) {
        for (final t in visible.take(80)) {
          if (t.id == null || t.suspect || skipped.contains(t.id)) continue;
          final hint = suggest(t, history);
          if (hint != null && choices.contains(hint)) recommended[t.id!] = hint;
        }
      }
      setState(() {
        loadError = null;
        rows = visible;
        lines = items;
        spent = out;
        income = inc;
        categories = choices;
        if (category != null &&
            !choices.contains(category) &&
            category != pending) {
          category = null;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) loadData();
          });
        }
        hints = recommended;
        if (selected.isNotEmpty) {
          final ids = visible.map((t) => t.id).toSet();
          selected.removeWhere((id) => !ids.contains(id));
        }
        waiting = mode == 0
            ? []
            : inbox
                  .where(
                    (t) => matches(t) && (source == null || t.source == source),
                  )
                  .toList();
        todo = pendingCount.count;
      });
    } catch (_) {
      if (mounted && version == loadVersion) {
        setState(() => loadError = '数据加载失败，请重试');
      }
    }
  }

  bool matches(Transaction t) =>
      query.isEmpty ||
      [
        t.merchantName,
        t.note ?? '',
        t.category,
        ...t.tags,
        t.amount.toStringAsFixed(2),
      ].any((v) => v.toLowerCase().contains(query));
  void reload() {
    selected.clear();
    if (scroll.hasClients) scroll.jumpTo(0);
    loadData();
  }

  void toast(String text, [VoidCallback? undo]) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          action: undo == null
              ? null
              : SnackBarAction(label: '撤销', onPressed: undo),
        ),
      );
  }

  Future<void> change(List<Transaction> items, {bool vote = true}) async {
    if (items.isEmpty) return;
    try {
      final before = await db.editMany(items, vote: vote);
      if (!mounted) return;
      setState(() => selected.clear());
      toast('已更新 ${items.length} 笔', () async {
        final n = await db.undoMany(before);
        if (n > 0) toast('保留 $n 笔后续修改');
      });
    } catch (_) {
      toast('记录已变化，请刷新后重试');
    }
  }

  Future<void> choose(
    List<Transaction> items, {
    bool tag = false,
    bool remove = false,
  }) async {
    final names = tag ? await db.choices('tag') : categories;
    if (!mounted) return;
    if (names.isEmpty) {
      toast('请先在「我的」中新增标签');
      return;
    }
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (d) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              heading(
                '${tag
                    ? remove
                          ? "移除标签"
                          : "添加标签"
                    : "调整分类"} · ${items.length} 笔',
              ),
              Wrap(
                spacing: 8,
                children: [
                  for (final name in names)
                    ActionChip(
                      label: Text(name),
                      onPressed: () => Navigator.pop(d, name),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == null) return;
    await change([
      for (final t in items)
        tag
            ? t.copyWith(
                tags: remove
                    ? t.tags.where((e) => e != choice).toList()
                    : {...t.tags, choice}.toList(),
              )
            : t.copyWith(category: choice),
    ], vote: !tag);
  }

  Future<void> ask(List<Transaction> items) async {
    final ai = AiService();
    await ai.initialize();
    if (!mounted) return;
    if (!ai.hasKey(ai.selectedProvider)) {
      toast('请先在「我的」配置 AI 服务');
      return;
    }
    final jobs = {
      for (final t in items)
        if (!t.suspect &&
            t.category == pending &&
            safeMerchant(t.merchantName) != null)
          t: safeMerchant(t.merchantName)!,
    };
    if (jobs.isEmpty) {
      toast('没有适合发送的待分类商户');
      return;
    }
    final provider = ai.selectedProvider;
    if (!await confirm(
      context,
      '仅本次发送到 $provider？',
      '只发送以下商户名，不含金额、时间或备注。\n${jobs.values.toSet().join("、")}',
      yes: '仅允许本次',
    )) {
      return;
    }
    final changes = <Transaction>[];
    final cache = <String, String?>{};
    for (final e in jobs.entries) {
      if (!mounted || ai.selectedProvider != provider) return;
      if (!cache.containsKey(e.value)) {
        cache[e.value] = await ai.classify(e.value);
      }
      final result = cache[e.value];
      if (result != null && categories.contains(result)) {
        changes.add(e.key.copyWith(category: result, basis: 'AI 建议'));
      }
    }
    if (!mounted) return;
    if (changes.isEmpty) {
      toast('暂无可用建议，请手动确认');
      return;
    }
    if (await confirm(
      context,
      '应用 AI 建议？',
      changes.map((e) => '${e.merchantName} → ${e.category}').join('\n'),
    )) {
      await change(changes, vote: false);
    }
  }

  Future<void> remove(Transaction t) async {
    await db.deleteTransaction(t.id!);
    toast('已删除 1 笔', () => db.restoreDeleted(t.id!));
  }

  Future<void> reconcile(Transaction t) async {
    final links = t.id == null ? <RowData>[] : await db.links(t.id);
    final candidates = t.id == null ? await db.candidates(t) : <RowData>[];
    if (!mounted) return;
    if (t.id != null && links.length < 2) {
      final matches = await db.getTransactions(
        startDate: t.timestamp.subtract(const Duration(seconds: 12)),
        endDate: t.timestamp.add(const Duration(seconds: 13)),
      );
      candidates.addAll(
        matches
            .where(
              (e) =>
                  e.id != t.id &&
                  e.fen == t.fen &&
                  e.isExpense == t.isExpense &&
                  (e.source == 'bank') != (t.source == 'bank') &&
                  e.source != 'manual',
            )
            .map((e) => e.ledgerMap()),
      );
    }
    if (!mounted) return;
    final action = await showModalBottomSheet<int>(
      context: context,
      builder: (d) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(16),
          children: [
            heading('核对来源 · ${money(t.fen)}'),
            for (final r in links)
              proof(Transaction.fromMap(jsonDecode(r['payload'] as String))),
            if (links.isEmpty) proof(t),
            for (final row in candidates)
              ListTile(
                title: Text('关联到 ${row["merchant_name"]}'),
                subtitle: Text('${row["source"]} · ${row["timestamp"]}'),
                onTap: () => Navigator.pop(d, row['id']),
              ),
            if (t.id != null)
              FilledButton(
                onPressed: () => Navigator.pop(d, t.id),
                child: Text(links.length > 1 ? '确认是同一笔' : '保留为独立流水'),
              ),
            if (links.length > 1 || t.id == null)
              TextButton(
                onPressed: () => Navigator.pop(d, 0),
                child: Text(t.id == null ? '作为新流水入账' : '拆分成两笔'),
              ),
          ],
        ),
      ),
    );
    if (action == null) return;
    try {
      await db.resolve(
        links.isEmpty
            ? t.eventId!
            : links.firstWhere(
                    (r) => r['source'] == 'bank',
                    orElse: () => links.last,
                  )['event']
                  as String,
        action == 0 ? null : action,
      );
    } catch (_) {
      toast('来源已变化，请重新核对');
    }
  }

  Widget proof(Transaction t) => ListTile(
    title: Text('${sources[t.source]} · ${t.merchantName}'),
    subtitle: Text(DateFormat('yyyy-MM-dd HH:mm:ss').format(t.timestamp)),
  );
  void toggle(Transaction t) => setState(() {
    if (!selected.add(t.id!)) selected.remove(t.id);
  });
  Widget line(Object entry) {
    if (entry is (String, int)) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            Text(entry.$1, style: bold),
            Text('支出 ${money(entry.$2)}', style: bold),
          ],
        ),
      );
    }
    final t = entry as Transaction;
    void tap() {
      if (selected.isNotEmpty && !t.suspect) {
        toggle(t);
      } else if (t.suspect) {
        reconcile(t);
      } else if (mode == 1) {
        choose([t]);
      } else {
        openEditor(context, t);
      }
    }

    return Dismissible(
      key: ValueKey(t.id ?? t),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) async {
        await remove(t);
        return false;
      },
      background: const ColoredBox(
        color: pink,
        child: Align(
          alignment: Alignment.centerRight,
          child: Icon(Icons.delete_outline, color: Colors.white),
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: EntryLine(
                  t,
                  onTap: tap,
                  onIcon: selected.isNotEmpty || t.suspect
                      ? tap
                      : () => choose([t]),
                  onHold: t.suspect
                      ? () => openEditor(context, t)
                      : () => toggle(t),
                  checked: selected.contains(t.id),
                  hint: hints[t.id],
                ),
              ),
              if (mode == 1 && selected.isEmpty)
                IconButton(
                  tooltip: '稍后处理',
                  icon: const Icon(Icons.skip_next_outlined),
                  onPressed: () {
                    skipped.add(t.id!);
                    loadData();
                  },
                ),
            ],
          ),
          const Divider(),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final batch = selected.isEmpty
        ? <Transaction>[]
        : rows.where((t) => selected.contains(t.id)).toList();
    final active = selected.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: heading(
          active ? '已选 ${batch.length}' : widget.plan?.name ?? '账单',
        ),
        actions: active
            ? [
                IconButton(
                  tooltip: '退出多选',
                  onPressed: () => setState(() => selected.clear()),
                  icon: const Icon(Icons.close),
                ),
              ]
            : [
                IconButton(
                  tooltip: '搜索',
                  onPressed: () => setState(() {
                    top();
                    search = !search;
                    if (!search) {
                      query = '';
                      searchField.clear();
                      reload();
                    }
                  }),
                  icon: const Icon(Icons.search),
                ),
                IconButton(
                  tooltip: '筛选',
                  onPressed: () => setState(() {
                    top();
                    filters = !filters;
                  }),
                  icon: Icon(
                    source != null || category != null
                        ? Icons.filter_alt
                        : Icons.filter_alt_outlined,
                  ),
                ),
                IconButton(
                  tooltip: '导入账单',
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const DataScreen()),
                  ),
                  icon: const Icon(Icons.file_download_outlined),
                ),
              ],
      ),
      bottomNavigationBar: active
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        mode == 1 ? '点击分类 · 长按多选' : '长按多选 · 左滑删除',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    Tooltip(
                      message: '新增交易',
                      child: FilledButton.icon(
                        onPressed: () => openEditor(context),
                        icon: const Icon(Icons.add),
                        label: const Text('补记'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
      body: loadError != null
          ? errorView()
          : Column(
              children: [
                if (active)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        TextButton(
                          onPressed: () => setState(
                            () => selected.addAll(
                              rows.where((t) => !t.suspect).map((t) => t.id!),
                            ),
                          ),
                          child: const Text('全选'),
                        ),
                        TextButton(
                          onPressed: () => choose(batch),
                          child: const Text('分类'),
                        ),
                        TextButton(
                          onPressed: () => choose(batch, tag: true),
                          child: const Text('+ 标签'),
                        ),
                        TextButton(
                          onPressed: () =>
                              choose(batch, tag: true, remove: true),
                          child: const Text('− 标签'),
                        ),
                        TextButton(
                          onPressed: () => ask(batch),
                          child: const Text('AI 分类'),
                        ),
                        if (batch.length == 1)
                          TextButton(
                            onPressed: () => remove(batch.single),
                            child: const Text('删除'),
                          ),
                      ],
                    ),
                  ),
                Expanded(
                  child: ListView.builder(
                    controller: scroll,
                    scrollCacheExtent: const ScrollCacheExtent.pixels(580),
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    itemCount: 1 + waiting.length + lines.length,
                    itemBuilder: (ctx, i) {
                      if (i == 0) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (search)
                              TextField(
                                controller: searchField,
                                autofocus: true,
                                decoration: const InputDecoration(
                                  hintText: '搜索商户、金额、标签或备注',
                                ),
                                onChanged: (value) {
                                  query = value.trim().toLowerCase();
                                  debounce?.cancel();
                                  debounce = Timer(
                                    const Duration(milliseconds: 180),
                                    loadData,
                                  );
                                },
                              ),
                            if (filters)
                              Row(
                                children: [
                                  Expanded(
                                    child: DropdownButtonFormField<String>(
                                      isExpanded: true,
                                      initialValue: category ?? '',
                                      items: [
                                        for (final name in {
                                          '',
                                          ...categories,
                                          pending,
                                        })
                                          DropdownMenuItem(
                                            value: name,
                                            child: Text(
                                              name == '' ? '全部分类' : name,
                                            ),
                                          ),
                                      ],
                                      onChanged: (v) {
                                        category = v == '' ? null : v;
                                        reload();
                                      },
                                    ),
                                  ),
                                  Expanded(
                                    child: DropdownButtonFormField<String>(
                                      isExpanded: true,
                                      initialValue: source ?? '',
                                      items: [
                                        for (final s in {
                                          '': '全部来源',
                                          ...sources,
                                        }.entries)
                                          DropdownMenuItem(
                                            value: s.key,
                                            child: Text(s.value),
                                          ),
                                      ],
                                      onChanged: (v) {
                                        source = v == '' ? null : v;
                                        reload();
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            if (mode == 0 || widget.plan != null)
                              Center(
                                child: monthBar(month, (m) {
                                  month = m;
                                  reload();
                                }),
                              )
                            else
                              const Text('跨月待办 · 含以前未处理的流水'),
                            Wrap(
                              alignment: WrapAlignment.spaceAround,
                              children: [
                                Text('支出 ${money(spent)}', style: bold),
                                Text('收入 ${money(income)}', style: bold),
                              ],
                            ),
                            const SizedBox(height: 12),
                            if (widget.plan == null)
                              SegmentedButton<int>(
                                showSelectedIcon: false,
                                segments: [
                                  const ButtonSegment(
                                    value: 0,
                                    label: Text('全部'),
                                  ),
                                  ButtonSegment(
                                    value: 1,
                                    label: Text(
                                      '待确认${todo == 0 ? "" : " $todo"}',
                                    ),
                                  ),
                                  const ButtonSegment(
                                    value: 2,
                                    label: Text('疑似重复'),
                                  ),
                                ],
                                selected: {mode},
                                onSelectionChanged: (v) {
                                  mode = v.first;
                                  reload();
                                },
                              ),
                            if (hints.isNotEmpty)
                              TextButton(
                                onPressed: () async {
                                  final list = rows
                                      .where((t) => hints.containsKey(t.id))
                                      .toList();
                                  if (await confirm(
                                    context,
                                    '接受 ${list.length} 项本地建议？',
                                    list
                                        .map(
                                          (t) =>
                                              '${t.merchantName} → ${hints[t.id]}',
                                        )
                                        .join('\n'),
                                  )) {
                                    await change([
                                      for (final t in list)
                                        t.copyWith(category: hints[t.id]),
                                    ]);
                                  }
                                },
                                child: Text('批量接受建议 · ${hints.length}'),
                              ),
                            if (rows.isEmpty && waiting.isEmpty)
                              const Padding(
                                padding: EdgeInsets.only(top: 65),
                                child: Center(child: Text('暂无交易记录')),
                              ),
                          ],
                        );
                      }
                      if (i <= waiting.length) {
                        final t = waiting[i - 1];
                        return ListTile(
                          title: Text('导入待核对 · ${t.merchantName}'),
                          subtitle: Text('${money(t.fen)} · 尚未计入'),
                          onTap: () => reconcile(t),
                        );
                      }
                      return line(lines[i - waiting.length - 1]);
                    },
                  ),
                ),
              ],
            ),
    );
  }
}
