import 'package:flutter/material.dart';

import '../db/money_categories.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';

String moneyKindTitle(MoneyKind k, {required bool cashIn}) => switch (k) {
      MoneyKind.expense => Loc.t('Expense', 'خرچہ'),
      MoneyKind.income => Loc.t('Income', 'آمدنی'),
      MoneyKind.owner => cashIn ? Loc.t("Owner's own money", 'مالک کا اپنا پیسہ') : Loc.t('Taken home by owner', 'مالک نے گھر کے لیے نکالا'),
      MoneyKind.other => Loc.t('Only money moving', 'صرف لین دین'),
    };

String moneyKindHint(MoneyKind k, {required bool cashIn}) => switch (k) {
      MoneyKind.expense => Loc.t('Makes profit less', 'منافع سے کم ہوگا'),
      MoneyKind.income => Loc.t('Added to profit, like rent received', 'منافع میں جمع ہوگا، جیسے کرایہ وصول'),
      MoneyKind.owner => Loc.t('No change in profit', 'منافع پر اثر نہیں'),
      MoneyKind.other => Loc.t('No change in profit, like bank transfer', 'منافع پر اثر نہیں، جیسے بینک ٹرانسفر'),
    };

/// Apni banai hui categories ke chips + "Nayi category". Kisi category ko der tak dabane se hatti hai (Admin / Manager).
class MoneyCategoryPicker extends StatefulWidget {
  const MoneyCategoryPicker({super.key, required this.cashIn, required this.selected, required this.onChanged, this.expenseOnly = false});
  final bool cashIn;

  /// Expense screen: sirf kharche, qism ka sawal nahi.
  final bool expenseOnly;
  final MoneyCategory? selected;
  final ValueChanged<MoneyCategory?> onChanged;

  @override
  State<MoneyCategoryPicker> createState() => _MoneyCategoryPickerState();
}

class _MoneyCategoryPickerState extends State<MoneyCategoryPicker> {
  List<MoneyCategory>? _list;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(MoneyCategoryPicker old) {
    super.didUpdateWidget(old);
    if (old.cashIn != widget.cashIn) _load();
  }

  Future<void> _load() async {
    final cashIn = widget.cashIn;
    final l = await MoneyCategories.list(cashIn: cashIn, kinds: widget.expenseOnly ? const {MoneyKind.expense} : null);
    if (mounted && cashIn == widget.cashIn) setState(() => _list = l);
  }

  Future<void> _add() async {
    final c = await showDialog<MoneyCategory>(
        context: context, builder: (_) => _NewCategoryDialog(cashIn: widget.cashIn, expenseOnly: widget.expenseOnly));
    if (c == null || !mounted) return;
    widget.onChanged(c);
    await _load();
  }

  Future<void> _remove(MoneyCategory c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Remove "${c.name}"?', '"${c.name}" ہٹا دیں؟')),
        content: Text(Loc.t('It leaves this list only. Old entries stay as they are.', 'صرف اس لسٹ سے ہٹے گی۔ پرانی انٹریاں ویسی ہی رہیں گی۔')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Remove', 'ہٹائیں'))),
        ],
      ),
    );
    if (ok != true) return;
    await MoneyCategories.remove(c);
    if (!mounted) return;
    if (widget.selected?.name == c.name) widget.onChanged(null);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final list = _list ?? const <MoneyCategory>[];
    final canRemove = Session.isAdminOrManager;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 8, runSpacing: 4, children: [
        for (final c in list)
          GestureDetector(
            onLongPress: canRemove ? () => _remove(c) : null,
            child: ChoiceChip(
              label: Text(c.name),
              selected: widget.selected?.name == c.name,
              showCheckmark: false,
              selectedColor: p.teal,
              backgroundColor: p.fieldFill,
              side: BorderSide(color: p.border),
              labelStyle: TextStyle(
                  fontSize: 13.5, fontWeight: FontWeight.w700, color: widget.selected?.name == c.name ? ThemeManager.onAccent : p.textDark),
              onSelected: (_) => widget.onChanged(c),
            ),
          ),
        ActionChip(
          avatar: Icon(Icons.add, size: 18, color: p.teal),
          label: Text(Loc.t('New category', 'نئی کیٹیگری')),
          backgroundColor: p.cardWhite,
          side: BorderSide(color: p.teal),
          labelStyle: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: p.teal),
          onPressed: _add,
        ),
      ]),
      if (_list != null && (list.isEmpty || canRemove))
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
              list.isEmpty
                  ? Loc.t('No category yet. Make your own with New category.', 'ابھی کوئی کیٹیگری نہیں۔ نئی کیٹیگری سے اپنی بنائیں۔')
                  : Loc.t('Press and hold a category to remove it', 'ہٹانے کے لیے کیٹیگری کو دیر تک دبائیں'),
              style: TextStyle(fontSize: 11.5, color: p.textMuted)),
        ),
    ]);
  }
}

class _NewCategoryDialog extends StatefulWidget {
  const _NewCategoryDialog({required this.cashIn, required this.expenseOnly});
  final bool cashIn, expenseOnly;
  @override
  State<_NewCategoryDialog> createState() => _NewCategoryDialogState();
}

class _NewCategoryDialogState extends State<_NewCategoryDialog> {
  final _name = TextEditingController();
  late MoneyKind _kind = MoneyCategory.kindsFor(cashIn: widget.cashIn).first;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    if (MoneyCategory.clean(_name.text).isEmpty) {
      setState(() => _error = Loc.t('Write a name', 'نام لکھیں'));
      return;
    }
    _busy = true;
    try {
      final c = await MoneyCategories.add(_name.text, _kind, cashIn: widget.cashIn);
      if (mounted) Navigator.pop(context, c);
    } on ArgumentError {
      if (mounted) setState(() => _error = Loc.t('This category is already there', 'یہ کیٹیگری پہلے سے موجود ہے'));
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    return AlertDialog(
      title: Text(Loc.t('New category', 'نئی کیٹیگری')),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            onSubmitted: (_) => _save(),
            decoration: InputDecoration(
              labelText: Loc.t('Category name', 'کیٹیگری کا نام'),
              hintText: widget.cashIn ? Loc.t('e.g. Rent received', 'مثلاً کرایہ وصول') : Loc.t('e.g. Bijli bill', 'مثلاً بجلی کا بل'),
              errorText: _error,
            ),
          ),
          if (!widget.expenseOnly) ...[
            const SizedBox(height: 16),
            Text(Loc.t('What is this money?', 'یہ پیسہ کیا ہے؟'), style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark)),
            for (final k in MoneyCategory.kindsFor(cashIn: widget.cashIn))
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: Icon(k == _kind ? Icons.radio_button_checked : Icons.radio_button_off, color: k == _kind ? p.teal : p.textMuted),
                title: Text(moneyKindTitle(k, cashIn: widget.cashIn), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.textDark)),
                subtitle: Text(moneyKindHint(k, cashIn: widget.cashIn), style: TextStyle(fontSize: 12, color: p.textMuted)),
                onTap: () => setState(() => _kind = k),
              ),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(Loc.t('Cancel', 'منسوخ'))),
        FilledButton(onPressed: _save, child: Text(Loc.t('Add', 'شامل کریں'))),
      ],
    );
  }
}
