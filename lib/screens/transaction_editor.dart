import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../database/database_helper.dart';
import '../models/transaction.dart';
import '../widgets/material_ui.dart';

Future<void> openEditor(BuildContext context, [Transaction? t]) =>
    Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => TransactionEditor(transaction: t)),
    );

int? calculate(String expression) {
  if (!RegExp(
    r'^\d{1,10}(\.\d{1,2})?([+-]\d{1,10}(\.\d{1,2})?)*$',
  ).hasMatch(expression)) {
    return null;
  }
  int cents = 0;
  for (final token in RegExp(r'[+-]?\d+(?:\.\d+)?').allMatches(expression)) {
    cents += (double.parse(token[0]!) * 100).round();
  }
  return cents > 0 && cents <= 999999999999 ? cents : null;
}

class TransactionEditor extends StatefulWidget {
  const TransactionEditor({super.key, this.transaction});
  final Transaction? transaction;
  @override
  State<TransactionEditor> createState() => _Editor();
}

class _Editor extends State<TransactionEditor> {
  late final t = widget.transaction;
  late final amount = TextEditingController(text: t?.amount.toStringAsFixed(2));
  late final merchant = TextEditingController(text: t?.merchantName);
  late final note = TextEditingController(text: t?.note);
  late String category = t?.category ?? pending, source = t?.source ?? 'manual';
  late bool expense = t?.isExpense ?? true;
  late DateTime time = t?.timestamp ?? DateTime.now();
  late Set<String> tags = {...?t?.tags};
  List<String> categories = [], labels = [];
  List<Transaction> proof = [];
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final db = context.read<DatabaseHelper>();
    final names = await db.choices('category');
    final all = await db.choices('tag');
    final links = t?.id == null ? <RowData>[] : await db.links(t!.id);
    if (mounted) {
      setState(() {
        categories = names;
        labels = all;
        proof = [
          for (final e in links)
            Transaction.fromMap(jsonDecode(e['payload'] as String)),
        ];
      });
    }
  }

  @override
  void dispose() {
    amount.dispose();
    merchant.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> save(bool again) async {
    if (busy) return;
    final fen = calculate(amount.text.trim());
    if (fen == null) {
      setState(() => error = '请输入大于零的金额，最多两位小数');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final db = context.read<DatabaseHelper>();
      final row = Transaction(
        id: t?.id,
        amount: fen / 100,
        merchantName: merchant.text.trim(),
        category: category,
        source: source,
        timestamp: time,
        note: note.text.trim(),
        eventId: t?.eventId,
        isExpense: expense,
        tags: tags.toList(),
        suspect: t?.suspect ?? false,
        revision: t?.revision ?? 0,
      );
      if (t == null) {
        await db.insertTransaction(row);
      } else {
        await db.updateTransaction(row);
      }
      if (!mounted) return;
      if (!again) {
        Navigator.pop(context);
        return;
      }
      setState(() {
        amount.clear();
        merchant.clear();
        note.clear();
        tags.clear();
        time = DateTime.now();
        busy = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('已保存，继续记账'),
          duration: Duration(seconds: 1),
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = '保存失败，请重试';
        });
      }
    }
  }

  void key(String value) {
    final text = amount.text;
    if (value == '⌫') {
      amount.text = text.isEmpty ? '' : text.substring(0, text.length - 1);
    } else if (value == '=') {
      final n = calculate(text);
      if (n != null) amount.text = (n / 100).toStringAsFixed(2);
    } else if (text.length < 64) {
      amount.text = text + value;
    }
    setState(() => error = null);
  }

  @override
  Widget build(BuildContext context) {
    final options = {...categories, category, pending};
    return Scaffold(
      appBar: AppBar(title: Text(t == null ? '补记一笔' : '账单详情')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            MediaQuery.viewInsetsOf(context).bottom + 8,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              Row(
                children: [
                  if (t == null)
                    TextButton(
                      onPressed: busy ? null : () => save(true),
                      child: const Text('保存并继续'),
                    ),
                  Expanded(
                    child: FilledButton(
                      onPressed: busy ? null : () => save(false),
                      child: const Text('保存'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('支出')),
              ButtonSegment(value: false, label: Text('收入')),
            ],
            selected: {expense},
            onSelectionChanged: (s) => setState(() => expense = s.first),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
            decoration: const InputDecoration(
              labelText: '金额（元）',
              prefixText: '¥ ',
            ),
          ),
          const SizedBox(height: 8),
          if (t == null && MediaQuery.viewInsetsOf(context).bottom == 0)
            for (final row in const [
              ['7', '8', '9', '⌫'],
              ['4', '5', '6', '+'],
              ['1', '2', '3', '-'],
              ['0', '00', '.', '='],
            ])
              Row(
                children: [
                  for (final n in row)
                    Expanded(
                      child: TextButton(
                        onPressed: () => key(n),
                        child: Text(
                          n,
                          style: const TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
          Wrap(
            spacing: 7,
            children: [
              for (final name in options)
                ChoiceChip(
                  showCheckmark: false,
                  label: Text(name),
                  selected: category == name,
                  onSelected: (_) => setState(() => category = name),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: merchant,
            decoration: const InputDecoration(labelText: '商户或用途'),
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: note,
            decoration: const InputDecoration(labelText: '备注（选填）'),
          ),
          if (labels.isNotEmpty || tags.isNotEmpty)
            Wrap(
              spacing: 6,
              children: [
                for (final name in {...labels, ...tags})
                  FilterChip(
                    label: Text('#$name'),
                    selected: tags.contains(name),
                    onSelected: (yes) => setState(() {
                      if (yes) {
                        tags.add(name);
                      } else {
                        tags.remove(name);
                      }
                    }),
                  ),
              ],
            ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.schedule),
            title: Text(DateFormat('yyyy-MM-dd HH:mm').format(time)),
            onTap: () async {
              final date = await showDatePicker(
                context: context,
                initialDate: time,
                firstDate: DateTime(1900),
                lastDate: DateTime(2200),
              );
              if (date == null || !context.mounted) return;
              final hour = await showTimePicker(
                context: context,
                initialTime: TimeOfDay.fromDateTime(time),
              );
              if (mounted && hour != null) {
                setState(
                  () => time = DateTime(
                    date.year,
                    date.month,
                    date.day,
                    hour.hour,
                    hour.minute,
                  ),
                );
              }
            },
          ),
          DropdownButtonFormField<String>(
            initialValue: source,
            items: [
              for (final s in {...sources.keys, source})
                DropdownMenuItem(value: s, child: Text(sources[s] ?? s)),
            ],
            onChanged: (s) => source = s!,
            decoration: const InputDecoration(labelText: '来源'),
          ),
          if (t != null) ...[
            const SizedBox(height: 16),
            Text('分类依据 · ${t!.basis}', style: bold),
          ],
          for (final row in proof)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${sources[row.source]} · ${money(row.fen)}'),
              subtitle: Text(
                '${DateFormat("yyyy-MM-dd HH:mm:ss").format(row.timestamp)}  ${row.merchantName}  ${row.note ?? ""}',
              ),
              trailing: proof.length < 2
                  ? null
                  : TextButton(
                      onPressed: () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (d) => AlertDialog(
                            title: const Text('拆成独立流水？'),
                            content: const Text('拆分后这笔金额将单独计入统计。'),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(d, true),
                                child: const Text('确认拆分'),
                              ),
                            ],
                          ),
                        );
                        if (ok == true && context.mounted) {
                          await context.read<DatabaseHelper>().resolve(
                            row.eventId!,
                            null,
                          );
                          if (context.mounted) Navigator.pop(context);
                        }
                      },
                      child: const Text('拆分'),
                    ),
            ),
        ],
      ),
    );
  }
}
