import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:flutter_finance/database/database_helper.dart';
import 'package:flutter_finance/screens/monthly_budget_screen.dart';

class BudgetDatabase extends Fake implements DatabaseHelper {
  final updates = StreamController<void>.broadcast();
  final limits = <int, int?>{};

  @override
  Stream<void> get changes => updates.stream;

  @override
  Future<List<Plan>> budgetView(DateTime month, String kind) async => [
    (
      kind: kind,
      name: kind == 'total' ? '总预算' : '餐饮',
      used: 1001,
      limit: kind == 'total' ? null : limits[month.month],
      override: false,
      recurring: false,
    ),
  ];
  @override
  Future<void> savePlan(
    DateTime month,
    String kind,
    String name,
    int? limitFen, {
    bool recurring = false,
    bool reset = false,
  }) async {
    limits[month.month] = limitFen;
    updates.add(null);
  }
}

void main() {
  testWidgets('edit a budget, check overspend, switch month and remove it', (
    tester,
  ) async {
    final db = BudgetDatabase();
    addTearDown(db.updates.close);
    await tester.pumpWidget(
      Provider<DatabaseHelper>.value(
        value: db,
        child: const MaterialApp(home: MonthlyBudgetScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置额度'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '10.001');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(db.limits, isEmpty);
    await tester.enterText(find.byType(TextFormField), '10');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('超支 ¥0.01'), findsOneWidget);
    await tester.tap(find.byTooltip('下个月'));
    await tester.pumpAndSettle();
    expect(find.text('设置额度'), findsOneWidget);
    await tester.tap(find.byTooltip('上个月'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('超支 ¥0.01'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('移除额度'));
    await tester.pumpAndSettle();
    expect(find.text('设置额度'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
