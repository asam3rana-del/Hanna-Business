part of 'sale_screen.dart';

// HARDWARE: thekedar ki site, mistri ka commission, quotation.
extension _SaleHardware on _SaleScreenState {
  bool _sameName(String a, String b) => a.trim().toLowerCase() == b.trim().toLowerCase();

  void _pickSite(HwSite? s) {
    _site = s;
    _siteCustomer = s == null ? '' : _customerCtrl.text;
  }

  /// Customer badla => purane customer ki site is bill par nahi rehni chahiye.
  void _dropSiteIfCustomerChanged() {
    if (_site == null || _sameName(_customerCtrl.text, _siteCustomer)) return;
    _site = null;
    // Listener build ke beech bhi chal sakta hai (setState ke andar text badalna) — rebuild agle frame par.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _set(() {});
    });
  }

  Future<void> _restoreLink(String siteId, String mistriId, double pct) async {
    final repo = HwRecordsRepository.instance;
    final site = siteId.isEmpty
        ? null
        : (await repo.sites(withDeleted: true)).where((s) => s.id == siteId).firstOrNull;
    final mistri = mistriId.isEmpty
        ? null
        : (await repo.mistris(withDeleted: true)).where((m) => m.id == mistriId).firstOrNull;
    if (!mounted) return;
    _set(() {
      _pickSite(site);
      _mistri = mistri;
      _mistriPct = mistri == null ? 0 : pct;
    });
  }

  Widget _buildLinkRow() {
    final p = ThemeManager.palette;
    Widget chip(IconData icon, String label, bool on, VoidCallback onTap, VoidCallback onClear) => InputChip(
          avatar: Icon(icon, size: 18, color: on ? p.teal : p.textMuted),
          label: Text(label, overflow: TextOverflow.ellipsis),
          selected: on,
          showCheckmark: false,
          onPressed: onTap,
          onDeleted: on ? onClear : null,
        );
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(spacing: 8, runSpacing: 4, children: [
        if (_customerCtrl.text.trim().isNotEmpty)
          chip(Icons.location_city_outlined, _site == null ? Loc.t('Site', 'سائٹ') : _site!.name, _site != null, _chooseSite,
              () => _set(() => _pickSite(null))),
        chip(
            Icons.engineering_outlined,
            _mistri == null ? Loc.t('Sent by mistri', 'مستری نے بھیجا') : '${_mistri!.name}  ${fmtQty(_mistriPct)}%',
            _mistri != null,
            _chooseMistri,
            () => _set(() {
                  _mistri = null;
                  _mistriPct = 0;
                })),
      ]),
    );
  }

  Future<T?> _sheet<T>(String title, List<Widget> Function(BuildContext) rows) => showModalBottomSheet<T>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Flexible(child: ListView(shrinkWrap: true, children: rows(ctx))),
            ]),
          ),
        ),
      );

  Future<void> _chooseSite() async {
    final customer = _customerCtrl.text.trim();
    if (!_customers.any((c) => _sameName(c.name, customer))) {
      return _toast(Loc.t('Save this customer first (+ button)', 'پہلے یہ کسٹمر محفوظ کریں (+ بٹن)'));
    }
    final sites = await HwRecordsRepository.instance.openSitesOf(customer);
    if (!mounted) return;
    Object? pick = 'new';
    if (sites.isNotEmpty) {
      pick = await _sheet<Object>(customer, (ctx) => [
            for (final s in sites)
              ListTile(
                leading: const Icon(Icons.location_city_outlined),
                title: Text(s.name),
                subtitle: s.address.isEmpty ? null : Text(s.address),
                onTap: () => Navigator.pop(ctx, s),
              ),
            ListTile(
              leading: const Icon(Icons.add),
              title: Text(Loc.t('New site', 'نئی سائٹ')),
              onTap: () => Navigator.pop(ctx, 'new'),
            ),
          ]);
    }
    if (pick == 'new' && mounted) pick = await showSiteDialog(context, customer: customer);
    if (pick is HwSite && mounted) _set(() => _pickSite(pick as HwSite));
  }

  Future<void> _chooseMistri() async {
    final all = await HwRecordsRepository.instance.mistris();
    if (!mounted) return;
    Object? pick = 'new';
    if (all.isNotEmpty) {
      pick = await _sheet<Object>(Loc.t('Who sent this customer?', 'گاہک کس نے بھیجا؟'), (ctx) => [
            for (final m in all)
              ListTile(
                leading: const Icon(Icons.engineering_outlined),
                title: Text(m.name),
                subtitle: Text([if (m.trade.isNotEmpty) m.trade, '${fmtQty(m.percent)}%'].join('  •  ')),
                onTap: () => Navigator.pop(ctx, m),
              ),
            ListTile(
              leading: const Icon(Icons.add),
              title: Text(Loc.t('New mistri', 'نیا مستری')),
              onTap: () => Navigator.pop(ctx, 'new'),
            ),
          ]);
    }
    if (pick == 'new' && mounted) pick = await showMistriDialog(context);
    if (pick is! HwMistri || !mounted) return;
    final m = pick;
    _set(() {
      _mistri = m;
      _mistriPct = m.percent;
    });
  }

  // ---------------------------------------------------------------- quotation

  Widget _buildQuoteBanner() {
    final p = ThemeManager.palette;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: p.flatAmberBg, borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        Icon(Icons.request_quote_outlined, color: p.flatAmberFg),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            Loc.t('Quotation only: stock, khata and cash will not change.', 'صرف کوٹیشن: سٹاک، کھاتہ اور کیش نہیں بدلے گا۔'),
            style: TextStyle(color: p.flatAmberFg, fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
        ),
      ]),
    );
  }

  Future<void> _saveQuote() async {
    if (_lines.isEmpty) return _toast(Loc.t('Add items first', 'پہلے آئٹم شامل کریں'));
    final opts = await showDialog<(int, String)>(context: context, builder: (_) => const _QuoteDialog());
    if (opts == null || !mounted) return;
    final customer = _customerCtrl.text.trim();
    final phone = _customers.where((c) => _sameName(c.name, customer)).firstOrNull?.phone ?? '';
    final HwQuote q;
    try {
      q = await HwRecordsRepository.instance.addQuote((id, now) => HwQuote(
            id: id,
            createdAt: now,
            draft: HeldSaleDraft(
              customerName: customer,
              isWholesale: _isWholesale,
              isShopkeeper: _isShopkeeper,
              isCash: customer.isEmpty,
              discountText: _discountCtrl.text.trim(),
              lines: List.of(_lines),
            ),
            phone: phone,
            siteId: _site?.id ?? '',
            mistriId: _mistri?.id ?? '',
            percent: _mistriPct,
            validDays: opts.$1,
            note: opts.$2,
          ));
    } catch (e) {
      return _toast(hwError(e));
    }
    if (!mounted) return;
    _clearAll();
    if (await hwConfirm(context, Loc.t('Quotation saved', 'کوٹیشن محفوظ ہو گئی'),
            '${q.number}\nRs ${formatRound(q.totals.total)}', Loc.t('Send PDF', 'PDF بھیجیں')) &&
        mounted) {
      await shareQuote(context, q);
    }
    if (_quoteMode && mounted) Navigator.of(context).maybePop();
  }

  Future<void> _openQuotes() async {
    final q = await Navigator.of(context)
        .push<HwQuote>(MaterialPageRoute(builder: (_) => const QuotesScreen(pick: true)));
    if (q != null && mounted) await _loadQuote(q);
  }

  /// Quotation => bill: rate wahi jo gahak ko likh kar diya, lekin cost aaj ki (munafa durust rahe).
  Future<void> _loadQuote(HwQuote q) async {
    if (_lines.isNotEmpty &&
        !await hwConfirm(
            context,
            Loc.t('Replace current bill?', 'موجودہ بل بدلیں؟'),
            Loc.t('Items on the bill now will be replaced by the quotation.', 'بل کے موجودہ آئٹم کوٹیشن سے بدل جائیں گے۔'),
            Loc.t('Replace', 'بدلیں'))) {
      return;
    }
    if (!mounted) return;
    var missing = 0;
    final lines = <SaleLine>[];
    for (final l in q.lines) {
      final p = _products.where((x) => x.barcode == l.barcode).firstOrNull;
      if (p == null) {
        missing++;
        continue;
      }
      final perSmallest = costPerSmallestOf(p.cost, p.smallestUnitFactor());
      lines.add(l.copyWith(cost: perSmallest * p.toSmallestUnits(l.qty, l.unit)));
    }
    final d = q.draft;
    _set(() {
      _editingIndex = null;
      _clearItemEntry();
      _customerCtrl.text = d.customerName;
      _isWholesale = d.isWholesale;
      _isShopkeeper = d.isShopkeeper;
      _discountCtrl.text = d.discountText;
      _paidCtrl.clear();
      _splitPayments = [];
      _lines
        ..clear()
        ..addAll(lines);
      _quoteId = q.id;
    });
    await _restoreLink(q.siteId, q.mistriId, q.percent);
    if (missing > 0) {
      _toast(Loc.t('$missing item(s) of this quotation were deleted from stock', 'کوٹیشن کے $missing آئٹم سٹاک سے حذف ہو چکے ہیں'));
    } else if (q.expired(DateTime.now())) {
      _toast(Loc.t('This quotation has expired — check the rates', 'کوٹیشن کی تاریخ گزر گئی — ریٹ دیکھ لیں'));
    }
  }
}

class _QuoteDialog extends StatefulWidget {
  const _QuoteDialog();

  @override
  State<_QuoteDialog> createState() => _QuoteDialogState();
}

class _QuoteDialogState extends State<_QuoteDialog> {
  final _note = TextEditingController();
  int _days = 7;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(Loc.t('Save quotation', 'کوٹیشن محفوظ کریں')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(Loc.t('Rates valid for', 'ریٹ کتنے دن قائم')),
            const SizedBox(height: 8),
            Wrap(spacing: 6, children: [
              for (final d in const [1, 3, 7, 15, 0])
                ChoiceChip(
                  label: Text(d == 0 ? Loc.t('Not written', 'نہ لکھیں') : Loc.t('$d day${d == 1 ? '' : 's'}', '$d دن')),
                  selected: _days == d,
                  onSelected: (_) => setState(() => _days = d),
                ),
            ]),
            const SizedBox(height: 14),
            TextField(controller: _note, decoration: InputDecoration(labelText: Loc.t('Note (optional)', 'نوٹ (اختیاری)'))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(Loc.t('Cancel', 'منسوخ'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, (_days, _note.text.trim())), child: Text(Loc.t('Save', 'محفوظ کریں'))),
        ],
      );
}
