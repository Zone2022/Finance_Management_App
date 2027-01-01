import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'material_ui.dart';

class ExpensePieChart extends StatelessWidget {
  final Map<String, double> data;

  const ExpensePieChart({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final positiveData = Map.fromEntries(
      data.entries.where((e) => e.value.isFinite && e.value > 0),
    );
    if (positiveData.isEmpty) {
      return const SizedBox(
        height: 88,
        child: Center(
          child: Text('暂无数据', style: TextStyle(color: muted)),
        ),
      );
    }

    final total = positiveData.values.fold(0.0, (a, b) => a + b);

    const colors = [
      violet,
      teal,
      Color(0xffffb300),
      pink,
      Color(0xff00796b),
      Color(0xff9575cd),
      Color(0xff1976d2),
      Color(0xffc12700),
      muted,
    ];
    final entries = positiveData.entries.toList();
    return Column(
      children: [
        SizedBox(
          height: 176,
          child: PieChart(
            PieChartData(
              sections: [
                for (final (i, entry) in entries.indexed)
                  PieChartSectionData(
                    color: colors[i % colors.length],
                    value: entry.value,
                    showTitle: false,
                    radius: 32,
                  ),
              ],
              centerSpaceRadius: 48,
              sectionsSpace: 2,
            ),
          ),
        ),
        const SizedBox(height: 16),
        for (final (i, entry) in entries.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Icon(Icons.circle, size: 16, color: colors[i % colors.length]),
                const SizedBox(width: 8),
                Expanded(child: Text(entry.key)),
                Text('¥${entry.value.toStringAsFixed(2)}'),
                const SizedBox(width: 16),
                SizedBox(
                  width: 64,
                  child: Text(
                    '${(entry.value / total * 100).toStringAsFixed(1)}%',
                    textAlign: TextAlign.end,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
