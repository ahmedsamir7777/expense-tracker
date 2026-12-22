import 'package:expense_tracker/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Tx tx(String id, double amount, String listId, {bool income = false}) => Tx(
    id: id,
    amount: amount,
    isIncome: income,
    categoryId: income ? 'salary' : 'food',
    date: DateTime.now(),
    listId: listId);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  group('expense lists', () {
    test('old tx json without list migrates to general', () {
      final t = Tx.fromJson({
        'id': '1',
        'amount': 50,
        'income': false,
        'cat': 'food',
        'date': DateTime.now().toIso8601String(),
        'note': 'عيش',
      });
      expect(t.listId, kGeneralListId);
    });

    test('filtering by current list, all shows everything', () {
      final store = ExpenseStore()
        ..lists = [
          ExpenseList(id: kGeneralListId, name: 'عام'),
          ExpenseList(id: 'home', name: 'البيت', emoji: '🏠', budget: 3000),
          ExpenseList(id: 'work', name: 'الشغل', emoji: '💼', budget: 2000),
        ]
        ..txs = [
          tx('1', 100, kGeneralListId),
          tx('2', 200, 'home'),
          tx('3', 300, 'work'),
        ];
      store.currentListId = kAllListsId;
      expect(store.filteredTxs.length, 3);
      expect(store.monthExpense, 600);
      expect(store.currentBudget, 5000);
      store.currentListId = 'home';
      expect(store.filteredTxs.map((t) => t.id), ['2']);
      expect(store.monthExpense, 200);
      expect(store.currentBudget, 3000);
      expect(store.defaultNewListId, 'home');
      store.currentListId = kAllListsId;
      expect(store.defaultNewListId, kGeneralListId);
    });

    test('deleting a list moves its txs and recurring to general', () async {
      final store = ExpenseStore()
        ..lists = [
          ExpenseList(id: kGeneralListId, name: 'عام'),
          ExpenseList(id: 'home', name: 'البيت', emoji: '🏠'),
        ]
        ..txs = [tx('1', 100, 'home'), tx('2', 50, kGeneralListId)]
        ..recurring = [
          RecurringTx(
              id: 'r1',
              amount: 1000,
              categoryId: 'home',
              dayOfMonth: 1,
              listId: 'home',
              createdAt: DateTime.now()),
        ]
        ..currentListId = 'home';
      store.deleteList('home');
      expect(store.txs.length, 2); // ما اتحذفش حاجة
      expect(store.txs.every((t) => t.listId == kGeneralListId), isTrue);
      expect(store.recurring.single.listId, kGeneralListId);
      expect(store.currentListId, kAllListsId);
      expect(store.lists.map((l) => l.id), [kGeneralListId]);
    });

    test('general list cannot be deleted', () {
      final store = ExpenseStore();
      store.deleteList(kGeneralListId);
      expect(store.lists.any((l) => l.id == kGeneralListId), isTrue);
    });

    test('recurring materializes into its own list', () {
      final now = DateTime(2026, 12, 20);
      final recs = [
        RecurringTx(
            id: 'r1',
            amount: 500,
            categoryId: 'bills',
            dayOfMonth: 5,
            listId: 'home',
            createdAt: DateTime(2026, 12, 1)),
      ];
      final created = materializeRecurring(recs, now);
      expect(created.single.listId, 'home');
    });

    test('list json round trip with budget', () {
      final l = ExpenseList(
          id: 'work', name: 'الشغل', emoji: '💼', budget: 2500);
      final back = ExpenseList.fromJson(l.toJson());
      expect(back.name, 'الشغل');
      expect(back.budget, 2500);
    });
  });
}
