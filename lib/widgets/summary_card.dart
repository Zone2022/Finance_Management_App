import 'package:flutter/material.dart';
import 'material_ui.dart';

class SummaryCard extends StatelessWidget {
  const SummaryCard({
    super.key,
    required this.total,
    required this.average,
    required this.count,
  });
  final String total;
  final String average;
  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final now = DateTime.now();
    Widget figure(String label, String value) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.bodyMedium?.copyWith(color: muted)),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: theme.headlineSmall),
          ),
        ],
      ),
    );
    return Paper(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.account_balance_wallet_outlined, color: violet),
              const SizedBox(width: 8),
              Expanded(child: Text('本月支出', style: theme.titleMedium)),
              Text(
                '${now.year}年${now.month}月',
                style: theme.bodyMedium?.copyWith(color: muted),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                total,
                style: theme.displayMedium?.copyWith(color: violet),
              ),
            ),
          ),
          const SizedBox(height: 24),
          const Divider(),
          const SizedBox(height: 16),
          Row(
            children: [
              figure('日均支出', average),
              const SizedBox(width: 16),
              figure('交易笔数', '$count 笔'),
            ],
          ),
        ],
      ),
    );
  }
}
