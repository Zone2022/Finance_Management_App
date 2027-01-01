import 'package:flutter/material.dart';
import 'screens/home_screen.dart';
import 'widgets/material_ui.dart';
import 'screens/transactions_screen.dart';
import 'screens/reports_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/monthly_budget_screen.dart';
import 'screens/data_screen.dart';
import 'services/notification_handler.dart';

class FinanceApp extends StatelessWidget {
  const FinanceApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Miko Finance',
    debugShowCheckedModeBanner: false,
    theme: financeTheme(),
    darkTheme: financeTheme(dark: true),
    home: const MainShell(),
  );
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});
  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int index = 0;
  final visited = {0};
  void select(int value) => setState(() {
    index = value;
    visited.add(value);
  });
  @override
  void initState() {
    super.initState();
    NotificationHandler().shared.addListener(shared);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) shared();
    });
  }

  void shared() {
    if (NotificationHandler().shared.value) {
      NotificationHandler().shared.value = false;
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const DataScreen(shared: true)),
      );
    }
  }

  @override
  void dispose() {
    NotificationHandler().shared.removeListener(shared);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomeScreen(
        onViewTransactions: () => select(1),
        onBudget: () => select(2),
      ),
      const TransactionsScreen(),
      const MonthlyBudgetScreen(),
      const ReportsScreen(),
      const SettingsScreen(),
    ];
    return Scaffold(
      appBar: index < 3
          ? null
          : AppBar(title: heading(index == 3 ? '消费分析' : '我的')),
      body: SafeArea(
        bottom: false,
        child: PageWidth(
          child: IndexedStack(
            index: index,
            children: [
              for (int i = 0; i < pages.length; i++)
                TickerMode(
                  enabled: i == index,
                  child: visited.contains(i)
                      ? pages[i]
                      : const SizedBox.shrink(),
                ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: Theme.of(context).dividerColor),
          ),
        ),
        child: NavigationBar(
          animationDuration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : motion,
          selectedIndex: index,
          onDestinationSelected: select,
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home_outlined), label: '首页'),
            NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined),
              label: '账单',
            ),
            NavigationDestination(
              icon: Icon(Icons.savings_outlined),
              label: '预算',
            ),
            NavigationDestination(
              icon: Icon(Icons.bar_chart_rounded),
              label: '分析',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline),
              label: '我的',
            ),
          ],
        ),
      ),
    );
  }
}
