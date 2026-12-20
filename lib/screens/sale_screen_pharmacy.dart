part of 'sale_screen.dart';

// PHARMACY: har dawai ka batch (pehle expire hone wala), expired par rok, MRP, parchi (Rx) register.
extension _SalePharmacy on _SaleScreenState {
  /// Draft / hold ka link: agri mein khata + agent, hardware mein site + mistri (wahi khane).
  Future<void> _restoreAnyLink(String a, String b, double pct) =>
      Business.isAgri ? _agRestoreLink(a, b, pct) : _restoreLink(a, b, pct);

  void _redSnack(String text, int seconds) => ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), backgroundColor: ThemeManager.palette.red, duration: Duration(seconds: seconds)));

  /// Item chunte hi: expired / jald expire hone ki warning, warna rack aur batch.
  Future<void> _checkMedicineExpiry(Product p) async {
    String? warning;
    var expiredOnly = false;
    SaleBatchPick? pick;
    try {
      warning = await MedicalBatches.saleWarning(p);
      expiredOnly = await MedicalBatches.onlyExpiredStock(p);
      pick = await SaleBatchRepository.fefoPick(p);
    } catch (_) {}
    if (!mounted || _pickedProduct?.barcode != p.barcode) return;
    // Bill mein pehle se is dawai ka batch ho (edit / dobara add) to wahi rakho.
    if (pick != null) _lineBatches.putIfAbsent(p.barcode, () => pick!);
    _expiredOnlyBarcode = expiredOnly ? p.barcode : null;
    if (expiredOnly) {
      _redSnack(
          Session.isAdminOrManager
              ? Loc.t('⛔ ${p.name}: only EXPIRED stock is left. You are admin / manager, so it can still be added.',
                  '⛔ ${p.name}: صرف ایکسپائر سٹاک بچا ہے۔ آپ ایڈمن / مینیجر ہیں، اس لیے شامل ہو سکتی ہے۔')
              : Loc.t('⛔ ${p.name}: only EXPIRED stock is left — it cannot be sold.',
                  '⛔ ${p.name}: صرف ایکسپائر سٹاک بچا ہے، یہ نہیں بک سکتی۔'),
          6);
    } else if (warning != null) {
      _redSnack(warning, 4);
    } else if (p.rackLocation.trim().isNotEmpty) {
      final b = _lineBatches[p.barcode];
      _toast(['Rack ${p.rackLocation.trim()}', if (b != null && !b.isEmpty) b.label].join('  •  '));
    }
  }

  /// Sirf expired stock: cashier ke liye band, admin / manager ko warning. MRP se mehnga: sirf warning.
  bool _medicineAllowed(Product product, double price) {
    if (_expiredOnlyBarcode == product.barcode) {
      if (!Session.isAdminOrManager) {
        _toast(Loc.t('⛔ ${product.name}: only expired stock is left — cannot be sold',
            '⛔ ${product.name}: صرف ایکسپائر سٹاک ہے، نہیں بک سکتی'));
        return false;
      }
      _toast(Loc.t('⚠ Expired medicine added to the bill', '⚠ ایکسپائر دوائی بل میں ڈالی گئی'));
    }
    if (product.mrp > 0 && price > 0) {
      final perUnit = product.smallestPerUnitOf(_selectedUnit.isEmpty ? product.unit : _selectedUnit);
      final perMain = product.smallestPerUnitOf(product.unit);
      final main = perUnit > 0 ? price * perMain / perUnit : price;
      if (main > product.mrp + 0.5) {
        _toast(Loc.t('⚠ Rate is above MRP: Rs ${main.round()} / ${product.unit} (MRP Rs ${product.mrp.round()})',
            '⚠ ریٹ MRP سے زیادہ ہے: Rs ${main.round()} / ${product.unit} (MRP Rs ${product.mrp.round()})'));
      }
    }
    return true;
  }

  Future<bool> _quickMedicineAllowed(Product p) async {
    var expired = false;
    try {
      expired = await MedicalBatches.onlyExpiredStock(p);
    } catch (_) {}
    if (!expired || Session.isAdminOrManager) return true;
    _toast(Loc.t('⛔ ${p.name}: only expired stock is left — cannot be sold', '⛔ ${p.name}: صرف ایکسپائر سٹاک ہے، نہیں بک سکتی'));
    return false;
  }

  /// Parchi wali dawai ho to tafseel poocho. (true, null) = zaroorat nahi; (false, _) = cancel.
  /// Credit-limit ke baad dobara save par ([retry]) dobara nahi poochta.
  Future<(bool, RxRecord?)> _askRx(Iterable<String> barcodes, {required bool retry}) async {
    final codes = barcodes.toSet();
    final names = {for (final p in _products) if (codes.contains(p.barcode) && p.needsRx) p.name}.toList();
    if (names.isEmpty) return (true, null);
    if (retry && _pendingRx != null) return (true, _pendingRx);
    RxRecord? initial;
    if (_isEdit) initial = await RxRepository.instance.get(widget.editInvoice!);
    initial ??= _pendingRx;
    if (!mounted) return (false, null);
    final rx = await askRxDetails(context, medicines: names, initial: initial);
    if (rx == null) return (false, null);
    _pendingRx = rx;
    return (true, rx);
  }

  /// Hold / draft se aaye bill ki dawaiyon ka batch bhi chun lo.
  Future<void> _fillBatches() async {
    for (final l in _lines) {
      if (_lineBatches.containsKey(l.barcode)) continue;
      final p = _products.where((x) => x.barcode == l.barcode).firstOrNull;
      if (p == null) continue;
      try {
        final b = await SaleBatchRepository.fefoPick(p);
        if (b != null) _lineBatches[l.barcode] = b;
      } catch (_) {}
    }
  }

  /// Batch pehle (register isi ko parhta hai), phir parchi.
  Future<void> _saveMedicineRecords(String invoice, Map<String, SaleBatchPick> batches, RxRecord? rx) async {
    if (batches.isNotEmpty || _isEdit) await SaleBatchRepository.instance.save(invoice, batches);
    if (rx != null) {
      final saved = await RxRepository.instance.save(rx.copyWith(invoice: invoice));
      _toast(Loc.t('℞ Register S. No. ${saved.serialNo} — write it on the prescription',
          '℞ رجسٹر نمبر ${saved.serialNo} — یہ نمبر نسخے پر لکھیں'));
    }
    _pendingRx = null;
  }

  /// Bill par dawai ke naam ke saath "[B: X / Exp 06/27]".
  List<SaleLine> _withBatchLabels(List<SaleLine> lines, Map<String, SaleBatchPick> picks) => [
        for (final l in lines)
          if (picks[l.barcode] case final b? when !b.isEmpty) l.copyWith(itemName: '${l.itemName} [${b.label}]') else l,
      ];

  /// Camera ka code: item chuno, qty par jao.
  void _onScanned(String code) {
    final p = findProductByScan(_products, code);
    if (p == null) {
      _toast(Loc.t('No item with barcode $code', 'بارکوڈ $code والا آئٹم نہیں ملا'));
      return;
    }
    _onProductPicked(p);
    _focus(_qtyFocus);
  }
}
