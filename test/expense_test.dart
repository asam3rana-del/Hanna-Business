import 'package:flutter_test/flutter_test.dart';

import 'package:ah_developer_kiryana_store/db/cash_repository.dart';
import 'package:ah_developer_kiryana_store/db/expense_repository.dart';

void main() {
  test('cash row reason and reference format', () {
    expect(expenseCashReason('Rent'), 'Expense: Rent');
    expect(expenseCashReason(''), 'Expense');
    expect(legacyExpenseCashReference(7), 'expense:7');
    // Naya reference device-unique hai (DeviceTag), serverId ho to wahi.
    expect(expenseCashReference(7, serverId: 'expense:AB12-7'), 'expense:AB12-7');
    expect(expenseCashReference(7), startsWith('expense:'));
    expect(expenseCashReference(7).endsWith('-7'), isTrue);
  });

  test('Expense screen description rule = Cash Out under a category', () {
    final p = planCashEntry(type: 'OUT', category: ExpenseCategories.miscellaneous, misc: ' Broom ', note: 'urgent');
    expect(p.createsExpense, isTrue);
    expect(p.expenseDescription, 'Broom | urgent');
    // Zakat / Salaries are real expenses too (not Non-expense).
    expect(planCashEntry(type: 'OUT', category: 'Zakat', misc: '', note: '').createsExpense, isTrue);
    expect(planCashEntry(type: 'OUT', category: 'Salaries', misc: '', note: '').createsExpense, isTrue);
  });

  test('ExpenseTotals holds today and month', () {
    const t = ExpenseTotals(10, 250);
    expect(t.today, 10);
    expect(t.month, 250);
  });
}
