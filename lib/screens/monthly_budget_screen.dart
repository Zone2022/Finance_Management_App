import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../database/database_helper.dart';
import '../widgets/material_ui.dart';
import 'data_refresh_mixin.dart';
import 'transactions_screen.dart';

Future<void> adjust(BuildContext context, Plan p, DateTime date) async {
  final db = context.read<DatabaseHelper>();
  String amount = p.limit == null ? '' : (p.limit! / 100).toStringAsFixed(2);
  bool recurring = false;
  String? error;
  final action = await showDialog<String>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, update) => AlertDialog(
        scrollable: true,
        title: Text('${date.month} 月 · ${p.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton(
              onPressed: () => Navigator.pop(d, 'view'),
              child: Text('查看相关支出  ${money(p.used)}  ›'),
            ),
            TextFormField(
              initialValue: amount,
              onChanged: (v) => amount = v.trim(),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(labelText: '额度（元）', errorText: error),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: recurring,
              onChanged: (v) => update(() => recurring = v),
              title: const Text('从本月起长期生效'),
              subtitle: Text(p.override ? '已有单月设置，优先于长期额度' : '关闭时仅影响本月'),
            ),
            if (p.override)
              TextButton(
                onPressed: () => Navigator.pop(d, 'reset'),
                child: const Text('恢复长期设置'),
              ),
            if (p.limit != null)
              TextButton(
                onPressed: () => Navigator.pop(d, 'stop'),
                child: Text(recurring ? '停止长期额度' : '移除额度'),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (!RegExp(r'^\d{1,10}(\.\d{1,2})?$').hasMatch(amount)) {
                update(() => error = '请输入非负金额，最多两位小数');
                return;
              }
              Navigator.pop(d, 'save');
            },
            child: const Text('保存'),
          ),
        ],
      ),
    ),
  );
  if (!context.mounted || action == null) return;
  if (action == 'view') {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TransactionsScreen(month: date, plan: p),
      ),
    );
    return;
  }
  try {
    await db.savePlan(
      date,
      p.kind,
      p.name,
      action == 'save' ? (double.parse(amount) * 100).round() : null,
      recurring: action != 'reset' && recurring,
      reset: action == 'reset',
    );
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('额度更新失败')));
    }
  }
}

class MonthlyBudgetScreen extends StatefulWidget {
  const MonthlyBudgetScreen({super.key});
  @override
  State<MonthlyBudgetScreen> createState() => _BudgetState();
}

class _BudgetState extends State<MonthlyBudgetScreen>
    with DataRefreshMixin<MonthlyBudgetScreen> {
  DateTime month = DateTime.now();
  String kind = 'category';
  Plan? total;
  List<Plan> items = [];
  @override
  Future<void> loadData() async {
    final v = ++loadVersion;
    final db = context.read<DatabaseHelper>();
    try {
      final top = (await db.budgetView(month, 'total')).single;
      final data = await db.budgetView(month, kind);
      if (mounted && v == loadVersion) {
        setState(() {
          total = top;
          items = data;
          loadError = null;
        });
      }
    } catch (_) {
      if (mounted && v == loadVersion) setState(() => loadError = '预算读取失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    final top = total;
    final left = (top?.limit ?? 0) - (top?.used ?? 0);
    return Scaffold(
      appBar: AppBar(
        title: heading('月度预算'),
        actions: [
          SizedBox(
            width: 185,
            child: monthBar(month, (m) {
              month = m;
              loadData();
            }),
          ),
        ],
      ),
      body: loadError != null
          ? errorView()
          : top == null
          ? const Center(child: CircularProgressIndicator())
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 60),
              itemCount: items.length + 1,
              itemBuilder: (context, index) {
                if (index > 0) {
                  final p = items[index - 1];
                  return Column(
                    children: [
                      PlanLine(p, () => adjust(context, p, month)),
                      const Divider(),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InkWell(
                      onTap: () => adjust(context, top, month),
                      child: Paper(
                        feature: true,
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Text(
                                  top.limit == null
                                      ? '当月支出'
                                      : left < 0
                                      ? '超支金额'
                                      : '当月剩余',
                                  style: bold,
                                ),
                                const Spacer(),
                                const Icon(Icons.edit_outlined, size: 20),
                              ],
                            ),
                            const SizedBox(height: 8),
                            number(
                              money(top.limit == null ? top.used : left.abs()),
                              44,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              top.limit == null
                                  ? '设置总预算  ›'
                                  : '总预算 ${money(top.limit!)}  ·  已用 ${money(top.used)}',
                              style: bold,
                            ),
                            if (top.limit != null) ...[
                              const SizedBox(height: 12),
                              LinearProgressIndicator(
                                value: top.limit == 0
                                    ? (top.used > 0 ? 1 : 0)
                                    : (top.used / top.limit!).clamp(0, 1),
                                color: left < 0 ? pink : teal,
                                minHeight: 12,
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 'category', label: Text('分类预算')),
                        ButtonSegment(value: 'tag', label: Text('标签预算')),
                      ],
                      selected: {kind},
                      onSelectionChanged: (v) {
                        kind = v.first;
                        loadData();
                      },
                    ),
                    const SizedBox(height: 12),
                    Text(
                      kind == 'tag'
                          ? '标签可重叠，金额不相加。可在「我的」添加标签。'
                          : '待分类支出仅计入总额。点击项目查看流水或调整额度。',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                );
              },
            ),
    );
  }
}
