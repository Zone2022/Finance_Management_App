import '../widgets/material_ui.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../database/database_helper.dart';
import 'data_refresh_mixin.dart';
import 'monthly_budget_screen.dart';
import '../widgets/expense_pie_chart.dart';
import '../widgets/trend_line_chart.dart';
import '../widgets/monthly_bar_chart.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen>
    with DataRefreshMixin<ReportsScreen> {
  Map<String, double> _categoryData = {};
  List<Map<String, dynamic>> _monthlyData = [];
  bool _loading = true;
  int _selectedYear = DateTime.now().year;

  @override
  Future<void> loadData() async {
    final version = ++loadVersion;
    try {
      final db = context.read<DatabaseHelper>();
      final now = DateTime.now();
      final monthStart = DateTime(now.year, now.month, 1);
      final monthEnd = DateTime(now.year, now.month + 1);

      final results = await Future.wait([
        db.getExpenseByCategory(startDate: monthStart, endDate: monthEnd),
        db.getMonthlyExpense(_selectedYear),
      ]);

      if (mounted && version == loadVersion) {
        setState(() {
          _categoryData = results[0] as Map<String, double>;
          _monthlyData = results[1] as List<Map<String, dynamic>>;
          _loading = false;
          loadError = null;
        });
      }
    } catch (_) {
      if (mounted && version == loadVersion) {
        setState(() {
          _loading = false;
          loadError = '数据加载失败，请重试';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loadError != null) return errorView();
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    return RefreshIndicator(
      onRefresh: loadData,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          Paper(
            padding: EdgeInsets.zero,
            child: ListTile(
              leading: const Icon(Icons.account_balance_wallet_outlined),
              title: const Text('月度预算'),
              subtitle: const Text('查看各分类支出与额度'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => const MonthlyBudgetScreen(),
                ),
              ),
            ),
          ),
          if (_categoryData.isNotEmpty) ...[
            const SizedBox(height: 16),
            Paper(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    '本月支出分类',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(height: 16),
                  ExpensePieChart(data: _categoryData),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Paper(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text(
                      '月度支出趋势',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    DropdownButton<int>(
                      value: _selectedYear,
                      items: List.generate(
                        5,
                        (i) => DropdownMenuItem(
                          value: DateTime.now().year - i,
                          child: Text('${DateTime.now().year - i}'),
                        ),
                      ),
                      onChanged: (year) {
                        setState(() {
                          _selectedYear = year!;
                          _loading = true;
                        });
                        loadData();
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (_monthlyData.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    child: Column(
                      children: [
                        const Icon(
                          Icons.bar_chart_rounded,
                          size: 64,
                          color: violet,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          '$_selectedYear 年暂无支出记录',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          '记录支出后可查看分类占比和月度趋势',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: muted),
                        ),
                      ],
                    ),
                  )
                else
                  SizedBox(
                    height: 216,
                    child: MonthlyBarChart(
                      data: _monthlyData,
                      year: _selectedYear,
                    ),
                  ),
              ],
            ),
          ),
          if (_monthlyData.isNotEmpty) ...[
            const SizedBox(height: 16),
            Paper(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    '年度趋势',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 216,
                    child: TrendLineChart(data: _monthlyData),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
