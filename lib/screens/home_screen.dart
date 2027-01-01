import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../database/database_helper.dart';
import '../models/transaction.dart';
import '../services/notification_handler.dart';
import '../widgets/material_ui.dart';
import 'data_refresh_mixin.dart';
import 'runtime_logs_screen.dart';
import 'transaction_editor.dart';
import 'transactions_screen.dart';
import 'monthly_budget_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.onViewTransactions,
    required this.onBudget,
  });
  final VoidCallback onViewTransactions, onBudget;
  @override
  State<HomeScreen> createState() => _HomeState();
}

class _HomeState extends State<HomeScreen> with DataRefreshMixin<HomeScreen> {
  Timer? midnight;
  @override
  void dispose() {
    midnight?.cancel();
    super.dispose();
  }

  int today = 0, month = 0, count = 0, unassigned = 0;
  int? left;
  List<Plan> focus = [];
  List<Transaction> recent = [];
  @override
  Future<void> loadData() async {
    final v = ++loadVersion;
    final db = context.read<DatabaseHelper>();
    final now = DateTime.now(), start = DateUtils.dateOnly(now);
    final end = DateTime(now.year, now.month, now.day + 1);
    midnight?.cancel();
    midnight = Timer(end.difference(now), loadData);
    try {
      final total = (await db.budgetView(now, 'total')).single;
      final plans = [
        ...await db.budgetView(now, 'category'),
        ...await db.budgetView(now, 'tag'),
      ]..sort(priority);
      final todo = await db.inboxSize();
      final data = await db.getTransactions(
        startDate: start,
        endDate: end,
        limit: 5,
      );
      final sum = await db.getTotalExpense(startDate: start, endDate: end);
      if (!mounted || v != loadVersion) return;
      setState(() {
        loadError = null;
        today = (sum * 100).round();
        month = total.used;
        left = total.limit == null ? null : total.limit! - month;
        focus = plans.where((p) => p.limit != null).take(3).toList();
        recent = data;
        count = todo.count;
        unassigned = todo.amount;
      });
    } catch (_) {
      if (mounted && v == loadVersion) setState(() => loadError = '账本加载失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loadError != null) return errorView();
    final now = DateTime.now();
    final c = Theme.of(context).colorScheme;
    return RefreshIndicator(
      onRefresh: loadData,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(19, 14, 19, 40),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          Row(
            children: [
              const Sticker('钱包', size: 40),
              const SizedBox(width: 10),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(child: heading('Miko Finance')),
                ),
              ),
              Align(
                child: ValueListenableBuilder(
                  valueListenable: NotificationHandler().health,
                  builder: (ctx, s, _) {
                    final ok = s['connected'] == true;
                    return TextButton.icon(
                      onPressed: () async {
                        await NotificationHandler().refresh();
                        if (!ctx.mounted) return;
                        final status = NotificationHandler().health.value;
                        String stamp(String key) =>
                            ((status[key] ?? 0) as int) > 0
                            ? DateFormat('MM-dd HH:mm').format(
                                DateTime.fromMillisecondsSinceEpoch(
                                  status[key],
                                ),
                              )
                            : '暂无';
                        await showDialog<void>(
                          context: ctx,
                          builder: (d) => AlertDialog(
                            title: const Text('自动记账'),
                            content: Text(
                              '仅识别微信、支付宝和建设银行的支付通知。断开期间可能漏记，请用官方账单核对。\n\n最近在线  ${stamp("last")}\n发现异常  ${stamp("gap")}\n恢复连接  ${stamp("recovered")}',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () {
                                  Navigator.pop(d);
                                  Navigator.push(
                                    ctx,
                                    MaterialPageRoute(
                                      builder: (_) => const RuntimeLogsScreen(),
                                    ),
                                  );
                                },
                                child: const Text('运行日志'),
                              ),
                              TextButton(
                                onPressed: () {
                                  Navigator.pop(d);
                                  NotificationHandler().openSettings();
                                },
                                child: const Text('权限设置'),
                              ),
                              FilledButton(
                                onPressed: () {
                                  Navigator.pop(d);
                                  NotificationHandler().refresh();
                                },
                                child: const Text('重新检查'),
                              ),
                            ],
                          ),
                        );
                      },
                      icon: Icon(
                        Icons.circle,
                        size: 11,
                        color: ok ? teal : pink,
                      ),
                      label: Text(
                        ok
                            ? '监听正常'
                            : s.isEmpty
                            ? '检查监听'
                            : s['authorized'] == true
                            ? '恢复中'
                            : '未授权',
                        style: TextStyle(
                          color: c.onSurface,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Paper(
            feature: true,
            padding: const EdgeInsets.fromLTRB(20, 19, 20, 17),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  '今日支出',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 5),
                number(money(today), 54),
                const SizedBox(height: 14),
                const Divider(),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('本月支出'),
                          number(money(month), 22),
                        ],
                      ),
                    ),
                    const SizedBox(width: 15),
                    Expanded(
                      child: InkWell(
                        onTap: widget.onBudget,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(left != null && left! < 0 ? '预算超支' : '预算剩余'),
                            number(
                              left == null ? '设置总预算 ›' : money(left!.abs()),
                              left == null ? 18 : 22,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                if (left != null && left! > 0) ...[
                  const SizedBox(height: 12),
                  Center(
                    child: Chip(
                      visualDensity: VisualDensity.compact,
                      side: BorderSide.none,
                      backgroundColor: c.brightness == Brightness.dark
                          ? const Color(0xff773a66)
                          : const Color(0xffffcfe6),
                      label: Text(
                        '建议每日可用  ${money(dailyAvailable(left!, now))}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (count > 0)
            Card(
              color: c.brightness == Brightness.light
                  ? const Color(0xffffe1ef)
                  : const Color(0xff6b3150),
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 12),
              child: ListTile(
                leading: const Icon(Icons.fact_check_outlined),
                title: Text('$count 笔待确认', style: bold),
                subtitle: Text('未分配 ${money(unassigned)}'),
                trailing: const Text('去处理 ›', style: bold),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const TransactionsScreen(inbox: true),
                  ),
                ),
              ),
            ),
          Row(
            children: [
              heading('重点预算'),
              const Spacer(),
              TextButton(
                onPressed: widget.onBudget,
                child: const Text('全部  ›'),
              ),
            ],
          ),
          if (focus.isEmpty)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Sticker('购物'),
              title: const Text('给常用分类设个额度'),
              subtitle: const Text('设置后在这里查看剩余金额'),
              trailing: const Icon(Icons.chevron_right),
              onTap: widget.onBudget,
            ),
          for (final p in focus) ...[
            PlanLine(p, () => adjust(context, p, now)),
            const Divider(),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: heading('今日流水'),
                ),
              ),
              TextButton(
                onPressed: widget.onViewTransactions,
                child: const Text('查看全部流水'),
              ),
            ],
          ),
          if (recent.isEmpty)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('今天还没有流水'),
              trailing: FilledButton.tonalIcon(
                onPressed: () => openEditor(context),
                icon: const Icon(Icons.add),
                label: const Text('补记'),
              ),
            ),
          for (final t in recent)
            EntryLine(t, onTap: () => openEditor(context, t)),
        ],
      ),
    );
  }
}
