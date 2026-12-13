import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ChangeNotifier;

import 'ledger_snapshot.dart';
import 'models.dart';
import 'storage.dart';

class LedgerException implements Exception {
  const LedgerException(this.message);
  final String message;
}

class Ledger extends ChangeNotifier {
  Ledger(this._storage, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now {
    _displayDay = localDay(now);
  }

  final LedgerStorage _storage;
  final DateTime Function() _clock;
  List<Account> _accounts = [];
  List<Entry> _entries = [];
  List<Entry>? _sortedEntries;
  List<DateSpan>? _periods;
  DateTime? _periodsDay;
  List<Budget> _budgets = [];
  List<Category> _categories = [];
  bool _hidden = false;
  bool _disposed = false;
  late DateTime _displayDay;
  Future<void> _pending = Future.value();

  DateTime get now => _clock();
  bool get hidden => _hidden;
  List<Account> get accounts => List.unmodifiable(_accounts);
  List<Account> get activeAccounts =>
      _accounts.where((account) => !account.archived).toList();
  List<Budget> get budgets => List.unmodifiable(_budgets);
  List<Category> get customCategories => List.unmodifiable(_categories);
  List<Entry> get entries => _sortedEntries ??= List.unmodifiable(
    [..._entries]..sort((a, b) => b.date.compareTo(a.date)),
  );
  List<Account> get includedAccounts =>
      activeAccounts.where((account) => account.included).toList();
  int get totalBalance =>
      includedAccounts.fold(0, (sum, account) => sum + balance(account));
  String newId() {
    final random = Random.secure();
    return '${now.microsecondsSinceEpoch.toRadixString(36)}-${random.nextInt(1 << 30).toRadixString(36)}';
  }

  Account? account(String? id) =>
      _accounts.where((item) => item.id == id).firstOrNull;
  String accountName(String? id) => account(id)?.name ?? 'Unknown account';
  Entry? entry(String id) =>
      _entries.where((item) => item.id == id).firstOrNull;
  Budget? budget(String id) =>
      _budgets.where((item) => item.id == id).firstOrNull;

  void refreshDate() {
    final today = localDay(now);
    if (_disposed || _displayDay == today) return;
    _displayDay = today;
    notifyListeners();
  }

  Future<void> load() async {
    final source = await _storage.read();
    if (_disposed) return;
    if (source != null) {
      _applySnapshot(
        LedgerSnapshot.fromJson(jsonDecode(source) as Map<String, dynamic>),
      );
    }
    notifyListeners();
  }

  Future<void> _save({
    List<Account>? accounts,
    List<Entry>? entries,
    List<Budget>? budgets,
    List<Category>? categories,
    bool? hidden,
  }) async {
    final snapshot = LedgerSnapshot(
      accounts: accounts ?? _accounts,
      entries: entries ?? _entries,
      budgets: budgets ?? _budgets,
      categories: categories ?? _categories,
      hidden: hidden ?? _hidden,
    );
    try {
      await _storage.write(jsonEncode(snapshot.toJson()));
    } on LedgerStorageException catch (error) {
      throw LedgerException(error.message);
    } catch (_) {
      throw const LedgerException(
        'Your changes could not be saved. Try again.',
      );
    }
    _applySnapshot(snapshot);
    if (!_disposed) notifyListeners();
  }

  void _applySnapshot(LedgerSnapshot snapshot) {
    _accounts = snapshot.accounts;
    if (!identical(_entries, snapshot.entries)) {
      _sortedEntries = null;
      _periods = null;
    }
    _entries = snapshot.entries;
    _budgets = snapshot.budgets;
    _categories = snapshot.categories;
    _hidden = snapshot.hidden;
  }

  LedgerSnapshot get snapshot => LedgerSnapshot(
    accounts: _accounts,
    entries: _entries,
    budgets: _budgets,
    categories: _categories,
    hidden: _hidden,
  );

  Uint8List exportBackup() => snapshot.toBackup();

  Future<void> restoreBackup(LedgerSnapshot backup) => _serial(() {
    final current = now;
    if (backup.entries.any((entry) => entry.date.isAfter(current))) {
      throw const LedgerException(
        'This backup contains a transaction dated in the future. Check your device clock and time zone.',
      );
    }
    return _save(
      accounts: backup.accounts,
      entries: backup.entries,
      budgets: backup.budgets,
      categories: backup.categories,
      hidden: backup.hidden,
    );
  });

  Future<void> _serial(Future<void> Function() action) {
    final result = _pending.then((_) => action());
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> togglePrivacy() => _serial(() => _save(hidden: !_hidden));

  Future<void> putAccount(Account value) => _serial(() {
    if (value.name.trim().isEmpty || value.opening.abs() > maximumAmount) {
      throw const LedgerException(
        'Enter an account name and a valid opening balance.',
      );
    }
    if (_accounts.any(
      (item) =>
          item.id != value.id &&
          item.name.toLowerCase() == value.name.toLowerCase(),
    )) {
      throw const LedgerException('An account with this name already exists.');
    }
    return _save(
      accounts: _replace(_accounts, value, (item) => item.id == value.id),
    );
  });

  Future<void> setArchived(String id, bool archived) => _serial(() {
    final current = account(id);
    if (current == null) {
      throw const LedgerException('This account could not be found.');
    }
    return _save(
      accounts: _replace(
        _accounts,
        current.withStatus(archived: archived),
        (item) => item.id == id,
      ),
    );
  });

  Future<void> reorderAccounts(List<String> ids, {required bool archived}) =>
      _serial(() {
        final group = {
          for (final account in _accounts)
            if (account.archived == archived) account.id: account,
        };
        if (ids.length != group.length ||
            ids.toSet().length != ids.length ||
            !ids.every(group.containsKey)) {
          throw const LedgerException(
            'The accounts changed. Try reordering again.',
          );
        }
        var next = 0;
        return _save(
          accounts: [
            for (final account in _accounts)
              account.archived == archived ? group[ids[next++]]! : account,
          ],
        );
      });

  Future<void> adjust(String id, int newBalance, String reason) => _serial(() {
    final current = account(id);
    if (current == null || current.archived) {
      throw const LedgerException('Select an active account to adjust.');
    }
    final change = newBalance - balance(current);
    if (change == 0) {
      throw const LedgerException(
        'Enter a balance different from the current balance.',
      );
    }
    if (newBalance.abs() > maximumAmount || reason.trim().isEmpty) {
      throw const LedgerException(
        'Enter a valid balance and a reason for the adjustment.',
      );
    }
    final adjustment = Entry(
      id: newId(),
      type: EntryType.adjustment,
      name: 'Balance adjustment',
      amount: change,
      accountId: id,
      date: now,
      notes: reason.trim(),
    );
    return _save(entries: [..._entries, adjustment]);
  });

  Future<void> putEntry(Entry value) => _serial(() {
    final previous = entry(value.id);
    if (value.startsPayPeriod && value.type != EntryType.income) {
      throw const LedgerException('Only income can start a new pay period.');
    }
    if (value.type == EntryType.adjustment) {
      if (previous?.type != EntryType.adjustment ||
          value.amount == 0 ||
          value.accountId != previous?.accountId ||
          value.date != previous?.date ||
          value.notes.trim().isEmpty) {
        throw const LedgerException(
          'Enter a non-zero adjustment and a reason.',
        );
      }
      return _save(
        entries: _replace(_entries, value, (item) => item.id == value.id),
      );
    }
    value = _withKnownCategories(value, previous);
    if (value.amount <= 0 || value.amount > maximumAmount) {
      throw const LedgerException('Enter an amount greater than zero.');
    }
    if (value.name.trim().isEmpty) {
      throw const LedgerException('Enter a description.');
    }
    _validateAccount(value.accountId, previous);
    if (value.type == EntryType.transfer) {
      if (value.destinationId == value.accountId) {
        throw const LedgerException('Choose a different destination account.');
      }
      _validateAccount(value.destinationId, previous);
    } else if (value.type == EntryType.income &&
        value.category?.isExpense != false) {
      throw const LedgerException('Choose a category for this transaction.');
    }
    if (value.date.isAfter(now)) {
      throw const LedgerException('Choose a date and time up to now.');
    }
    if (value.type != EntryType.expense && value.items.isNotEmpty) {
      throw const LedgerException('Itemised purchases belong to expenses.');
    }
    if (value.items.any(
      (item) =>
          item.name.trim().isEmpty ||
          item.unitPrice <= 0 ||
          item.unitPrice > maximumAmount ||
          item.quantity < 1 ||
          item.quantity > 9999 ||
          item.category?.isExpense != true,
    )) {
      throw const LedgerException(
        'Check every item’s name, price, quantity and category.',
      );
    }
    if (value.type == EntryType.expense) {
      if (value.category != null) {
        throw const LedgerException('Choose a category for each item.');
      }
      var remaining = value.amount;
      for (final item in value.items) {
        remaining -= item.total;
        if (remaining < 0) break;
      }
      if (remaining != 0) {
        throw const LedgerException('The expense total must match its items.');
      }
    }
    return _save(
      entries: _replace(_entries, value, (item) => item.id == value.id),
    );
  });

  /// Swaps in the ledger's current copy of each custom category. Rejects
  /// categories that were deleted, or archived unless the entry already used them.
  Entry _withKnownCategories(Entry value, Entry? previous) {
    final used = {
      ?previous?.category,
      for (final item in previous?.items ?? const <PurchaseItem>[])
        ?item.category,
    };
    return value.withCategories((category) {
      if (!category.isCustom) return category;
      final current = _categories
          .where((item) => item.id == category.id)
          .firstOrNull;
      if (current == null || (current.isRetired && !used.contains(current))) {
        throw const LedgerException('Choose an active category.');
      }
      return current;
    });
  }

  void _validateAccount(String? id, Entry? previous) {
    final selected = account(id);
    if (selected == null ||
        (selected.archived && previous?.involves(selected.id) != true)) {
      throw const LedgerException(
        'Choose an active account for this transaction.',
      );
    }
  }

  Future<void> deleteEntry(String id) => _serial(
    () => _save(entries: _entries.where((item) => item.id != id).toList()),
  );

  Future<void> putBudget(Budget value) => _serial(() {
    if (value.limit <= 0 || value.limit > maximumAmount) {
      throw const LedgerException('Enter a budget amount greater than zero.');
    }
    if (value.category?.isExpense == false) {
      throw const LedgerException('Choose a spending category.');
    }
    final chosen = value.category;
    if (chosen != null && chosen.isCustom) {
      final current = _categories
          .where((item) => item.id == chosen.id)
          .firstOrNull;
      if (current == null ||
          (current.isRetired && budget(value.id)?.category != current)) {
        throw const LedgerException('Choose an active category.');
      }
      value = Budget(value.id, value.limit, value.period, current);
    }
    if (_budgets.any(
      (item) =>
          item.id != value.id &&
          item.category == value.category &&
          item.period == value.period,
    )) {
      throw const LedgerException(
        'A goal already exists for this category and period.',
      );
    }
    return _save(
      budgets: _replace(_budgets, value, (item) => item.id == value.id),
    );
  });

  Future<void> deleteBudget(String id) => _serial(
    () => _save(budgets: _budgets.where((item) => item.id != id).toList()),
  );

  Category? categoryById(String id) => Category.isBuiltInId(id)
      ? Category.named(id)
      : _categories.where((item) => item.id == id).firstOrNull;

  /// Categories offered when adding a transaction or goal of [type].
  List<Category> categoriesFor(EntryType type) => [
    ...Category.forType(type),
    ..._categories.where(
      (item) =>
          !item.isRetired && item.isExpense == (type == EntryType.expense),
    ),
  ];

  /// Categories offered when filtering the history of every transaction type.
  List<Category> get filterCategories => [
    for (final category in Category.builtIn)
      if (!category.isRetired) category,
    for (final category in _categories)
      if (!category.isRetired || categoryInUse(category)) category,
  ];

  bool categoryInUse(Category category) =>
      _budgets.any((item) => item.category == category) ||
      _entries.any(
        (entry) =>
            entry.category == category ||
            entry.items.any((item) => item.category == category),
      );

  Future<void> putCategory(Category value) => _serial(() {
    final name = value.label.trim();
    if (!value.isCustom || value.id.isEmpty || Category.isBuiltInId(value.id)) {
      throw const LedgerException('This category could not be saved.');
    }
    if (name.isEmpty || name.length > LedgerSnapshot.maxCategoryNameLength) {
      throw const LedgerException(
        'Enter a category name of up to ${LedgerSnapshot.maxCategoryNameLength} characters.',
      );
    }
    final previous = _categories
        .where((item) => item.id == value.id)
        .firstOrNull;
    if (previous != null && previous.isExpense != value.isExpense) {
      throw const LedgerException('A category’s type can’t be changed.');
    }
    final lower = name.toLowerCase();
    if ([
      ..._categories.where((item) => item.id != value.id),
      ...Category.builtIn.where((item) => !item.isRetired),
    ].any(
      (item) =>
          item.isExpense == value.isExpense &&
          item.label.toLowerCase() == lower,
    )) {
      throw const LedgerException('A category with this name already exists.');
    }
    final saved = value.copyWith(label: name);
    Category? swap(Category category) =>
        category.id == saved.id ? saved : category;
    return _save(
      categories: _replace(_categories, saved, (item) => item.id == saved.id),
      entries: previous == null
          ? null
          : [for (final entry in _entries) entry.withCategories(swap)],
      budgets: previous == null
          ? null
          : [
              for (final item in _budgets)
                Budget(
                  item.id,
                  item.limit,
                  item.period,
                  item.category == null ? null : swap(item.category!),
                ),
            ],
    );
  });

  Future<void> deleteCategory(String id) => _serial(() {
    final current = _categories.where((item) => item.id == id).firstOrNull;
    if (current == null) {
      throw const LedgerException('This category could not be found.');
    }
    if (categoryInUse(current)) {
      throw const LedgerException(
        'This category is used by transactions or goals. Archive it instead.',
      );
    }
    return _save(
      categories: _categories.where((item) => item.id != id).toList(),
    );
  });

  int balance(Account account, {DateTime? before}) {
    final opening = before == null || account.opened.isBefore(before)
        ? account.opening
        : 0;
    return _entries.fold(
      opening,
      (sum, entry) => before == null || entry.date.isBefore(before)
          ? sum + entry.impact(account.id)
          : sum,
    );
  }

  int combinedChange(DateSpan span) => includedAccounts.fold(
    0,
    (sum, account) =>
        sum +
        balance(account, before: span.end) -
        balance(account, before: span.start),
  );

  Iterable<Entry> inSpan(DateSpan span, {String? accountId}) => _entries.where(
    (entry) =>
        span.contains(entry.date) &&
        (accountId == null || entry.involves(accountId)),
  );

  List<DateSpan> get reportingPeriods {
    final today = localDay(now);
    if (_periods == null || _periodsDay != today) {
      _periods = List.unmodifiable(_buildReportingPeriods());
      _periodsDay = today;
    }
    return _periods!;
  }

  List<DateSpan> _buildReportingPeriods() {
    final current = now;
    final today = localDay(current);
    var firstDay = today;
    final paydays = <DateTime>{};
    for (final entry in _entries) {
      if (entry.date.isAfter(current)) continue;
      final day = localDay(entry.date);
      if (day.isBefore(firstDay)) firstDay = day;
      if (entry.type == EntryType.income && entry.startsPayPeriod) {
        paydays.add(day);
      }
    }
    final orderedPaydays = paydays.toList()..sort();
    final calendarLimit =
        orderedPaydays.firstOrNull ?? DateTime(today.year, today.month + 1);
    final boundaries = [
      for (
        var month = DateTime(firstDay.year, firstDay.month);
        month.isBefore(calendarLimit);
        month = DateTime(month.year, month.month + 1)
      )
        month,
      ...orderedPaydays,
      DateTime(today.year, today.month, today.day + 1),
    ];
    return [
      for (var i = 0; i < boundaries.length - 1; i++)
        DateSpan(boundaries[i], boundaries[i + 1]),
    ];
  }

  DateSpan reportingPeriod(DateTime reference) {
    final periods = reportingPeriods;
    return periods.where((period) => period.contains(reference)).firstOrNull ??
        (reference.isBefore(periods.first.start)
            ? DateSpan.month(reference.toLocal())
            : periods.last);
  }

  ({int income, int expenses, int excludedIncome, List<int> trend}) cashFlow(
    DateSpan span,
  ) {
    // UTC calendar dates give day offsets even across daylight-saving changes.
    int dayNumber(DateTime date) {
      final local = date.toLocal();
      return DateTime.utc(
            local.year,
            local.month,
            local.day,
          ).millisecondsSinceEpoch ~/
          Duration.millisecondsPerDay;
    }

    final startDay = dayNumber(span.start);
    final daily = List<int>.filled(dayNumber(span.end) - startDay, 0);
    var income = 0;
    var expenses = 0;
    var excludedIncome = 0;
    for (final entry in inSpan(span)) {
      final dayIndex = dayNumber(entry.date) - startDay;
      switch (entry.type) {
        case EntryType.income when entry.includeInCashFlow:
          income += entry.amount;
          daily[dayIndex] += entry.amount;
        case EntryType.income:
          excludedIncome += entry.amount;
        case EntryType.expense:
          expenses += entry.amount;
          daily[dayIndex] -= entry.amount;
        case EntryType.transfer || EntryType.adjustment:
          break;
      }
    }
    final trend = [0];
    for (final value in daily) {
      trend.add(trend.last + value);
    }
    return (
      income: income,
      expenses: expenses,
      excludedIncome: excludedIncome,
      trend: trend,
    );
  }

  ({
    int income,
    int expenses,
    int transfersIn,
    int transfersOut,
    int adjustments,
  })
  activity(DateSpan span, {String? accountId}) {
    var income = 0;
    var expenses = 0;
    var transfersIn = 0;
    var transfersOut = 0;
    var adjustments = 0;
    for (final entry in inSpan(span, accountId: accountId)) {
      switch (entry.type) {
        case EntryType.income:
          income += entry.amount;
        case EntryType.expense:
          expenses += entry.amount;
        case EntryType.transfer:
          if (accountId == null) continue;
          if (entry.accountId == accountId) transfersOut += entry.amount;
          if (entry.destinationId == accountId) transfersIn += entry.amount;
        case EntryType.adjustment:
          adjustments += entry.amount;
      }
    }
    return (
      income: income,
      expenses: expenses,
      transfersIn: transfersIn,
      transfersOut: transfersOut,
      adjustments: adjustments,
    );
  }

  int spending(DateSpan span, {Category? category, String? accountId}) =>
      inSpan(span, accountId: accountId).fold(
        0,
        (sum, entry) =>
            sum +
            (entry.type != EntryType.expense
                ? 0
                : category == null
                ? entry.amount
                : entry.allocations[category] ?? 0),
      );

  Map<Category, int> breakdown(DateSpan span) {
    final totals = <Category, int>{};
    for (final entry in inSpan(span)) {
      for (final allocation in entry.allocations.entries) {
        totals.update(
          allocation.key,
          (sum) => sum + allocation.value,
          ifAbsent: () => allocation.value,
        );
      }
    }
    final sorted = totals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Map.fromEntries(sorted);
  }

  DateSpan budgetSpan(Budget budget, DateTime reference) =>
      budget.period == BudgetPeriod.monthly
      ? reportingPeriod(reference)
      : budget.period.span(reference);

  int budgetUsage(Budget budget, DateTime reference) =>
      spending(budgetSpan(budget, reference), category: budget.category);

  Budget? preferredBudget(Category? category) {
    final matches = _budgets.where((item) => item.category == category);
    return matches
            .where((item) => item.period == BudgetPeriod.monthly)
            .firstOrNull ??
        matches.firstOrNull;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

List<T> _replace<T>(List<T> items, T value, bool Function(T) matches) {
  final index = items.indexWhere(matches);
  if (index < 0) return [...items, value];
  return [...items]..[index] = value;
}
