import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/ledger.dart';
import '../data/ledger_snapshot.dart';
import '../data/models.dart';
import 'design.dart';

const categoryColours = <(String, int)>[
  ('Mint', 0xFF9FE6BC),
  ('Coral', 0xFFF38E90),
  ('Blue', 0xFF91BFFA),
  ('Indigo', 0xFFB2A6F7),
  ('Amber', 0xFFE5B479),
  ('Pink', 0xFFF1A8C0),
  ('Teal', 0xFF8ADAD5),
  ('Lilac', 0xFFD3A7F0),
];

/// Adds, edits, archives or deletes one custom category. Pops the saved
/// category, or null when it was deleted or the form was dismissed.
class CategoryForm extends StatefulWidget {
  const CategoryForm({super.key, this.existing, this.type});
  final Category? existing;

  /// Locks the type of a new category, such as when it is created from a picker.
  final EntryType? type;

  @override
  State<CategoryForm> createState() => _CategoryFormState();
}

class _CategoryFormState extends State<CategoryForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.label);
  late bool _isExpense =
      widget.existing?.isExpense ?? widget.type != EntryType.income;
  late CategoryIcon _icon = widget.existing?.icon ?? CategoryIcon.tag;
  late int _colour = widget.existing?.colour ?? categoryColours.first.$2;
  late bool _archived = widget.existing?.isRetired ?? false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = actionError(error);
        });
      }
    }
  }

  Future<void> _save(Ledger ledger) async {
    if (!_form.currentState!.validate()) return;
    await _run(() async {
      final id = widget.existing?.id ?? 'custom-${ledger.newId()}';
      await ledger.putCategory(
        Category.custom(
          id: id,
          label: _name.text,
          isExpense: _isExpense,
          icon: _icon,
          colour: _colour,
          isRetired: _archived,
        ),
      );
      if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
      Navigator.pop(context, ledger.categoryById(id));
      feedback(
        context,
        widget.existing == null ? 'Category added' : 'Category updated',
      );
    });
  }

  Future<void> _delete(Ledger ledger) async {
    final confirmed = await confirmAction(
      context,
      title: 'Delete this category?',
      message: '“${widget.existing!.label}” will be removed.',
      action: 'Delete category',
    );
    if (!confirmed || !mounted) return;
    await _run(() async {
      await ledger.deleteCategory(widget.existing!.id);
      if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
      Navigator.pop(context);
      feedback(context, 'Category deleted');
    });
  }

  @override
  Widget build(BuildContext context) {
    final ledger = LedgerScope.of(context);
    final existing = widget.existing;
    final colours = Theme.of(context).colorScheme;
    final canChooseType = existing == null && widget.type == null;
    final inUse = existing != null && ledger.categoryInUse(existing);
    return Subpage(
      title: existing == null ? 'New Category' : 'Edit Category',
      footer: PrimaryFooter(
        title: existing == null ? 'Add Category' : 'Save Changes',
        loading: _saving,
        onPressed: () => _save(ledger),
      ),
      child: Form(
        key: _form,
        child: FormScroll(
          children: [
            const Label('Name'),
            TextFormField(
              controller: _name,
              enabled: !_saving,
              autofocus: existing == null,
              textCapitalization: TextCapitalization.sentences,
              inputFormatters: [
                LengthLimitingTextInputFormatter(
                  LedgerSnapshot.maxCategoryNameLength,
                ),
              ],
              style: textStyle(16, weight: FontWeight.w700),
              decoration: const InputDecoration(hintText: 'Pets'),
              validator: (value) =>
                  (value ?? '').trim().isEmpty ? 'Enter a category name' : null,
            ),
            const SizedBox(height: 15),
            if (canChooseType) ...[
              const Label('Type'),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('Expense')),
                  ButtonSegment(value: false, label: Text('Income')),
                ],
                selected: {_isExpense},
                onSelectionChanged: _saving
                    ? null
                    : (value) => setState(() => _isExpense = value.first),
              ),
              const SizedBox(height: 15),
            ] else if (existing != null || widget.type != null) ...[
              Text(
                _isExpense ? 'Expense category' : 'Income category',
                style: textStyle(12, color: Palette.secondary),
              ),
              const SizedBox(height: 15),
            ],
            const Label('Colour'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (name, value) in categoryColours)
                  Semantics(
                    button: true,
                    selected: _colour == value,
                    label: name,
                    child: Tooltip(
                      message: name,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: _saving
                            ? null
                            : () => setState(() => _colour = value),
                        child: Container(
                          width: 44,
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: colours.surfaceContainer,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: _colour == value
                                  ? Color(value)
                                  : colours.outlineVariant,
                            ),
                          ),
                          child: Container(
                            width: 23,
                            height: 23,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: Color(value),
                              shape: BoxShape.circle,
                            ),
                            child: _colour == value
                                ? const Icon(
                                    Icons.check_rounded,
                                    color: Palette.base,
                                    size: 17,
                                  )
                                : null,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 15),
            const Label('Icon'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final icon in CategoryIcon.values)
                  Semantics(
                    button: true,
                    selected: _icon == icon,
                    label: icon.name,
                    child: Tooltip(
                      message: icon.name,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: _saving
                            ? null
                            : () => setState(() => _icon = icon),
                        child: Container(
                          width: 44,
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _icon == icon
                                ? Color(_colour).withValues(alpha: .18)
                                : colours.surfaceContainer,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: _icon == icon
                                  ? Color(_colour)
                                  : colours.outlineVariant,
                            ),
                          ),
                          child: Icon(
                            categorySymbol(icon),
                            size: 20,
                            color: _icon == icon
                                ? Color(_colour)
                                : Palette.secondary,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (existing != null) ...[
              const SizedBox(height: 15),
              Surface(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: SwitchListTile(
                  value: _archived,
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _archived = value),
                  title: Text(
                    'Archived',
                    style: textStyle(14, weight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'Hide from pickers. Past transactions keep it.',
                    style: textStyle(12, color: Palette.secondary),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              if (inUse)
                Text(
                  'Used by transactions or goals, so it can be archived but not deleted.',
                  style: textStyle(12, color: Palette.secondary, height: 1.35),
                )
              else
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _saving ? null : () => _delete(ledger),
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    label: const Text('Delete category'),
                    style: TextButton.styleFrom(
                      foregroundColor: Palette.expense,
                    ),
                  ),
                ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: textStyle(12, color: Palette.expense),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The Analysis tab's entry point to [CategoriesPage].
class CategoriesPanel extends StatelessWidget {
  const CategoriesPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final count = LedgerScope.of(context).customCategories.length;
    return Column(
      children: [
        const SectionTitle('Categories'),
        Surface(
          padding: EdgeInsets.zero,
          child: ListTile(
            onTap: () => openPage<void>(context, const CategoriesPage()),
            leading: Glyph(
              Icons.category_outlined,
              Theme.of(context).colorScheme.primary,
              size: 34,
              iconSize: 18,
            ),
            title: Text(
              'Custom categories',
              style: textStyle(14, weight: FontWeight.w700),
            ),
            subtitle: Text(
              count == 0
                  ? 'Add your own spending and income categories'
                  : '$count custom ${count == 1 ? 'category' : 'categories'}',
              style: textStyle(12, color: Palette.secondary),
            ),
            trailing: const Icon(
              Icons.chevron_right_rounded,
              size: 19,
              color: Palette.muted,
            ),
          ),
        ),
      ],
    );
  }
}

class CategoriesPage extends StatelessWidget {
  const CategoriesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final ledger = LedgerScope.of(context);
    final categories = ledger.customCategories;
    return Subpage(
      title: 'Custom Categories',
      footer: PrimaryFooter(
        title: 'New Category',
        onPressed: () =>
            openPage<Category>(context, const CategoryForm(), form: true),
      ),
      child: categories.isEmpty
          ? const Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: EmptyPanel(
                icon: Icons.category_outlined,
                title: 'No custom categories',
                message: 'Create a category for spending or income that the built-in ones do not cover.',
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              children: [
                Surface(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (final category in categories) ...[
                        ListTile(
                          onTap: () => openPage<Category>(
                            context,
                            CategoryForm(existing: category),
                            form: true,
                          ),
                          leading: Glyph(
                            categoryVisual(category).icon,
                            categoryVisual(category).color,
                            size: 34,
                            iconSize: 17,
                          ),
                          title: Text(
                            category.label,
                            style: textStyle(14, weight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '${category.isExpense ? 'Expense' : 'Income'}${category.isRetired ? ' · Archived' : ''}',
                            style: textStyle(12, color: Palette.secondary),
                          ),
                          trailing: const Icon(
                            Icons.chevron_right_rounded,
                            size: 19,
                            color: Palette.muted,
                          ),
                        ),
                        if (category != categories.last)
                          const Divider(height: 1, indent: 15, endIndent: 15),
                      ],
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
