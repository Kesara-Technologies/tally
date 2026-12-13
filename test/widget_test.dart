import 'dart:async';
import 'dart:convert';

import 'package:budget_app/data/ledger.dart';
import 'package:budget_app/data/ledger_snapshot.dart';
import 'package:budget_app/data/models.dart';
import 'package:budget_app/data/storage.dart';
import 'package:budget_app/main.dart';
import 'package:budget_app/ui/budgets.dart';
import 'package:budget_app/ui/design.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'demo_fixture.dart';

class MemoryStorage implements LedgerStorage {
  String? data;
  bool failWrites = false;
  Future<void>? writeDelay;

  @override
  Future<String?> read() async => data;

  @override
  Future<void> write(String data) async {
    final delay = writeDelay;
    if (delay != null) await delay;
    if (failWrites) throw StateError('Storage unavailable');
    this.data = data;
  }
}

class BackupPicker extends FilePickerPlatform {
  Uint8List? saved;
  BackupFile? selected;

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    Function(FilePickerStatus)? onFileSaving,
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    expect(fileName, endsWith('.json'));
    expect(mimeType, 'application/json');
    saved = bytes;
    return Uri.file('/backup/$fileName');
  }

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    expect(type, FileType.custom);
    expect(allowedExtensions, ['json']);
    return selected ?? (saved == null ? null : BackupFile(saved!));
  }
}

final class BackupFile extends PlatformFile {
  BackupFile(this.bytes, {this.reportedLength});

  final Uint8List bytes;
  final int? reportedLength;
  bool didRead = false;

  @override
  String get name => 'tally-backup.json';

  @override
  Uri get uri => Uri.file('/backup/$name');

  @override
  Never get xFile => throw UnsupportedError('Use readAsByteStream');

  @override
  int lengthSync() => bytes.length;

  @override
  Future<int> length() async => reportedLength ?? bytes.length;

  @override
  Future<Uint8List> readAsBytes() async {
    didRead = true;
    return bytes;
  }

  @override
  Stream<Uint8List> readAsByteStream() {
    didRead = true;
    return Stream.value(bytes);
  }
}

final testNow = DateTime(2026, 11, 18, 15, 42);

MemoryStorage populatedStorage({DateTime? date}) {
  final original = demoLedger(date ?? testNow);
  return MemoryStorage()
    ..data = jsonEncode({
      'version': 1,
      'accounts': original.accounts,
      'entries': original.entries,
      'budgets': original.budgets,
      'hidden': false,
    });
}

Future<void> launch(
  WidgetTester tester,
  Ledger ledger, {
  double width = 390,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 844);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(TallyApp(ledger: ledger));
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Scrolls the Analysis tab until [target] is on screen, above the nav bar.
Future<void> scrollAnalysisTo(WidgetTester tester, Finder target) async {
  for (var i = 0; i < 12 && tester.getCenter(target).dy > 700; i++) {
    await tester.drag(
      find.byKey(const PageStorageKey('analysis')),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('transaction filter labels are vertically centred', (
    tester,
  ) async {
    await launch(tester, Ledger(populatedStorage(), clock: () => testNow));
    for (final label in ['All', 'Expenses', 'Income', 'Transfers']) {
      final chip = find.widgetWithText(SmallChip, label);
      final text = find.descendant(of: chip, matching: find.text(label));
      final paragraph = tester.renderObject<RenderParagraph>(text);
      final line = paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: 0, extentOffset: label.length),
          )
          .single;
      final centre = paragraph.localToGlobal(line.toRect().center).dy;
      expect(centre, closeTo(tester.getCenter(chip).dy, 1), reason: label);
    }
  });

  testWidgets('Android system colours update the app theme on resume', (
    tester,
  ) async {
    const channel = MethodChannel('tally/system-colours');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var seed = const Color(0xFF9D4056);
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'getAccent');
      return seed.toARGB32();
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await launch(tester, Ledger(populatedStorage(), clock: () => testNow));
    Color primary() =>
        Theme.of(tester.element(find.byType(NavigationBar)))
            .colorScheme
            .primary;
    Color expected() => ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.dark,
    ).primary;
    final previous = primary();
    expect(previous, expected());

    seed = const Color(0xFF37658B);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(primary(), expected());
    expect(primary(), isNot(previous));
    final chip = find.widgetWithText(SmallChip, 'All');
    final material = find.descendant(of: chip, matching: find.byType(Material));
    expect(tester.widget<Material>(material).color, expected());
  });

  testWidgets(
    'Analysis steps through pay periods with date ranges and animation',
    (tester) async {
      final ledger = Ledger(populatedStorage(), clock: () => testNow);
      await ledger.load();
      for (final date in [DateTime(2026, 10, 24), DateTime(2026, 11, 12)]) {
        await ledger.putEntry(
          Entry(
            id: 'paycheck-${date.month}',
            type: EntryType.income,
            name: 'Paycheck',
            amount: 200000,
            accountId: 'barclays',
            date: date,
            category: Category.salary,
            startsPayPeriod: true,
          ),
        );
      }
      await launch(tester, ledger);
      expect(find.text('12 Nov – Today'), findsOneWidget);
      await tap(tester, find.text('Analysis'));
      expect(find.text('12 Nov – Today'), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find.byWidgetPredicate(
                (widget) =>
                    widget is IconButton && widget.tooltip == 'Next period',
              ),
            )
            .onPressed,
        isNull,
      );

      double opacity() => tester
          .widget<SliverFadeTransition>(find.byType(SliverFadeTransition))
          .opacity
          .value;
      await tester.tap(find.byTooltip('Previous period'));
      await tester.pump();
      expect(opacity(), lessThan(1));
      await tester.pumpAndSettle();
      expect(opacity(), 1);
      expect(find.text('24 Oct – 11 Nov 2026'), findsOneWidget);
      expect(find.text('Select month'), findsNothing);

      await tester.scrollUntilVisible(find.text('Groceries').first, 180);
      await tap(tester, find.text('Groceries').first);
      expect(find.text('24 Oct – 11 Nov 2026'), findsOneWidget);
      await tap(tester, find.byTooltip('Back'));

      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pump();
      await tester.scrollUntilVisible(find.byTooltip('Next period'), -180);
      await tap(tester, find.byTooltip('Next period'));
      expect(opacity(), 1);
      expect(find.text('12 Nov – Today'), findsOneWidget);
    },
  );

  testWidgets('three linked tabs support item search and persistent privacy', (
    tester,
  ) async {
    final storage = populatedStorage();
    await launch(tester, Ledger(storage, clock: () => testNow));
    expect(find.text('−£482.65'), findsOneWidget);
    expect(find.text('£2,932.65'), findsOneWidget);

    final search = find.widgetWithText(TextField, 'Search transactions...');
    await tester.enterText(search, 'no matching item');
    await tester.pumpAndSettle();
    expect(find.text('No matching transactions'), findsOneWidget);
    expect(
      tester.getRect(find.byType(EmptyPanel)).left,
      tester.getRect(search).left,
    );
    expect(
      tester.getRect(find.byType(EmptyPanel)).right,
      tester.getRect(search).right,
    );

    await tester.enterText(search, 'washing-up liquid');
    await tester.pumpAndSettle();
    expect(find.text('Tesco'), findsOneWidget);
    expect(find.text('Salary'), findsNothing);
    await tap(tester, find.text('Tesco'));
    expect(find.text('Transaction details'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Washing-up liquid'), 150);
    expect(find.text('Washing-up liquid'), findsOneWidget);
    await tap(tester, find.byTooltip('Back'));
    await tap(tester, find.byTooltip('Clear search'));

    await tap(tester, find.text('Accounts'));
    expect(find.text('£5,763.20'), findsOneWidget);
    await tap(tester, find.text('Monzo'));
    expect(find.text('£463.20'), findsOneWidget);
    await tap(tester, find.byTooltip('Back'));

    await tap(tester, find.text('Analysis'));
    expect(find.text('Spending this period'), findsOneWidget);
    expect(find.text('£2,932.65'), findsWidgets);
    await tap(tester, find.byTooltip('Previous period'));
    expect(find.text('1 Oct – 31 Oct 2026'), findsOneWidget);
    expect(find.text('£1,420.00'), findsWidgets);
    await tap(tester, find.byTooltip('Hide amounts'));
    expect(find.text('£1,420.00'), findsNothing);
    expect(find.text('£••••.••'), findsWidgets);

    final restored = Ledger(storage, clock: () => testNow);
    await restored.load();
    expect(restored.hidden, isTrue);
    restored.dispose();
  });

  testWidgets(
    'a narrow-screen itemised expense can be saved, edited and deleted',
    (tester) async {
      final ledger = Ledger(populatedStorage(), clock: () => testNow);
      await launch(tester, ledger, width: 320);
      final oldBalance = ledger.balance(ledger.account('monzo')!);
      await tap(tester, find.byTooltip('Add transaction'));
      expect(find.text('Add Transaction'), findsOneWidget);
      expect(find.text('Total spent'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, '0.00'), findsNothing);
      expect(find.text('Choose category'), findsNothing);
      expect(find.byType(Switch), findsNothing);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'e.g. Tesco'),
        'Corner shop',
      );
      final itemName = find.widgetWithText(TextFormField, 'Item name');
      await tester.ensureVisible(itemName);
      await tester.enterText(itemName, 'Dish soap');
      final price = find.widgetWithText(TextFormField, 'Unit price');
      await tester.ensureVisible(price);
      await tester.enterText(price, '2.34');
      await tester.pump();
      expect(find.text('−£2.34'), findsOneWidget);
      await tap(tester, find.text('Save Expense'));
      expect(find.text('Choose a category for this item'), findsOneWidget);
      expect(ledger.balance(ledger.account('monzo')!), oldBalance);
      await tap(tester, find.text('Choose item category'));
      await tester.scrollUntilVisible(
        find.text('Consumables'),
        100,
        scrollable: find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(Scrollable),
        ),
      );
      await tap(tester, find.text('Consumables'));
      await tap(tester, find.text('Add another item'));
      await tester.ensureVisible(itemName.last);
      await tester.enterText(itemName.last, 'Milk');
      await tester.ensureVisible(price.last);
      await tester.enterText(price.last, '5.00');
      final quantity = find.widgetWithText(TextFormField, 'Quantity').last;
      await tester.ensureVisible(quantity);
      await tester.enterText(quantity, '2');
      await tester.pump();
      expect(find.text('−£12.34'), findsOneWidget);
      await tap(tester, find.text('Choose item category'));
      await tap(tester, find.text('Supermarket Food'));
      await tap(tester, find.text('Save Expense'));

      expect(ledger.balance(ledger.account('monzo')!), oldBalance - 1234);
      expect(
        ledger.entries.where((entry) => entry.name == 'Corner shop'),
        hasLength(1),
      );
      final entry = ledger.entries.firstWhere(
        (entry) => entry.name == 'Corner shop',
      );
      expect(entry.category, isNull);
      expect(entry.itemSubtotal, 1234);
      expect(entry.allocations, {
        Category.consumables: 234,
        Category.supermarketFood: 1000,
      });
      final backup = LedgerSnapshot.fromBackup(ledger.exportBackup());
      expect(
        backup.entries.firstWhere((item) => item.id == entry.id).allocations,
        entry.allocations,
      );
      await tap(tester, find.text('Corner shop'));
      expect(find.text('Unitemised amount'), findsNothing);
      await tester.scrollUntilVisible(find.text('Edit Transaction'), 200);
      await tap(tester, find.text('Edit Transaction'));
      await tester.ensureVisible(price.last);
      await tester.enterText(price.last, '6.00');
      await tester.pump();
      expect(find.text('−£14.34'), findsOneWidget);
      await tap(tester, find.text('Save Changes'));
      expect(ledger.balance(ledger.account('monzo')!), oldBalance - 1434);
      expect(
        ledger.entry(entry.id)!.allocations[Category.supermarketFood],
        1200,
      );
      await tester.pumpAndSettle(const Duration(seconds: 3));
      await tester.scrollUntilVisible(find.text('Delete Transaction'), 200);
      await tap(tester, find.text('Delete Transaction'));
      await tap(tester, find.text('Delete transaction'));
      expect(ledger.balance(ledger.account('monzo')!), oldBalance);
      expect(find.text('Corner shop'), findsNothing);
    },
  );

  testWidgets('editing a legacy expense preserves its total and categories', (
    tester,
  ) async {
    final ledger = Ledger(populatedStorage(), clock: () => testNow);
    await launch(tester, ledger);
    final previous = ledger.entry('sample-2')!;
    final balance = ledger.totalBalance;

    final search = find.byType(TextField).first;
    await tester.enterText(search, 'Washing-up liquid');
    await tester.pumpAndSettle();
    await tap(tester, find.text('Tesco'));
    await tester.scrollUntilVisible(find.text('Edit Transaction'), 200);
    await tap(tester, find.text('Edit Transaction'));
    expect(find.text('−£36.80'), findsOneWidget);
    expect(find.text('Unitemised purchase'), findsOneWidget);
    await tap(tester, find.text('Save Changes'));

    final edited = ledger.entry(previous.id)!;
    expect(edited.category, isNull);
    expect(edited.amount, previous.amount);
    expect(edited.allocations, previous.allocations);
    expect(edited.itemSubtotal, previous.amount);
    expect(ledger.totalBalance, balance);
  });

  testWidgets('a new installation starts empty and can create an account', (
    tester,
  ) async {
    final ledger = Ledger(MemoryStorage(), clock: () => testNow);
    await launch(tester, ledger);
    expect(find.text('No transactions yet'), findsOneWidget);
    expect(find.text('DEMO'), findsNothing);
    await tap(tester, find.text('Accounts'));
    expect(find.text('No accounts added'), findsOneWidget);
    await tap(tester, find.text('Add Account'));
    await tester.enterText(
      find.widgetWithText(TextFormField, 'e.g. Monzo'),
      'Holiday cash',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, '0.00'),
      '250.50',
    );
    await tap(tester, find.text('Create Account'));
    expect(ledger.accounts.single.name, 'Holiday cash');
    expect(ledger.totalBalance, 25050);
    await tap(tester, find.text('Analysis'));
    expect(find.text('No spending data yet'), findsOneWidget);
  });

  testWidgets('budget goals support creation, period changes and deletion', (
    tester,
  ) async {
    final ledger = Ledger(populatedStorage(), clock: () => testNow);
    await launch(tester, ledger);
    await tap(tester, find.text('Analysis'));
    await tap(tester, find.byTooltip('Create budget goal'));
    await tester.enterText(find.widgetWithText(TextFormField, '300.00'), '275');
    await tap(tester, find.text('Pay period'));
    await tap(tester, find.text('Weekly'));
    await tap(tester, find.text('Create Goal'));
    final created = ledger.budgets.singleWhere(
      (budget) => budget.period == BudgetPeriod.weekly,
    );
    expect(created.limit, 27500);
    await tester.pumpAndSettle(const Duration(seconds: 3));
    await tester.scrollUntilVisible(find.text('See all'), 220);
    await tap(tester, find.text('See all'));
    await tap(
      tester,
      find.ancestor(of: find.text('Weekly'), matching: find.byType(BudgetCard)),
    );
    await tap(tester, find.text('Edit Budget'));
    await tap(tester, find.text('Weekly'));
    await tap(tester, find.text('Yearly'));
    await tap(tester, find.text('Save Changes'));
    expect(ledger.budget(created.id)?.period, BudgetPeriod.yearly);
    await tester.pumpAndSettle(const Duration(seconds: 3));
    await tap(tester, find.text('Delete Budget'));
    await tap(tester, find.text('Delete budget'));
    expect(ledger.budget(created.id), isNull);
  });

  test('transfer, item reallocation, edits, adjustments and deletion share one ledger', () async {
    final storage = populatedStorage();
    final ledger = Ledger(storage, clock: () => testNow);
    await ledger.load();
    final month = DateSpan.month(testNow);
    final wealth = ledger.totalBalance;
    final expenses = ledger.spending(month);
    final grocery = ledger.spending(month, category: Category.groceries);
    final household = ledger.spending(month, category: Category.household);
    final monzo = ledger.account('monzo')!;
    final monzoBalance = ledger.balance(monzo);
    final barclays = ledger.account('barclays')!;
    final bankBalance = ledger.balance(barclays);
    final income = ledger.activity(month).income;

    final transfer = Entry(
      id: 'transfer-test',
      type: EntryType.transfer,
      name: 'Transfer',
      amount: 20000,
      accountId: monzo.id,
      destinationId: barclays.id,
      date: testNow,
    );
    await ledger.putEntry(transfer);
    expect(ledger.balance(monzo), monzoBalance - 20000);
    expect(ledger.balance(barclays), bankBalance + 20000);
    expect(ledger.totalBalance, wealth);
    expect(ledger.spending(month), expenses);
    expect(ledger.activity(month).income, income);
    expect(
      ledger.entries.where((entry) => entry.id == transfer.id),
      hasLength(1),
    );
    expect(ledger.activity(month, accountId: monzo.id).transfersOut, 20000);

    Entry expense(int amount, int groceries) => Entry(
      id: 'expense-test',
      type: EntryType.expense,
      name: 'Market',
      amount: amount,
      accountId: monzo.id,
      date: testNow,
      items: [
        const PurchaseItem('Cleaner', 300, 2, Category.household),
        PurchaseItem('Groceries', groceries, 1, Category.groceries),
      ],
    );
    await ledger.putEntry(expense(1200, 600));
    expect(ledger.spending(month, category: Category.groceries), grocery + 600);
    expect(
      ledger.spending(month, category: Category.household),
      household + 600,
    );
    expect(
      ledger.breakdown(month).values.fold(0, (sum, amount) => sum + amount),
      expenses + 1200,
    );
    expect(ledger.balance(monzo), monzoBalance - 21200);
    await expectLater(
      ledger.putEntry(expense(400, 600)),
      throwsA(isA<LedgerException>()),
    );
    expect(ledger.balance(monzo), monzoBalance - 21200);

    await ledger.putEntry(expense(1000, 400));
    expect(ledger.spending(month, category: Category.groceries), grocery + 400);
    expect(
      ledger.spending(month, category: Category.household),
      household + 600,
    );
    final goal = ledger.preferredBudget(Category.household);
    expect(goal, isNull);
    await ledger.putBudget(
      const Budget('cleaning', 7000, BudgetPeriod.weekly, Category.household),
    );
    final weekly = ledger.budget('cleaning')!;
    expect(ledger.budgetUsage(weekly, testNow), 890);
    await ledger.deleteEntry('expense-test');
    await ledger.deleteEntry('transfer-test');
    expect(ledger.balance(monzo), monzoBalance);
    expect(ledger.spending(month), expenses);

    await ledger.adjust(monzo.id, monzoBalance + 275, 'Statement corrected');
    expect(ledger.balance(monzo), monzoBalance + 275);
    expect(
      ledger.entries
          .firstWhere((entry) => entry.type == EntryType.adjustment)
          .notes,
      'Statement corrected',
    );
    expect(ledger.activity(month).income, income);
    expect(ledger.spending(month), expenses);
    await ledger.setArchived(monzo.id, true);
    expect(ledger.account(monzo.id)!.archived, isTrue);
    expect(ledger.entries.any((entry) => entry.involves(monzo.id)), isTrue);
    final reopened = Ledger(storage, clock: () => testNow);
    await reopened.load();
    expect(reopened.balance(reopened.account(monzo.id)!), monzoBalance + 275);
    expect(reopened.budget('cleaning')?.period, BudgetPeriod.weekly);
    reopened.dispose();
    ledger.dispose();
  });

  test(
    'a failed write leaves state intact and the next write can succeed',
    () async {
      final storage = populatedStorage();
      final ledger = Ledger(storage, clock: () => testNow);
      await ledger.load();
      final balance = ledger.totalBalance;
      storage.failWrites = true;
      await expectLater(
        ledger.togglePrivacy(),
        throwsA(isA<LedgerException>()),
      );
      expect(ledger.hidden, isFalse);
      expect(ledger.totalBalance, balance);
      storage.failWrites = false;
      await ledger.togglePrivacy();
      expect(ledger.hidden, isTrue);
      ledger.dispose();
    },
  );

  testWidgets('archived accounts follow all active accounts', (tester) async {
    final ledger = Ledger(populatedStorage(), clock: () => testNow);
    await launch(tester, ledger);
    await tap(tester, find.text('Accounts'));

    final monzo = find.text('Monzo');
    final savings = find.text('Savings');
    expect(
      tester.getTopLeft(monzo).dy,
      lessThan(tester.getTopLeft(savings).dy),
    );

    await ledger.setArchived('monzo', true);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(monzo).dy,
      greaterThan(tester.getTopLeft(savings).dy),
    );

    await ledger.setArchived('monzo', false);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(monzo).dy,
      lessThan(tester.getTopLeft(savings).dy),
    );
  });

  testWidgets(
    'dropped accounts stay in their new position while their order saves',
    (tester) async {
      final storage = populatedStorage();
      final ledger = Ledger(storage, clock: () => testNow);
      await launch(tester, ledger);
      await ledger.setArchived('barclays', true);
      await tester.pumpAndSettle();

      await tap(tester, find.text('Accounts'));
      await tap(tester, find.text('Manage'));
      final savings = find.byTooltip('Drag to reorder Savings');
      final monzo = find.byTooltip('Drag to reorder Monzo');
      final save = Completer<void>();
      storage.writeDelay = save.future;
      final drag = await tester.startGesture(tester.getCenter(savings));
      await drag.moveBy(const Offset(0, -24));
      await tester.pump(const Duration(milliseconds: 250));
      await drag.moveTo(tester.getCenter(monzo) + const Offset(0, 12));
      await tester.pump(const Duration(milliseconds: 250));
      await drag.up();
      await tester.pumpAndSettle();

      expect(ledger.activeAccounts.map((account) => account.id), [
        'monzo',
        'savings',
      ]);
      expect(
        tester.getTopLeft(savings).dy,
        lessThan(tester.getTopLeft(monzo).dy),
      );
      save.complete();
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(savings).dy,
        lessThan(tester.getTopLeft(monzo).dy),
      );

      await tap(tester, find.byTooltip('Back'));
      final labels = ['Savings', 'Monzo', 'Barclays'];
      final positions = labels
          .map((name) => tester.getTopLeft(find.text(name)).dy)
          .toList();
      expect(positions, orderedEquals([...positions]..sort()));

      final reopened = Ledger(storage, clock: () => testNow);
      await reopened.load();
      expect(reopened.activeAccounts.map((account) => account.id), [
        'savings',
        'monzo',
      ]);
      expect(reopened.account('barclays')?.archived, isTrue);
      reopened.dispose();
    },
  );

  testWidgets('exports and restores a complete ledger from Analysis', (
    tester,
  ) async {
    final previousPicker = FilePickerPlatform.instance;
    final picker = BackupPicker();
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previousPicker);

    final storage = populatedStorage();
    final ledger = Ledger(storage, clock: () => testNow);
    await launch(tester, ledger);
    await ledger.setArchived('savings', true);
    await ledger.adjust('monzo', 42000, 'Statement reconciled');
    await ledger.togglePrivacy();
    final original = ledger.exportBackup();

    await tap(tester, find.text('Analysis'));
    final export = find.text('Export backup');
    final restore = find.text('Restore backup');
    await tester.scrollUntilVisible(export, 220);
    await scrollAnalysisTo(tester, export);
    await tap(tester, export);
    expect(picker.saved, original);
    expect(find.text('Backup exported'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 3));

    await ledger.setArchived('savings', false);
    await ledger.deleteEntry('sample-2');
    await ledger.togglePrivacy();
    final modified = ledger.exportBackup();
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(restore, 220);
    await scrollAnalysisTo(tester, restore);
    await tester.pumpAndSettle();
    await tap(tester, restore);
    expect(find.text('Restore this backup?'), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    expect(ledger.exportBackup(), modified);

    await tap(tester, restore);
    await tap(
      tester,
      find.descendant(of: find.byType(AlertDialog), matching: restore),
    );
    expect(find.text('Backup restored'), findsOneWidget);
    expect(ledger.exportBackup(), original);

    await tap(tester, find.text('Undo'));
    expect(find.text('Restore undone'), findsOneWidget);
    expect(ledger.exportBackup(), modified);
    await tester.pumpAndSettle(const Duration(seconds: 9));
    await tester.scrollUntilVisible(restore, 220);
    await scrollAnalysisTo(tester, restore);
    await tester.pumpAndSettle();
    await tap(tester, restore);
    await tap(
      tester,
      find.descendant(of: find.byType(AlertDialog), matching: restore),
    );
    expect(ledger.exportBackup(), original);

    final reopened = Ledger(storage, clock: () => testNow);
    await reopened.load();
    expect(reopened.exportBackup(), original);
    reopened.dispose();
  });

  testWidgets('startup recovery rejects oversized files and restores backups', (
    tester,
  ) async {
    final previousPicker = FilePickerPlatform.instance;
    final picker = BackupPicker();
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previousPicker);

    final storage = MemoryStorage()..data = 'damaged JSON';
    final ledger = Ledger(storage, clock: () => testNow);
    await launch(tester, ledger);
    expect(find.text('Couldn’t open your ledger'), findsOneWidget);
    final tooLarge = BackupFile(Uint8List(0), reportedLength: 33 * 1024 * 1024);
    picker.selected = tooLarge;
    final restore = find.text('Restore backup');
    await tap(tester, restore);
    expect(tooLarge.didRead, isFalse);
    expect(storage.data, 'damaged JSON');

    final existing = Ledger(populatedStorage(), clock: () => testNow);
    await existing.load();
    picker.selected = BackupFile(existing.exportBackup());
    existing.dispose();
    await tap(tester, restore);
    expect(find.text('Restore this backup?'), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    expect(storage.data, 'damaged JSON');
    await tap(tester, restore);
    await tap(
      tester,
      find.descendant(of: find.byType(AlertDialog), matching: restore),
    );
    expect(find.text('Couldn’t open your ledger'), findsNothing);
    expect(find.text('Transactions'), findsWidgets);
    expect(ledger.accounts, hasLength(3));
  });

  testWidgets('cash flow refreshes when resuming on a new date', (
    tester,
  ) async {
    var now = DateTime(2026, 11, 30, 23, 59);
    final ledger = Ledger(populatedStorage(), clock: () => now);
    await launch(tester, ledger);
    expect(find.text('1 Nov – Today'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    now = DateTime(2026, 12, 1, 0, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('1 Nov – Today'), findsNothing);
    expect(find.text('1 Dec 2026 · Today'), findsOneWidget);
  });

  testWidgets('finishing a save after Back keeps transaction details open', (
    tester,
  ) async {
    final storage = populatedStorage();
    final ledger = Ledger(storage, clock: () => testNow);
    await launch(tester, ledger);
    await tap(tester, find.text('Salary'));
    final edit = find.text('Edit Transaction');
    await tester.scrollUntilVisible(edit, 180);
    await tap(tester, edit);
    final gate = Completer<void>();
    storage.writeDelay = gate.future;
    await tester.tap(find.text('Save Changes'));
    await tester.pump();
    await tester.tap(find.byTooltip('Back'));
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Transaction details'), findsOneWidget);
  });

  test(
    'future transactions cannot replace the ledger through restore',
    () async {
      final storage = populatedStorage();
      final ledger = Ledger(storage, clock: () => testNow);
      addTearDown(ledger.dispose);
      await ledger.load();
      final before = storage.data;
      final sorted = ledger.entries;
      final backup = LedgerSnapshot(
        accounts: ledger.accounts,
        entries: [
          Entry(
            id: 'future-payday',
            type: EntryType.income,
            name: 'Future paycheck',
            amount: 5000,
            accountId: ledger.accounts.first.id,
            category: Category.salary,
            date: testNow.add(const Duration(hours: 1)),
            startsPayPeriod: true,
          ),
        ],
        budgets: [],
        hidden: false,
      );
      await expectLater(
        ledger.restoreBackup(LedgerSnapshot.fromBackup(backup.toBackup())),
        throwsA(isA<LedgerException>()),
      );
      expect(storage.data, before);
      await ledger.togglePrivacy();
      expect(ledger.entries, same(sorted));
      await ledger.deleteEntry(sorted.first.id);
      expect(ledger.entries, isNot(same(sorted)));
      expect(ledger.entries, hasLength(sorted.length - 1));
    },
  );

  test('backups with dates before 1900 are rejected', () {
    final data = jsonDecode(populatedStorage().data!) as Map<String, dynamic>;
    final entries = (data['entries'] as List).cast<Map<String, dynamic>>();
    entries.first['date'] = DateTime(1800).toIso8601String();
    expect(
      () => LedgerSnapshot.fromBackup(
        utf8.encode(jsonEncode({'format': 'tally-backup', ...data})),
      ),
      throwsFormatException,
    );
  });

  group('custom categories', () {
    const pets = Category.custom(
      id: 'custom-pets',
      label: 'Pets',
      isExpense: true,
      icon: CategoryIcon.pets,
      colour: 0xFF9FE6BC,
    );

    Future<Ledger> openLedger([MemoryStorage? storage]) async {
      final ledger = Ledger(
        storage ?? populatedStorage(),
        clock: () => testNow,
      );
      await ledger.load();
      addTearDown(ledger.dispose);
      return ledger;
    }

    Entry petExpense(String id) => Entry(
      id: id,
      type: EntryType.expense,
      name: 'Vet',
      amount: 4500,
      accountId: 'monzo',
      date: testNow,
      items: const [PurchaseItem('Check-up', 4500, 1, pets)],
    );

    test(
      'are offered in pickers, usable in entries and goals, and survive backup',
      () async {
        final storage = populatedStorage();
        final ledger = await openLedger(storage);
        await ledger.putCategory(pets);

        expect(ledger.categoriesFor(EntryType.expense), contains(pets));
        expect(ledger.categoriesFor(EntryType.income), isNot(contains(pets)));
        expect(ledger.filterCategories, contains(pets));

        await ledger.putEntry(petExpense('vet'));
        await ledger.putBudget(
          const Budget('pet-goal', 5000, BudgetPeriod.weekly, pets),
        );
        final month = ledger.reportingPeriod(testNow);
        expect(ledger.spending(month, category: pets), 4500);
        expect(ledger.breakdown(month)[pets], 4500);

        final backup = ledger.exportBackup();
        final reopened = await openLedger(storage);
        expect(reopened.exportBackup(), backup);
        expect(reopened.entry('vet')!.items.single.category, pets);
        expect(reopened.budget('pet-goal')!.category, pets);

        final restored = await openLedger(MemoryStorage());
        await restored.restoreBackup(LedgerSnapshot.fromBackup(backup));
        expect(restored.customCategories, [pets]);
        expect(restored.categoryById('custom-pets')!.label, 'Pets');
      },
    );

    test('a version 1 ledger without categories still loads', () async {
      final storage = populatedStorage();
      expect(jsonDecode(storage.data!), isNot(contains('categories')));
      final ledger = await openLedger(storage);
      expect(ledger.customCategories, isEmpty);
      await ledger.putCategory(pets);
      final saved = jsonDecode(storage.data!) as Map<String, dynamic>;
      expect(saved['version'], 2);
      expect(saved['categories'], hasLength(1));
    });

    test('renaming updates every transaction and goal that uses it', () async {
      final ledger = await openLedger();
      await ledger.putCategory(pets);
      await ledger.putEntry(petExpense('vet'));
      await ledger.putBudget(
        const Budget('pet-goal', 5000, BudgetPeriod.weekly, pets),
      );

      await ledger.putCategory(pets.copyWith(label: 'Animals'));

      expect(ledger.entry('vet')!.items.single.category!.label, 'Animals');
      expect(ledger.budget('pet-goal')!.category!.label, 'Animals');
      expect(ledger.categoryById('custom-pets')!.label, 'Animals');
    });

    test('can only be deleted while nothing uses them', () async {
      final ledger = await openLedger();
      await ledger.putCategory(pets);
      await ledger.putEntry(petExpense('vet'));

      await expectLater(
        ledger.deleteCategory('custom-pets'),
        throwsA(isA<LedgerException>()),
      );
      expect(ledger.customCategories, [pets]);

      await ledger.deleteEntry('vet');
      await ledger.deleteCategory('custom-pets');
      expect(ledger.customCategories, isEmpty);
    });

    test(
      'archived categories leave pickers but keep existing entries editable',
      () async {
        final ledger = await openLedger();
        await ledger.putCategory(pets);
        await ledger.putEntry(petExpense('vet'));
        await ledger.putCategory(pets.copyWith(isRetired: true));

        expect(ledger.categoriesFor(EntryType.expense), isNot(contains(pets)));
        expect(ledger.filterCategories, contains(pets));
        await ledger.putEntry(petExpense('vet')); // already uses it
        await expectLater(
          ledger.putEntry(petExpense('another')),
          throwsA(isA<LedgerException>()),
        );
        await expectLater(
          ledger.putBudget(
            const Budget('new-goal', 5000, BudgetPeriod.weekly, pets),
          ),
          throwsA(isA<LedgerException>()),
        );
      },
    );

    test('reject empty, duplicate and built-in names', () async {
      final ledger = await openLedger();
      await ledger.putCategory(pets);
      for (final (index, label) in ['  ', 'pets', 'Sundry', 'x' * 31].indexed) {
        await expectLater(
          ledger.putCategory(
            Category.custom(
              id: 'custom-new-$index',
              label: label,
              isExpense: true,
              icon: CategoryIcon.tag,
              colour: 0xFF9FE6BC,
            ),
          ),
          throwsA(isA<LedgerException>()),
          reason: label,
        );
      }
      // The same name is fine for the other type.
      await ledger.putCategory(
        const Category.custom(
          id: 'custom-pet-income',
          label: 'Pets',
          isExpense: false,
          icon: CategoryIcon.pets,
          colour: 0xFF9FE6BC,
        ),
      );
      await expectLater(
        ledger.putCategory(
          const Category.custom(
            id: 'custom-pets',
            label: 'Pets',
            isExpense: false,
            icon: CategoryIcon.pets,
            colour: 0xFF9FE6BC,
          ),
        ),
        throwsA(isA<LedgerException>()),
        reason: 'type cannot change',
      );
    });

    test('backups that reference unknown categories are rejected', () async {
      final ledger = await openLedger();
      await ledger.putCategory(pets);
      await ledger.putEntry(petExpense('vet'));
      final data = jsonDecode(
        utf8.decode(ledger.exportBackup()),
      ) as Map<String, dynamic>;
      expect(LedgerSnapshot.fromBackup(ledger.exportBackup()), isNotNull);

      data['categories'] = [];
      expect(
        () => LedgerSnapshot.fromBackup(utf8.encode(jsonEncode(data))),
        throwsFormatException,
      );
    });
  });

  testWidgets('custom categories can be created from the Analysis tab', (
    tester,
  ) async {
    final ledger = Ledger(populatedStorage(), clock: () => testNow);
    await launch(tester, ledger);
    await tap(tester, find.text('Analysis'));
    await tester.scrollUntilVisible(find.text('Custom categories'), 220);
    await tap(tester, find.text('Custom categories'));
    expect(find.text('No custom categories'), findsOneWidget);

    await tap(tester, find.text('New Category'));
    await tester.enterText(find.byType(TextFormField), 'Pets');
    await tap(tester, find.text('Add Category'));

    expect(ledger.customCategories.map((category) => category.label), ['Pets']);
    expect(find.text('Pets'), findsOneWidget);
    expect(find.text('Expense'), findsOneWidget);
  });

  test('invalid and incompatible backup files are rejected', () async {
    final ledger = Ledger(populatedStorage(), clock: () => testNow);
    await ledger.load();
    final original = ledger.exportBackup();
    final data = jsonDecode(utf8.decode(original)) as Map<String, dynamic>;

    expect(
      () => LedgerSnapshot.fromBackup(utf8.encode('not a backup')),
      throwsFormatException,
    );
    expect(
      () => LedgerSnapshot.fromBackup(
        utf8.encode(jsonEncode({...data, 'version': 9})),
      ),
      throwsFormatException,
    );
    final entries = data['entries'] as List;
    final first = entries.first as Map;
    first['account'] = 'missing-account';
    expect(
      () => LedgerSnapshot.fromBackup(utf8.encode(jsonEncode(data))),
      throwsFormatException,
    );
    expect(ledger.exportBackup(), original);
    ledger.dispose();
  });

  test('failed backup restore preserves the saved ledger', () async {
    final storage = populatedStorage();
    final ledger = Ledger(storage, clock: () => testNow);
    await ledger.load();
    final before = storage.data;
    final emptyBackup = LedgerSnapshot.fromBackup(
      (const LedgerSnapshot(
        accounts: [],
        entries: [],
        budgets: [],
        hidden: false,
      )).toBackup(),
    );
    storage.failWrites = true;
    await expectLater(
      ledger.restoreBackup(emptyBackup),
      throwsA(isA<LedgerException>()),
    );
    expect(ledger.accounts, hasLength(3));
    expect(storage.data, before);
    storage.failWrites = false;
    await ledger.restoreBackup(emptyBackup);
    expect(ledger.accounts, isEmpty);
    ledger.dispose();
  });

  testWidgets('income can be excluded and later start a pay period', (
    tester,
  ) async {
    final storage = populatedStorage();
    final ledger = Ledger(storage, clock: () => testNow);
    await launch(tester, ledger);
    final baseline = ledger.cashFlow(ledger.reportingPeriods.last);
    final account = ledger.account('monzo')!;
    final balance = ledger.balance(account);

    await tap(tester, find.byTooltip('Add transaction'));
    await tap(tester, find.text('Income'));
    await tester.enterText(find.widgetWithText(TextFormField, '0.00'), '25.00');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'e.g. Salary'),
      'Reimbursed travel',
    );
    await tap(tester, find.text('Choose category'));
    await tap(tester, find.text('Refunds'));
    final option = find.widgetWithText(
      SwitchListTile,
      'Include in net cash flow',
    );
    final paydayOption = find.widgetWithText(
      SwitchListTile,
      'Start new pay period',
    );
    expect(tester.widget<SwitchListTile>(option).value, isTrue);
    expect(tester.widget<SwitchListTile>(paydayOption).value, isFalse);
    await tap(tester, option);
    await tap(tester, find.text('Save Income'));

    final entry = ledger.entries.firstWhere(
      (entry) => entry.name == 'Reimbursed travel',
    );
    final flow = ledger.cashFlow(ledger.reportingPeriods.last);
    expect(entry.includeInCashFlow, isFalse);
    expect(flow.income, baseline.income);
    expect(flow.excludedIncome, 2500);
    expect(flow.trend, baseline.trend);
    expect(find.text('−£482.65'), findsOneWidget);
    expect(ledger.balance(account), balance + 2500);
    expect(
      ledger.activity(DateSpan.month(testNow), accountId: account.id).income,
      2500,
    );
    final backup = LedgerSnapshot.fromBackup(ledger.exportBackup());
    expect(
      backup.entries
          .firstWhere((item) => item.id == entry.id)
          .includeInCashFlow,
      isFalse,
    );

    final reopened = Ledger(storage, clock: () => testNow);
    await reopened.load();
    expect(reopened.entry(entry.id)?.includeInCashFlow, isFalse);
    reopened.dispose();

    await tap(tester, find.text('Reimbursed travel'));
    expect(find.text('Excluded'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 3));
    await tester.scrollUntilVisible(find.text('Edit Transaction'), 180);
    await tester.pumpAndSettle();
    await tap(tester, find.text('Edit Transaction'));
    expect(tester.widget<SwitchListTile>(option).value, isFalse);
    await tap(tester, option);
    await tap(tester, find.text('Save Changes'));

    expect(
      ledger.cashFlow(ledger.reportingPeriods.last).income,
      baseline.income + 2500,
    );
    expect(ledger.balance(account), balance + 2500);
    expect(find.text('Included'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 3));
    await tester.scrollUntilVisible(find.text('Edit Transaction'), 180);
    await tap(tester, find.text('Edit Transaction'));
    await tap(tester, paydayOption);
    await tap(tester, find.text('Save Changes'));
    expect(ledger.entry(entry.id)?.startsPayPeriod, isTrue);
    expect(ledger.reportingPeriods.last.start, localDay(testNow));
    expect(find.text('Starts on this date'), findsOneWidget);
  });

  test(
    'recorded paydays split cash flow and budgets across irregular dates',
    () async {
      final storage = MemoryStorage()
        ..data = jsonEncode(
          LedgerSnapshot(
            accounts: demoLedger(testNow).accounts,
            entries: [],
            budgets: [],
            hidden: false,
          ).toJson(),
        );
      final now = DateTime(2027, 1, 17, 12);
      final ledger = Ledger(storage, clock: () => now);
      await ledger.load();
      addTearDown(ledger.dispose);

      Entry income(
        String id,
        DateTime date, {
        bool payday = true,
        bool count = true,
      }) => Entry(
        id: id,
        type: EntryType.income,
        name: id,
        amount: 10000,
        accountId: 'monzo',
        category: Category.salary,
        date: date,
        includeInCashFlow: count,
        startsPayPeriod: payday,
      );
      Future<void> spend(String id, DateTime date, int amount) =>
          ledger.putEntry(
            Entry(
              id: id,
              type: EntryType.expense,
              name: id,
              amount: amount,
              accountId: 'monzo',
              date: date,
              items: [PurchaseItem(id, amount, 1, Category.groceries)],
            ),
          );

      await spend('before', DateTime(2026, 11, 2), 700);
      await spend('fallback', DateTime(2026, 12, 21), 100);
      await spend('first day', DateTime(2026, 12, 28, 8), 200);
      await spend('year crossed', DateTime(2027, 1, 3), 300);
      await spend('second day', DateTime(2027, 1, 14, 8), 400);
      expect(ledger.reportingPeriods.last.start, DateTime(2027, 1));
      await ledger.putEntry(
        income('ordinary', DateTime(2027, 1, 5), payday: false),
      );
      await ledger.putEntry(income('first', DateTime(2026, 12, 28, 9)));
      await ledger.putEntry(
        income('second', DateTime(2027, 1, 14, 9), count: false),
      );
      await ledger.putEntry(income('extra', DateTime(2027, 1, 14, 11)));
      final periods = ledger.reportingPeriods;
      expect(periods.map((period) => period.start), [
        DateTime(2026, 11),
        DateTime(2026, 12),
        DateTime(2026, 12, 28),
        DateTime(2027, 1, 14),
      ]);
      expect(periods[1].lastDay, DateTime(2026, 12, 27));
      expect(periods[2].lastDay, DateTime(2027, 1, 13));
      expect(periods.last.lastDay, localDay(now));
      final budget = Budget.fromJson({
        'id': 'old-monthly',
        'limit': 1500,
        'period': 'monthly',
        'category': 'groceries',
      });
      await ledger.putBudget(budget);
      expect(ledger.budgetUsage(budget, periods[1].lastDay), 100);
      expect(ledger.budgetUsage(budget, periods[2].lastDay), 500);
      expect(ledger.budgetUsage(budget, now), 400);
      const weekly = Budget('week', 1500, BudgetPeriod.weekly);
      const yearly = Budget('year', 1500, BudgetPeriod.yearly);
      expect(ledger.budgetSpan(weekly, now).start, DateTime(2027, 1, 11));
      expect(ledger.budgetSpan(yearly, now).start, DateTime(2027));
      expect(ledger.cashFlow(periods[2]).trend.last, 19500);
      final cash = ledger.cashFlow(periods.last);
      expect(cash.income, 10000);
      expect(cash.excludedIncome, 10000);
      expect(cash.trend, [0, 9600, 9600, 9600, 9600]);

      final restored = Ledger(MemoryStorage(), clock: () => now);
      addTearDown(restored.dispose);
      await restored.restoreBackup(
        LedgerSnapshot.fromBackup(ledger.exportBackup()),
      );
      expect(restored.entry('second')?.startsPayPeriod, isTrue);
      expect(restored.entry('ordinary')?.startsPayPeriod, isFalse);
      expect(restored.budgetUsage(restored.budget(budget.id)!, now), 400);
      await restored.deleteEntry('extra');
      expect(restored.reportingPeriods.last.start, DateTime(2027, 1, 14));
      await restored.putEntry(income('second', DateTime(2027, 1, 16)));
      expect(restored.reportingPeriods.last.start, DateTime(2027, 1, 16));
      await restored.putEntry(
        income('second', DateTime(2027, 1, 16), payday: false),
      );
      expect(restored.reportingPeriods.last.start, DateTime(2026, 12, 28));
      expect(restored.budgetUsage(budget, now), 900);
    },
  );

  test('only the requested expense categories are selectable', () {
    const categories = [
      Category.supermarketFood,
      Category.utility,
      Category.car,
      Category.consumables,
      Category.longTermItems,
      Category.pocketMoney,
      Category.other,
      Category.eatingOut,
    ];
    expect(Category.forType(EntryType.expense), unorderedEquals(categories));
    expect(
      Category.forType(EntryType.income)
          .toSet()
          .intersection(categories.toSet()),
      isEmpty,
    );
    expect(Category.named('other').label, 'Sundry');
    expect(Category.named('eatingOut').label, 'Dine Out');
  });

  test('GBP input validates grouping and preserves exact pennies', () {
    expect(parseMoney('£2,450.05'), 245005);
    expect(parseMoney('−£0.01', signed: true), -1);
    expect(parseMoney('.25'), 25);
    expect(parseMoney('2,45.05'), isNull);
    expect(parseMoney('0.001'), isNull);
    expect(parseMoney('-1.00'), isNull);
    expect(money(-123456789), '−£1,234,567.89');
  });
}
