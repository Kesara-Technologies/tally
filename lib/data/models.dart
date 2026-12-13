enum EntryType {
  expense('Expense'),
  income('Income'),
  transfer('Transfer'),
  adjustment('Balance adjustment');

  const EntryType(this.label);
  final String label;
}

/// Icons a custom category can use. Names are stored in ledger and backup files.
enum CategoryIcon {
  tag,
  cart,
  pets,
  travel,
  fitness,
  dining,
  movie,
  school,
  home,
  health,
  gift,
  savings,
  work,
  child,
  tools,
  music,
}

/// Looks up a category by the id stored in a ledger or backup file.
typedef CategoryLookup = Category Function(String id);

/// A spending or income category.
///
/// Built-in categories keep the ids the original enum stored, so older ledgers
/// load unchanged. Custom categories are created by the user and saved with
/// the ledger. Two categories are equal when their ids match.
final class Category {
  const Category._(
    this.id,
    this.label, {
    required this.isExpense,
    this.isRetired = false,
  }) : icon = null,
       colour = null;

  const Category.custom({
    required this.id,
    required this.label,
    required this.isExpense,
    required CategoryIcon this.icon,
    required int this.colour,
    this.isRetired = false,
  });

  factory Category.fromJson(Map<String, dynamic> data) => Category.custom(
    id: data['id'] as String,
    label: data['name'] as String,
    isExpense: switch (data['type'] as String) {
      'expense' => true,
      'income' => false,
      _ => throw const FormatException('Unknown category type'),
    },
    icon: CategoryIcon.values.byName(data['icon'] as String),
    colour: data['colour'] as int,
    isRetired: data['archived'] as bool? ?? false,
  );

  // Ids and order are stored in ledger files: never rename or reorder.
  static const groceries = Category._(
    'groceries',
    'Groceries',
    isExpense: true,
    isRetired: true,
  );
  static const eatingOut = Category._('eatingOut', 'Dine Out', isExpense: true);
  static const shopping = Category._(
    'shopping',
    'Shopping',
    isExpense: true,
    isRetired: true,
  );
  static const transport = Category._(
    'transport',
    'Transport',
    isExpense: true,
    isRetired: true,
  );
  static const bills = Category._(
    'bills',
    'Bills',
    isExpense: true,
    isRetired: true,
  );
  static const entertainment = Category._(
    'entertainment',
    'Entertainment',
    isExpense: true,
    isRetired: true,
  );
  static const subscriptions = Category._(
    'subscriptions',
    'Subscriptions',
    isExpense: true,
    isRetired: true,
  );
  static const health = Category._(
    'health',
    'Health',
    isExpense: true,
    isRetired: true,
  );
  static const education = Category._(
    'education',
    'Education',
    isExpense: true,
    isRetired: true,
  );
  static const household = Category._(
    'household',
    'Household',
    isExpense: true,
    isRetired: true,
  );
  static const supermarketFood = Category._(
    'supermarketFood',
    'Supermarket Food',
    isExpense: true,
  );
  static const utility = Category._('utility', 'Utility', isExpense: true);
  static const car = Category._('car', 'Car', isExpense: true);
  static const consumables = Category._(
    'consumables',
    'Consumables',
    isExpense: true,
  );
  static const longTermItems = Category._(
    'longTermItems',
    'Long Term Items',
    isExpense: true,
  );
  static const pocketMoney = Category._(
    'pocketMoney',
    'Pocket Money',
    isExpense: true,
  );
  static const other = Category._('other', 'Sundry', isExpense: true);
  static const salary = Category._('salary', 'Salary', isExpense: false);
  static const freelance = Category._(
    'freelance',
    'Freelance',
    isExpense: false,
  );
  static const business = Category._('business', 'Business', isExpense: false);
  static const gifts = Category._('gifts', 'Gifts', isExpense: false);
  static const refunds = Category._('refunds', 'Refunds', isExpense: false);
  static const interest = Category._('interest', 'Interest', isExpense: false);
  static const otherIncome = Category._(
    'otherIncome',
    'Other Income',
    isExpense: false,
  );

  static const builtIn = <Category>[
    groceries,
    eatingOut,
    shopping,
    transport,
    bills,
    entertainment,
    subscriptions,
    health,
    education,
    household,
    supermarketFood,
    utility,
    car,
    consumables,
    longTermItems,
    pocketMoney,
    other,
    salary,
    freelance,
    business,
    gifts,
    refunds,
    interest,
    otherIncome,
  ];
  static final _builtInById = {
    for (final category in builtIn) category.id: category,
  };

  /// The built-in category with this id. Custom categories need a ledger.
  static Category named(String id) =>
      _builtInById[id] ?? (throw const FormatException('Unknown category'));
  static bool isBuiltInId(String id) => _builtInById.containsKey(id);

  /// Built-in categories offered when adding a transaction of [type].
  static List<Category> forType(EntryType type) => builtIn
      .where(
        (category) =>
            !category.isRetired &&
            category.isExpense == (type == EntryType.expense),
      )
      .toList();

  final String id;
  final String label;
  final bool isExpense;

  /// Hidden from pickers, but still shown on the entries that use it.
  final bool isRetired;

  /// Set only on custom categories.
  final CategoryIcon? icon;
  final int? colour;

  bool get isCustom => icon != null;

  Category copyWith({
    String? label,
    CategoryIcon? icon,
    int? colour,
    bool? isRetired,
  }) => Category.custom(
    id: id,
    label: label ?? this.label,
    isExpense: isExpense,
    icon: icon ?? this.icon!,
    colour: colour ?? this.colour!,
    isRetired: isRetired ?? this.isRetired,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': label,
    'type': isExpense ? 'expense' : 'income',
    'icon': icon!.name,
    'colour': colour,
    'archived': isRetired,
  };

  @override
  bool operator ==(Object other) => other is Category && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Category($id)';
}

enum AccountType {
  current('Current account'),
  savings('Savings account'),
  cash('Cash'),
  credit('Credit card'),
  prepaid('Prepaid card'),
  investment('Investment account'),
  other('Other');

  const AccountType(this.label);
  final String label;
}

enum AccountIcon { wallet, bank, savings, card, cash, investment }

enum BudgetPeriod {
  weekly('Weekly', 'week'),
  // Keep the stored name so older ledger and backup files still load.
  monthly('Pay period', 'pay period'),
  yearly('Yearly', 'year');

  const BudgetPeriod(this.label, this.unit);
  final String label;
  final String unit;

  DateSpan span(DateTime date) => switch (this) {
    weekly => DateSpan(
      DateTime(date.year, date.month, date.day - date.weekday + 1),
      DateTime(date.year, date.month, date.day - date.weekday + 8),
    ),
    monthly => DateSpan.month(date),
    yearly => DateSpan(DateTime(date.year), DateTime(date.year + 1)),
  };
}

class DateSpan {
  const DateSpan(this.start, this.end);
  factory DateSpan.month(DateTime date) => DateSpan(
    DateTime(date.year, date.month),
    DateTime(date.year, date.month + 1),
  );

  final DateTime start;
  final DateTime end;
  DateTime get lastDay => DateTime(end.year, end.month, end.day - 1);
  bool contains(DateTime date) => !date.isBefore(start) && date.isBefore(end);
}

class Account {
  const Account({
    required this.id,
    required this.name,
    required this.type,
    required this.opening,
    required this.opened,
    required this.colour,
    required this.icon,
    this.included = true,
    this.archived = false,
  });

  factory Account.fromJson(Map<String, dynamic> data) => Account(
    id: data['id'] as String,
    name: data['name'] as String,
    type: AccountType.values.byName(data['type'] as String),
    opening: data['opening'] as int,
    opened: DateTime.parse(data['opened'] as String),
    colour: data['colour'] as int,
    icon: AccountIcon.values.byName(data['icon'] as String),
    included: data['included'] as bool,
    archived: data['archived'] as bool,
  );

  final String id;
  final String name;
  final AccountType type;
  final int opening;
  final DateTime opened;
  final int colour;
  final AccountIcon icon;
  final bool included;
  final bool archived;

  Account withStatus({bool? archived, bool? included}) => Account(
    id: id,
    name: name,
    type: type,
    opening: opening,
    opened: opened,
    colour: colour,
    icon: icon,
    included: included ?? this.included,
    archived: archived ?? this.archived,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'type': type.name,
    'opening': opening,
    'opened': opened.toIso8601String(),
    'colour': colour,
    'icon': icon.name,
    'included': included,
    'archived': archived,
  };
}

class PurchaseItem {
  const PurchaseItem(this.name, this.unitPrice, this.quantity, [this.category]);

  factory PurchaseItem.fromJson(
    Map<String, dynamic> data, [
    CategoryLookup lookup = Category.named,
  ]) => PurchaseItem(
    data['name'] as String,
    data['price'] as int,
    data['quantity'] as int,
    data['category'] == null ? null : lookup(data['category'] as String),
  );

  final String name;
  final int unitPrice;
  final int quantity;
  final Category? category;
  int get total => unitPrice * quantity;

  Map<String, dynamic> toJson() => {
    'name': name,
    'price': unitPrice,
    'quantity': quantity,
    'category': category?.id,
  };
}

class Entry {
  const Entry({
    required this.id,
    required this.type,
    required this.name,
    required this.amount,
    required this.accountId,
    required this.date,
    this.destinationId,
    this.category,
    this.notes = '',
    this.items = const [],
    this.includeInCashFlow = true,
    this.startsPayPeriod = false,
  });

  factory Entry.fromJson(
    Map<String, dynamic> data, [
    CategoryLookup lookup = Category.named,
  ]) => Entry(
    id: data['id'] as String,
    type: EntryType.values.byName(data['type'] as String),
    name: data['name'] as String,
    amount: data['amount'] as int,
    accountId: data['account'] as String,
    destinationId: data['destination'] as String?,
    category: data['category'] == null
        ? null
        : lookup(data['category'] as String),
    date: DateTime.parse(data['date'] as String),
    notes: data['notes'] as String,
    includeInCashFlow: data['includeInCashFlow'] as bool? ?? true,
    startsPayPeriod: data['startsPayPeriod'] as bool? ?? false,
    items: (data['items'] as List)
        .cast<Map<String, dynamic>>()
        .map((item) => PurchaseItem.fromJson(item, lookup))
        .toList(),
  );

  final String id;
  final EntryType type;
  final String name;
  final int amount;
  final String accountId;
  final String? destinationId;
  final Category? category;
  final DateTime date;
  final String notes;
  final List<PurchaseItem> items;
  final bool includeInCashFlow;
  final bool startsPayPeriod;

  bool involves(String account) =>
      accountId == account || destinationId == account;

  int impact(String account) {
    if (destinationId == account && type == EntryType.transfer) return amount;
    if (accountId != account) return 0;
    return switch (type) {
      EntryType.expense || EntryType.transfer => -amount,
      EntryType.income || EntryType.adjustment => amount,
    };
  }

  /// A copy with every category replaced by [replace]'s answer.
  Entry withCategories(Category? Function(Category category) replace) => Entry(
    id: id,
    type: type,
    name: name,
    amount: amount,
    accountId: accountId,
    date: date,
    destinationId: destinationId,
    category: category == null ? null : replace(category!),
    notes: notes,
    items: [
      for (final item in items)
        PurchaseItem(
          item.name,
          item.unitPrice,
          item.quantity,
          item.category == null ? null : replace(item.category!),
        ),
    ],
    includeInCashFlow: includeInCashFlow,
    startsPayPeriod: startsPayPeriod,
  );

  int get itemSubtotal => items.fold(0, (sum, item) => sum + item.total);

  Map<Category, int> get allocations {
    if (type != EntryType.expense) return {};
    final parent = category;
    final totals = <Category, int>{};
    for (final item in items) {
      final key = item.category ?? parent;
      if (key == null) continue;
      totals.update(
        key,
        (total) => total + item.total,
        ifAbsent: () => item.total,
      );
    }
    final remainder = amount - itemSubtotal;
    if (parent != null && remainder > 0) {
      totals.update(
        parent,
        (total) => total + remainder,
        ifAbsent: () => remainder,
      );
    }
    return totals;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.name,
    'name': name,
    'amount': amount,
    'account': accountId,
    'destination': destinationId,
    'category': category?.id,
    'date': date.toIso8601String(),
    'notes': notes,
    'items': items.map((item) => item.toJson()).toList(),
    if (type == EntryType.income && !includeInCashFlow)
      'includeInCashFlow': false,
    if (startsPayPeriod) 'startsPayPeriod': true,
  };
}

class Budget {
  const Budget(this.id, this.limit, this.period, [this.category]);

  factory Budget.fromJson(
    Map<String, dynamic> data, [
    CategoryLookup lookup = Category.named,
  ]) => Budget(
    data['id'] as String,
    data['limit'] as int,
    BudgetPeriod.values.byName(data['period'] as String),
    data['category'] == null ? null : lookup(data['category'] as String),
  );

  final String id;
  final int limit;
  final BudgetPeriod period;
  final Category? category;

  String get name => category?.label ?? 'Overall spending';

  Map<String, dynamic> toJson() => {
    'id': id,
    'limit': limit,
    'period': period.name,
    'category': category?.id,
  };
}

const months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
const weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

String monthLabel(DateTime date) => '${months[date.month - 1]} ${date.year}';
String shortMonth(DateTime date) => months[date.month - 1].substring(0, 3);
String shortDate(DateTime date) => '${date.day} ${shortMonth(date)}';
String fullDate(DateTime date) => '${date.day} ${monthLabel(date)}';
DateTime localDay(DateTime date) {
  final local = date.toLocal();
  return DateTime(local.year, local.month, local.day);
}

String reportingDateRange(DateSpan span, {required bool current}) {
  final start = span.start;
  final last = span.lastDay;
  final firstLabel = start.year == last.year
      ? shortDate(start)
      : '${shortDate(start)} ${start.year}';
  final lastLabel = current ? 'Today' : '${shortDate(last)} ${last.year}';
  return current && start == last
      ? '$firstLabel ${start.year} · Today'
      : '$firstLabel – $lastLabel';
}

String timeLabel(DateTime date) =>
    '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';

bool sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

const maximumAmount = 99999999999;

int? parseMoney(String input, {bool signed = false}) {
  var text = input.trim().replaceAll('−', '-');
  var sign = 1;
  if (text.startsWith('-') || text.startsWith('+')) {
    if (!signed) return null;
    if (text.startsWith('-')) sign = -1;
    text = text.substring(1);
  }
  if (text.startsWith('£')) text = text.substring(1);
  if (!RegExp(r'^(?:\d+|\d{1,3}(?:,\d{3})+)(?:\.\d{0,2})?$|^\.\d{1,2}$')
      .hasMatch(text)) {
    return null;
  }
  final parts = text.replaceAll(',', '').split('.');
  final pounds = int.tryParse(parts.first.isEmpty ? '0' : parts.first);
  if (pounds == null || pounds > maximumAmount ~/ 100) return null;
  final pence = parts.length == 1 ? 0 : int.parse(parts.last.padRight(2, '0'));
  return sign * (pounds * 100 + pence);
}

String money(int amount, {bool plus = false}) {
  final value = amount.abs();
  final pounds = (value ~/ 100).toString();
  final grouped = StringBuffer();
  for (var index = 0; index < pounds.length; index++) {
    if (index > 0 && (pounds.length - index) % 3 == 0) grouped.write(',');
    grouped.write(pounds[index]);
  }
  final sign = amount < 0 ? '−' : (plus && amount > 0 ? '+' : '');
  return '$sign£$grouped.${(value % 100).toString().padLeft(2, '0')}';
}

String moneyInput(int amount) =>
    '${amount < 0 ? '-' : ''}${amount.abs() ~/ 100}.${(amount.abs() % 100).toString().padLeft(2, '0')}';

String percentage(double fraction) {
  final rounded = (fraction * 100).toStringAsFixed(1);
  return '${rounded.endsWith('.0') ? rounded.substring(0, rounded.length - 2) : rounded}%';
}
