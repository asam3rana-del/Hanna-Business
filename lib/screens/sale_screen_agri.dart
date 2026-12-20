part of 'sale_screen.dart';

// AGRI: batch / expiry, fasal khata, agent ka commission, quotation.
extension _SaleAgri on _SaleScreenState {
  // ---------------------------------------------------------------- batch / expiry

  Future<void> _loadLots() async {
    try {
      final l = await AgLotsRepository.instance.stock();
      if (mounted) _set(() => _lots = l);
    } catch (_) {} // ishara na mile to bhi bill bane; save par dobara check hota hai
  }

  String _expiredText(Product p, double usable) => usable > 0.0001
      ? Loc.t('"${p.name}": only ${fmtQty(usable)} ${p.smallestUnitName()} can be sold, the rest is expired',
          '"${p.name}": صرف ${fmtQty(usable)} ${AgUnit.urdu(p.smallestUnitName())} بیچ سکتے ہیں، باقی ایکسپائر ہے')
      : Loc.t('"${p.name}" is expired — cannot be sold. If the date is wrong, correct the batch in Items & Sizes.',
          '"${p.name}" ایکسپائر ہے — نہیں بیچ سکتے۔ تاریخ غلط ہو تو مال اور سائز میں بیچ درست کریں۔');

  /// Bill mein itna ([need], sab se chhoti unit) daalne se expire maal jayega? null = theek.
  /// Saved bill ki edit ho to [need] sirf barhi hui miqdar — jo pehle de chuke us par rok nahi.
  String? _expiredToast(Product p, double need) {
    if (need <= 0.0001) return null;
    final s = _lots[p.barcode];
    final now = DateTime.now();
    if (s == null || s.rows.isEmpty) {
      final e = parseExpiry(p.expiry);
      return e != null && p.stock > 0 && daysUntilExpiry(e, now: now) < 0 ? _expiredText(p, 0) : null;
    }
    final bad = s.expiredQty(now);
    if (bad <= 0.0001) return null;
    final usable = s.rows.fold(0.0, (a, r) => a + r.left) + s.loose - bad;
    return need > usable + 0.0001 ? _expiredText(p, usable) : null;
  }

  Map<String, double> _needByCode() {
    final out = <String, double>{};
    for (final l in _lines) {
      final p = _products.where((x) => x.barcode == l.barcode).firstOrNull;
      if (p != null) out[l.barcode] = (out[l.barcode] ?? 0) + p.toSmallestUnits(l.qty, l.unit);
    }
    return out;
  }

  Future<bool> _checkExpired() async {
    try {
      final bad = await AgLotsRepository.instance.expiredBlock({
        for (final e in _needByCode().entries) e.key: e.value - (_originalSmallestByBarcode[e.key] ?? 0.0),
      });
      if (bad == null) return true;
      _toast(_expiredText(bad.product, bad.usable));
      return false;
    } catch (e) {
      _toast('$e');
      return false;
    }
  }

  /// "Yeh batch dein": bill ke har spray / beej ka batch, pehle expire hone wala.
  Widget _buildBatchHints() {
    if (_isEdit) return const SizedBox.shrink(); // bill par jo batch likha hai wahi rahega
    final p = ThemeManager.palette;
    final now = DateTime.now();
    final out = <String>[];
    for (final e in _needByCode().entries) {
      final s = _lots[e.key];
      if (s == null) continue;
      final name = _products.where((x) => x.barcode == e.key).firstOrNull?.name ?? '';
      final l = [
        for (final k in pickLots(s, e.value, now))
          s.rows.firstWhere((r) => r.lot.id == k.lotId).lot.label,
      ].toSet().where((x) => x.isNotEmpty).join(' + ');
      if (l.isNotEmpty) out.add('$name: $l');
    }
    if (out.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(color: p.flatTealBg, borderRadius: BorderRadius.circular(12)),
        child: Text('${Loc.t('Give this batch', 'یہ بیچ دیں')}:\n${out.join('\n')}',
            style: TextStyle(fontSize: 12.5, height: 1.4, color: p.flatTealFg, fontWeight: FontWeight.w700)),
      ),
    );
  }

  /// Udhaar bill nakad rate par ho aur kisi item ka fasal rate likha ho to ek dafa poocho.
  /// true = save karte raho; false = fasal rate laga diya, dukandar naya total dekh kar save kare.
  Future<bool> _askFasalRate() async {
    if (_rateMode != RateMode.retail) return true;
    final has = _lines.any((l) =>
        _products.any((p) => p.barcode == l.barcode && p.shopkeeperPrice > 0 && p.shopkeeperPrice != p.salePrice));
    if (!has) return true;
    final udhaar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Udhaar bill at cash rate?', 'ادھار بل، ریٹ نقد والا؟')),
        content: Text(Loc.t('This bill has money left to pay, but items are at the cash rate.',
            'اس بل پر رقم باقی ہے، مگر آئٹم نقد ریٹ پر ہیں۔')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Keep cash rate', 'نقد ریٹ ہی رکھیں'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Use udhaar rate', 'ادھار ریٹ لگائیں'))),
        ],
      ),
    );
    if (udhaar == null || !mounted) return false;
    if (!udhaar) return true;
    _onSaleTypeChanged(2);
    _toast(Loc.t('Udhaar rate applied — check the total and save', 'ادھار ریٹ لگ گیا — کل رقم دیکھ کر محفوظ کریں'));
    return false;
  }

  // ---------------------------------------------------------------- fasal khata / agent

  /// Kisan ka ek hi khula fasal khata ho to khud lag jaye.
  Future<void> _autoKhata() async {
    if (_khata != null || _isEdit) return;
    final name = _customerCtrl.text.trim();
    if (name.isEmpty) return;
    final l = await AgRecordsRepository.instance.openKhatasOf(name);
    if (l.length == 1 && mounted && _khata == null && _sameName(_customerCtrl.text, name)) _set(() => _pickKhata(l.single));
  }

  void _pickKhata(AgKhata? s) {
    _khata = s;
    _khataCustomer = s == null ? '' : _customerCtrl.text;
  }

  /// Customer badla => purane customer ki khata is bill par nahi rehni chahiye.
  void _dropKhataIfCustomerChanged() {
    if (_khata == null || _sameName(_customerCtrl.text, _khataCustomer)) return;
    _khata = null;
    // Listener build ke beech bhi chal sakta hai (setState ke andar text badalna) — rebuild agle frame par.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _set(() {});
    });
  }

  Future<void> _agRestoreLink(String khataId, String agentId, double pct) async {
    final repo = AgRecordsRepository.instance;
    final khata = khataId.isEmpty
        ? null
        : (await repo.khatas(withDeleted: true)).where((s) => s.id == khataId).firstOrNull;
    final agent = agentId.isEmpty
        ? null
        : (await repo.agents(withDeleted: true)).where((m) => m.id == agentId).firstOrNull;
    if (!mounted) return;
    _set(() {
      _pickKhata(khata);
      _agent = agent;
      _agentPct = agent == null ? 0 : pct;
    });
  }

  Widget _agBuildLinkRow() {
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
          chip(Icons.grass, _khata == null ? Loc.t('Fasal khata', 'فصل کھاتہ') : _khata!.name, _khata != null, _chooseKhata,
              () => _set(() => _pickKhata(null))),
        chip(
            Icons.engineering_outlined,
            _agent == null ? Loc.t('Sent by agent', 'ایجنٹ نے بھیجا') : '${_agent!.name}  ${fmtQty(_agentPct)}%',
            _agent != null,
            _chooseAgent,
            () => _set(() {
                  _agent = null;
                  _agentPct = 0;
                })),
      ]),
    );
  }

  Future<T?> _agSheet<T>(String title, List<Widget> Function(BuildContext) rows) => showModalBottomSheet<T>(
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

  Future<void> _chooseKhata() async {
    final customer = _customerCtrl.text.trim();
    if (!_customers.any((c) => _sameName(c.name, customer))) {
      return _toast(Loc.t('Save this customer first (+ button)', 'پہلے یہ کسٹمر محفوظ کریں (+ بٹن)'));
    }
    final khatas = await AgRecordsRepository.instance.openKhatasOf(customer);
    if (!mounted) return;
    Object? pick = 'new';
    if (khatas.isNotEmpty) {
      pick = await _agSheet<Object>(customer, (ctx) => [
            for (final s in khatas)
              ListTile(
                leading: const Icon(Icons.grass),
                title: Text(s.name),
                subtitle: s.address.isEmpty ? null : Text(s.address),
                onTap: () => Navigator.pop(ctx, s),
              ),
            ListTile(
              leading: const Icon(Icons.add),
              title: Text(Loc.t('New fasal khata', 'نیا فصل کھاتہ')),
              onTap: () => Navigator.pop(ctx, 'new'),
            ),
          ]);
    }
    if (pick == 'new' && mounted) pick = await showKhataDialog(context, customer: customer);
    if (pick is AgKhata && mounted) _set(() => _pickKhata(pick as AgKhata));
  }

  Future<void> _chooseAgent() async {
    final all = await AgRecordsRepository.instance.agents();
    if (!mounted) return;
    Object? pick = 'new';
    if (all.isNotEmpty) {
      pick = await _agSheet<Object>(Loc.t('Who sent this customer?', 'گاہک کس نے بھیجا؟'), (ctx) => [
            for (final m in all)
              ListTile(
                leading: const Icon(Icons.engineering_outlined),
                title: Text(m.name),
                subtitle: Text([if (m.trade.isNotEmpty) m.trade, '${fmtQty(m.percent)}%'].join('  •  ')),
                onTap: () => Navigator.pop(ctx, m),
              ),
            ListTile(
              leading: const Icon(Icons.add),
              title: Text(Loc.t('New agent', 'نیا ایجنٹ')),
              onTap: () => Navigator.pop(ctx, 'new'),
            ),
          ]);
    }
    if (pick == 'new' && mounted) pick = await showAgentDialog(context);
    if (pick is! AgAgent || !mounted) return;
    final m = pick;
    _set(() {
      _agent = m;
      _agentPct = m.percent;
    });
  }

  // ---------------------------------------------------------------- quotation

  Future<void> _agSaveQuote() async {
    if (_lines.isEmpty) return _toast(Loc.t('Add items first', 'پہلے آئٹم شامل کریں'));
    final opts = await showDialog<(int, String)>(context: context, builder: (_) => const _QuoteDialog());
    if (opts == null || !mounted) return;
    final customer = _customerCtrl.text.trim();
    final phone = _customers.where((c) => _sameName(c.name, customer)).firstOrNull?.phone ?? '';
    final AgQuote q;
    try {
      q = await AgRecordsRepository.instance.addQuote((id, now) => AgQuote(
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
            khataId: _khata?.id ?? '',
            agentId: _agent?.id ?? '',
            percent: _agentPct,
            validDays: opts.$1,
            note: opts.$2,
          ));
    } catch (e) {
      return _toast(agError(e));
    }
    if (!mounted) return;
    _clearAll();
    if (await agConfirm(context, Loc.t('Quotation saved', 'کوٹیشن محفوظ ہو گئی'),
            '${q.number}\nRs ${formatRound(q.totals.total)}', Loc.t('Send PDF', 'PDF بھیجیں')) &&
        mounted) {
      await agShareQuote(context, q);
    }
    if (_quoteMode && mounted) Navigator.of(context).maybePop();
  }

  Future<void> _agOpenQuotes() async {
    final q = await Navigator.of(context)
        .push<AgQuote>(MaterialPageRoute(builder: (_) => const AgQuotesScreen(pick: true)));
    if (q != null && mounted) await _agLoadQuote(q);
  }

  /// Quotation => bill: rate wahi jo gahak ko likh kar diya, lekin cost aaj ki (munafa durust rahe).
  Future<void> _agLoadQuote(AgQuote q) async {
    if (_lines.isNotEmpty &&
        !await agConfirm(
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
    await _agRestoreLink(q.khataId, q.agentId, q.percent);
    if (missing > 0) {
      _toast(Loc.t('$missing item(s) of this quotation were deleted from stock', 'کوٹیشن کے $missing آئٹم سٹاک سے حذف ہو چکے ہیں'));
    } else if (q.expired(DateTime.now())) {
      _toast(Loc.t('This quotation has expired — check the rates', 'کوٹیشن کی تاریخ گزر گئی — ریٹ دیکھ لیں'));
    }
  }
}
