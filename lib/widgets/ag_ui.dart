import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../models/agri.dart';
import '../theme/theme_manager.dart';
import '../utils/expiry.dart';
import '../utils/loc.dart';

/// Agri screens ke chhote mushtarka hisse (ek jaisa andaaz).

String agU(String unit) => Loc.t(unit, AgUnit.urdu(unit));
String agG(String group) => Loc.t(AgGroup.english(group), AgGroup.urdu(group));

IconData agIcon(String group) => switch (group) {
      AgGroup.khad => Icons.compost,
      AgGroup.insect => Icons.pest_control,
      AgGroup.weed => Icons.grass,
      AgGroup.fungus => Icons.sanitizer_outlined,
      AgGroup.seed => Icons.grain,
      AgGroup.micro => Icons.science_outlined,
      _ => Icons.agriculture,
    };

double agNum(TextEditingController? c) {
  final v = double.tryParse(c?.text.trim().replaceAll(',', '') ?? '') ?? 0;
  return v.isFinite ? v : 0;
}

void agToast(BuildContext context, String m) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));
}

/// `Bad state: …` / `Invalid argument(s): …` ke baghair saaf paigham.
String agError(Object e) => switch (e) {
      StateError(:final message) => message,
      ArgumentError(:final message) => '$message',
      _ => '$e',
    };

InputDecoration agDec(String label, {String? hint, String? suffix, IconData? icon}) => InputDecoration(
      labelText: label,
      hintText: hint,
      suffixText: suffix,
      prefixIcon: icon == null ? null : Icon(icon, size: 20),
      isDense: true,
      filled: true,
      fillColor: ThemeManager.palette.fieldFill,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    );

class AgNumField extends StatelessWidget {
  const AgNumField(this.controller, this.label,
      {super.key, this.suffix, this.hint, this.onChanged, this.autofocus = false, this.signed = false});
  final TextEditingController controller;
  final String label;
  final String? suffix;
  final String? hint;
  final ValueChanged<String>? onChanged;
  final bool autofocus;
  final bool signed;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        autofocus: autofocus,
        keyboardType: TextInputType.numberWithOptions(decimal: true, signed: signed),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(signed ? r'[0-9.\-]' : r'[0-9.]'))],
        textInputAction: TextInputAction.next,
        decoration: agDec(label, suffix: suffix, hint: hint),
        onChanged: onChanged,
      );
}

class AgSection extends StatelessWidget {
  const AgSection(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text(title.toUpperCase(),
            style: TextStyle(
                fontSize: 12, letterSpacing: 1.1, fontWeight: FontWeight.w900, color: ThemeManager.palette.teal)),
      );
}

class AgCard extends StatelessWidget {
  const AgCard({super.key, required this.child, this.onTap, this.border});
  final Widget child;
  final VoidCallback? onTap;
  final Color? border;

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final shape = RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16), side: BorderSide(color: border ?? p.border));
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: p.cardWhite,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.all(14), child: child),
        ),
      ),
    );
  }
}

/// Upar 2-3 bare adad ek qatar mein.
class AgFigures extends StatelessWidget {
  const AgFigures(this.items, {super.key});
  final List<(String, String, Color?)> items;

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    return Row(children: [
      for (final (i, f) in items.indexed) ...[
        if (i > 0) const SizedBox(width: 8),
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
            decoration: BoxDecoration(
                color: p.cardWhite, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.border)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(f.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: p.textMuted)),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(f.$2, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: f.$3 ?? p.teal)),
              ),
            ]),
          ),
        ),
      ],
    ]);
  }
}

class AgEmpty extends StatelessWidget {
  const AgEmpty(this.text, {super.key, this.icon});
  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          icon == null ? Icon(Icons.grass, size: 54, color: p.textMuted) : Icon(icon, size: 54, color: p.textMuted),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center, style: TextStyle(color: p.textMuted, height: 1.5)),
        ]),
      ),
    );
  }
}

/// Chips ki ek qatar jo side par sarakti hai.
class AgChips<T> extends StatelessWidget {
  const AgChips({super.key, required this.options, required this.selected, required this.onTap});
  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 46,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          children: [
            for (final o in options)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: ChoiceChip(label: Text(o.$2), selected: o.$1 == selected, onSelected: (_) => onTap(o.$1)),
              ),
          ],
        ),
      );
}

AppBar agBar(String title, {List<Widget>? actions, PreferredSizeWidget? bottom}) => AppBar(
      backgroundColor: ThemeManager.palette.navy,
      foregroundColor: Colors.white,
      title: Text(title),
      actions: actions,
      bottom: bottom,
    );

Future<bool> agConfirm(BuildContext context, String title, String message, String ok, {bool danger = false}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
          FilledButton(
            style: danger ? FilledButton.styleFrom(backgroundColor: ThemeManager.palette.red) : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ok),
          ),
        ],
      ),
    ) ==
    true;

/// Expiry: tap = calendar, x = hatao. Value `yyyy-MM-dd` ('' = nahi).
class AgExpiryField extends StatelessWidget {
  const AgExpiryField(this.value, this.onChanged, {super.key});
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final d = parseExpiry(value);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () async {
        final now = DateTime.now();
        final x = await showDatePicker(
          context: context,
          initialDate: d ?? DateTime(now.year + 1, now.month, now.day),
          firstDate: DateTime(now.year - 5),
          lastDate: DateTime(now.year + 10),
          initialDatePickerMode: DatePickerMode.year,
          helpText: Loc.t('Expiry date', 'ایکسپائری تاریخ'),
        );
        if (x != null) onChanged(formatExpiryForStorage(x));
      },
      child: InputDecorator(
        isEmpty: d == null,
        decoration: agDec(Loc.t('Expiry', 'ایکسپائری')).copyWith(
          suffixIcon: d == null
              ? const Icon(Icons.event, size: 20)
              : IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => onChanged('')),
        ),
        child: d == null ? null : Text(DateFormat('dd MMM yyyy').format(d)),
      ),
    );
  }
}
