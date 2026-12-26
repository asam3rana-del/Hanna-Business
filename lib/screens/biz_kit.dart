import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../db/ag_lots_repository.dart';
import '../db/ag_records_repository.dart';
import '../db/agency_repository.dart';
import '../models/agency.dart';
import '../db/agri_repository.dart';
import '../db/cloth_repository.dart';
import '../db/dashboard_board_repository.dart' show TopGroup;
import '../db/mobile_repository.dart';
import '../db/repair_repository.dart';
import '../db/rx_repository.dart';
import '../db/shoe_repository.dart';
import '../db/wallet_repository.dart';
import '../models/cloth.dart';
import '../models/repair.dart';
import '../models/sized_kind.dart';
import '../services/business_type.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/medical_expiry.dart';
import '../utils/slip_pdf_data.dart' show slipDate;
import '../widgets/ag_ui.dart' show agG;
import '../widgets/bt_ui.dart' show btText;
import 'acre_calc_screen.dart';
import 'ag_company_rates_screen.dart';
import 'ag_expiry_screen.dart';
import 'ag_quotes_screen.dart';
import 'agents_screen.dart';
import 'agri_item_form_screen.dart';
import 'agri_item_screen.dart';
import 'agri_items_screen.dart';
import 'agri_stock_report_screen.dart';
import 'bt_bill_screen.dart';
import 'bt_collect_screen.dart';
import 'bt_day_screen.dart';
import 'bt_items_screen.dart';
import 'bt_limits_screen.dart';
import 'bt_double_screen.dart';
import 'bt_loads_screen.dart';
import 'bt_office_screens.dart';
import 'bt_orders_screen.dart';
import 'bt_routes_screen.dart';
import 'cloth_article_form_screen.dart';
import 'cloth_article_screen.dart';
import 'cloth_articles_screen.dart';
import 'cloth_exchange_screen.dart';
import 'cloth_stock_report_screen.dart';
import 'khatas_screen.dart';
import 'label_print_screen.dart';
import 'medicine_screen.dart';
import 'mobile_buy_screen.dart';
import 'mobiles_screen.dart';
import 'product_screen.dart';
import 'repair_form_screen.dart';
import 'repairs_screen.dart';
import 'rx_register_screen.dart';
import 'shoe_article_form_screen.dart';
import 'shoe_article_screen.dart';
import 'shoe_articles_screen.dart';
import 'shoe_exchange_screen.dart';
import 'shoe_old_stock_screen.dart';
import 'shoe_size_report_screen.dart';
import 'wallet_screen.dart';

/// Agri, cola agency, cloth, garments, mobile, footwear aur pharmacy ke apne hisse — EK jagah. Dashboard ke button, PC ka sidebar, Settings
/// ki list aur Reports sab yahin se bante hain. (Hardware aur counter wale karobar seedha un screens mein hain.)
///
/// Naya karobar: services/business_type.dart mein naam, yahan [bizLinks] + [loadBizDash] mein us ka hissa.
enum BizTone { pink, teal, amber, blue, purple, coral }

(Color bg, Color fg) bizTone(AppPalette p, BizTone t) => switch (t) {
      BizTone.pink => (p.flatPinkBg, p.flatPinkFg),
      BizTone.teal => (p.flatTealBg, p.flatTealFg),
      BizTone.amber => (p.flatAmberBg, p.flatAmberFg),
      BizTone.blue => (p.flatBlueBg, p.flatBlueFg),
      BizTone.purple => (p.flatPurpleBg, p.flatPurpleFg),
      BizTone.coral => (p.flatCoralBg, p.flatCoralFg),
    };

class BizLink {
  final String id, en, ur, subEn, subUr;
  final IconData icon;
  final BizTone tone;
  final Widget Function() open;

  /// Reports screen par bhi.
  final bool report;
  const BizLink(this.id, this.en, this.ur, this.subEn, this.subUr, this.icon, this.tone, this.open, {this.report = false});
}

/// Is karobar ki screens (login ke role ke mutabiq).
List<BizLink> bizLinks() {
  final admin = Session.isAdmin;
  final am = Session.isAdminOrManager;
  final stickers = BizLink('labels', 'Barcode Stickers', 'بارکوڈ اسٹیکر', 'Print labels', 'لیبل پرنٹ', Icons.qr_code_2, BizTone.blue,
      () => const LabelPrintScreen());
  switch (Business.current) {
    case Business.agri:
      return [
        BizLink('ag_items', 'Khad, Spray & Seed', 'کھاد، سپرے اور بیج', 'Items, rates & stock', 'مال، ریٹ اور سٹاک', Icons.compost,
            BizTone.blue, () => const AgriItemsScreen()),
        BizLink('khatas', 'Fasal Khata', 'فصل کھاتہ', 'Farmer udhaar, crop by crop', 'کسان کا ادھار، فصل کے حساب سے', Icons.grass,
            BizTone.purple, () => const KhatasScreen()),
        BizLink('ag_quotes', 'Quotations', 'کوٹیشن', 'Give rates, bill later', 'ریٹ لکھ کر دیں، بل بعد میں',
            Icons.request_quote_outlined, BizTone.amber, () => const AgQuotesScreen()),
        BizLink('agents', 'Agent Commission', 'ایجنٹ کمیشن', 'Who sent customers, what to pay', 'کس نے گاہک بھیجے، کیا دینا ہے',
            Icons.engineering_outlined, BizTone.teal, () => const AgentsScreen()),
        if (admin)
          BizLink('ag_rates', 'Company Rate Update', 'کمپنی ریٹ اپڈیٹ', 'Raise all rates by %', 'سب ریٹ ایک ساتھ بدلیں',
              Icons.price_change_outlined, BizTone.coral, () => const AgCompanyRatesScreen()),
        BizLink('ag_stock', 'Agri Stock Report', 'زرعی سٹاک رپورٹ', 'What to order, value', 'کیا منگوانا ہے، مالیت',
            Icons.assessment_outlined, BizTone.amber, () => const AgriStockReportScreen(), report: true),
        BizLink('ag_expiry', 'Expiry Report', 'ایکسپائری رپورٹ', 'Expired & soon to expire', 'ایکسپائر اور جلد ہونے والا',
            Icons.event_busy_outlined, BizTone.coral, () => const AgExpiryScreen(), report: true),
        BizLink('acre', 'Acre Calculator', 'ایکڑ کا حساب', 'Land to bags & bottles', 'زمین سے بوری اور بوتل',
            Icons.calculate_outlined, BizTone.purple, () => const AcreCalcScreen()),
        stickers,
      ];
    case Business.agency:
      return [
        BizLink('bt_bill', 'Sale', 'سیل', 'Shopkeeper name, packs, scheme', 'دکاندار کا نام، پیک، سکیم', Icons.shopping_cart_outlined,
            BizTone.purple, () => const BtBillScreen()),
        BizLink('bt_routes', 'Routes & Shops', 'روٹ اور دکانیں', 'Sale, order, receive at each shop', 'ہر دکان پر سیل، آرڈر، وصولی',
            Icons.route_outlined, BizTone.teal, () => const BtRoutesScreen()),
        BizLink('bt_orders', 'Orders', 'آرڈرز', 'Booked, to be delivered', 'بک ہوئے، پہنچانے ہیں', Icons.event_note_outlined, BizTone.pink,
            () => const BtOrdersScreen()),
        BizLink('bt_collect', 'Collection', 'وصولی لسٹ', 'Late, due today, coming', 'لیٹ، آج کی، آنے والی', Icons.event_available_outlined, BizTone.coral,
            () => const BtCollectScreen()),
        BizLink('bt_vans', 'Vans', 'گاڑیاں', 'Morning load, evening settlement', 'صبح لوڈ، شام کا حساب', Icons.local_shipping_outlined,
            BizTone.amber, () => const BtLoadsScreen()),
        BizLink('bt_items', 'Bottles & Rates', 'بوتلیں اور ریٹ', 'Stock in godown and on vans', 'گودام اور گاڑیوں کا سٹاک',
            Icons.local_drink_outlined, BizTone.blue, () => const BtItemsScreen()),
        BizLink('bt_schemes', 'Schemes', 'سکیمیں', '10 packs, 1 free', '10 پیک پر 1 مفت', Icons.card_giftcard, BizTone.coral,
            () => const BtSchemesScreen()),
        BizLink('bt_chillers', 'Chillers', 'چلر / فریج', 'Which shop has which one', 'کون سا چلر کس دکان پر', Icons.kitchen_outlined,
            BizTone.blue, () => const BtChillersScreen()),
        if (am)
          BizLink('bt_claims', 'Company Claims', 'کمپنی کلیم', 'Scheme, leak, expiry', 'سکیم، لیک، ایکسپائری', Icons.assignment_return_outlined,
              BizTone.amber, () => const BtClaimsScreen()),
        if (Session.isAdmin)
          BizLink('bt_limits', 'Salesman Limits', 'سیلز مین کی حد', 'Rate, discount, udhaar', 'ریٹ، رعایت، ادھار', Icons.admin_panel_settings_outlined,
              BizTone.blue, () => const BtLimitsScreen()),
        if (am)
          BizLink('bt_day', 'Daily Report', 'روزانہ رپورٹ', 'The whole day at a glance', 'پورے دن کا کام ایک نظر میں', Icons.today_outlined,
              BizTone.purple, () => const BtDayScreen(), report: true),
        if (am)
          BizLink('bt_report', 'Agency Report', 'ایجنسی رپورٹ', 'By salesman, route, size', 'سیلز مین، روٹ، سائز وار', Icons.bar_chart,
              BizTone.teal, () => const BtReportScreen(), report: true),
        BizLink('bt_expiry', 'Expiry Report', 'ایکسپائری رپورٹ', 'Expired & soon to expire', 'ایکسپائر اور جلد ہونے والا', Icons.event_busy_outlined,
            BizTone.coral, () => const AgExpiryScreen(), report: true),
      ];
    case Business.cloth:
      return [
        BizLink('suits', 'Unstitched Suits', 'ان سلے سوٹ', 'Designs, colors & stock', 'ڈیزائن، رنگ اور سٹاک',
            Icons.checkroom_outlined, BizTone.pink, () => const ClothArticlesScreen(initialKind: ClothKind.suit)),
        BizLink('than', 'Than / Gaz Kapra', 'تھان / گز کپڑا', 'Fabric sold by gaz / meter', 'گز / میٹر میں بکنے والا کپڑا',
            Icons.straighten, BizTone.blue, () => const ClothArticlesScreen(initialKind: ClothKind.fabric)),
        BizLink('cloth_stock', 'Cloth Stock', 'کپڑا سٹاک', 'Colors to order, stock by fabric', 'منگوانے والے رنگ، کپڑے وار سٹاک',
            Icons.assessment_outlined, BizTone.amber, () => const ClothStockReportScreen(), report: true),
        if (admin)
          BizLink('cloth_exchange', 'Suit Exchange', 'سوٹ تبدیلی', 'Return a suit, give another color',
              'سوٹ واپس، دوسرا رنگ دیں', Icons.swap_horiz, BizTone.teal, () => const ClothExchangeScreen()),
        stickers,
      ];
    case Business.garments:
      return [
        BizLink('garments', 'Garment Articles', 'گارمنٹس آرٹیکل', 'Sizes, colors & stock chart', 'سائز، رنگ اور سٹاک چارٹ',
            Icons.checkroom_outlined, BizTone.pink, () => const ShoeArticlesScreen()),
        BizLink('garment_sizes', 'Size Stock', 'سائز سٹاک', 'Sizes to order, best sellers', 'منگوانے والے سائز، زیادہ بکنے والے',
            Icons.straighten, BizTone.amber, () => const ShoeSizeReportScreen(), report: true),
        BizLink('garment_old', 'Season Sale & Profit', 'سیزن سیل اور منافع', 'Old stock, sale offers', 'پرانا سٹاک، سیل آفر',
            Icons.sell_outlined, BizTone.coral, () => const ShoeOldStockScreen(), report: true),
        if (admin)
          BizLink('garment_exchange', 'Size Exchange', 'سائز تبدیلی', 'Return a piece, give another size', 'پیس واپس، دوسرا سائز دیں',
              Icons.swap_horiz, BizTone.teal, () => const ShoeExchangeScreen()),
        stickers,
      ];
    case Business.footwear:
      return [
        BizLink('shoes', 'Shoe Articles', 'جوتوں کے آرٹیکل', 'Sizes, colors & stock chart', 'سائز، رنگ اور سٹاک چارٹ',
            Icons.grid_view_outlined, BizTone.pink, () => const ShoeArticlesScreen()),
        BizLink('shoe_sizes', 'Size Stock', 'سائز سٹاک', 'Sizes to order, pairs per size', 'منگوانے والے سائز، سائز وار جوڑے',
            Icons.straighten, BizTone.amber, () => const ShoeSizeReportScreen(), report: true),
        BizLink('shoe_old', 'Old Stock & Profit', 'پرانا سٹاک اور منافع', 'Sizes not selling, sale offers', 'نہ بکنے والے سائز، سیل',
            Icons.hourglass_bottom, BizTone.coral, () => const ShoeOldStockScreen(), report: true),
        if (admin)
          BizLink('shoe_exchange', 'Size Exchange', 'سائز تبدیلی', 'Return a pair, give another size', 'جوڑا واپس، دوسرا سائز دیں',
              Icons.swap_horiz, BizTone.teal, () => const ShoeExchangeScreen()),
        stickers,
      ];
    case Business.mobile:
      return [
        BizLink('mobiles', 'Mobile Stock', 'موبائل اسٹاک', 'Phones in shop, by IMEI', 'دکان کے موبائل، IMEI کے ساتھ',
            Icons.phone_android, BizTone.blue, () => const MobilesScreen(), report: true),
        if (am)
          BizLink('buy_mobile', 'Buy Mobile', 'موبائل خریدیں', 'New from dealer or used from customer',
              'ڈیلر سے نیا یا کسٹمر سے پرانا', Icons.add_to_home_screen, BizTone.coral, () => const MobileBuyScreen()),
        BizLink('imei', 'IMEI Search', 'IMEI تلاش', 'Who bought / sold this phone', 'یہ فون کس سے آیا، کس کو گیا',
            Icons.qr_code_scanner, BizTone.purple, () => const MobilesScreen(initialFilter: 'all', focusSearch: true)),
        BizLink('repairs', 'Repairing', 'ریپیئرنگ', 'Job cards, ready & delivery', 'جاب کارڈ، تیار اور واپسی', Icons.build_outlined,
            BizTone.amber, () => const RepairsScreen(), report: true),
        BizLink('wallet', 'JazzCash / Load', 'جیز کیش / لوڈ', 'Easypaisa, load & commission', 'ایزی پیسہ، لوڈ اور کمیشن',
            Icons.account_balance_wallet_outlined, BizTone.teal, () => const WalletScreen(), report: true),
        stickers,
      ];
    case Business.pharmacy:
      return [
        BizLink('medicine', 'Medicine & Formula', 'دوائی اور فارمولا', 'Search formula, find substitute', 'فارمولا سرچ، متبادل دوائی',
            Icons.medication_outlined, BizTone.teal, () => const MedicineScreen(openSearch: true)),
        BizLink('med_expiry', 'Expiry Report', 'ایکسپائری رپورٹ', 'Every batch, expired & near', 'ہر بیچ، ایکسپائر اور قریب',
            Icons.event_busy_outlined, BizTone.coral, () => const MedicineScreen(), report: true),
        if (am)
          BizLink('rx', 'Rx Register', 'نسخہ رجسٹر', 'Patient, doctor & prescription', 'مریض، ڈاکٹر اور نسخہ',
              Icons.assignment_outlined, BizTone.purple, () => const RxRegisterScreen(), report: true),
        stickers,
      ];
    default:
      return const [];
  }
}

/// Upar ke sunehri button.
class BizPill {
  final String en, ur;
  final IconData icon;
  final Widget Function() open;
  final bool outlined;
  const BizPill(this.en, this.ur, this.icon, this.open, {this.outlined = true});
}

List<BizPill> bizPills() {
  final admin = Session.isAdmin;
  final am = Session.isAdminOrManager;
  return switch (Business.current) {
    Business.agri => [
        if (admin) BizPill('New Item', 'نیا آئٹم', Icons.add_box_outlined, () => const AgriItemFormScreen(), outlined: false),
        BizPill('Fasal Khata', 'فصل کھاتہ', Icons.grass, () => const KhatasScreen()),
        BizPill('Stock', 'سٹاک', Icons.assessment_outlined, () => const AgriStockReportScreen()),
      ],
    Business.agency => [
        BizPill('Sale', 'سیل', Icons.shopping_cart_outlined, () => const BtBillScreen(), outlined: false),
        BizPill('Routes', 'روٹ', Icons.route_outlined, () => const BtRoutesScreen()),
        BizPill('Vans', 'گاڑیاں', Icons.local_shipping_outlined, () => const BtLoadsScreen()),
      ],
    Business.cloth => [
        if (admin) BizPill('New Design', 'نیا ڈیزائن', Icons.add_box_outlined, () => const ClothArticleFormScreen(), outlined: false),
        BizPill('Stickers', 'اسٹیکر', Icons.qr_code_2, () => const LabelPrintScreen()),
        BizPill('Stock', 'سٹاک', Icons.assessment_outlined, () => const ClothStockReportScreen()),
      ],
    Business.garments => [
        if (admin) BizPill('New Article', 'نیا آرٹیکل', Icons.add_box_outlined, () => const ShoeArticleFormScreen(), outlined: false),
        BizPill('Stickers', 'اسٹیکر', Icons.qr_code_2, () => const LabelPrintScreen()),
        BizPill('Sizes', 'سائز', Icons.straighten, () => const ShoeSizeReportScreen()),
      ],
    Business.footwear => [
        if (admin) BizPill('New Article', 'نیا آرٹیکل', Icons.add_box_outlined, () => const ShoeArticleFormScreen(), outlined: false),
        BizPill('Sizes', 'سائز', Icons.straighten, () => const ShoeSizeReportScreen()),
      ],
    Business.mobile => [
        if (am) BizPill('Buy Mobile', 'موبائل خریدیں', Icons.add_to_home_screen, () => const MobileBuyScreen(), outlined: false),
        BizPill('New Repair', 'نیا ریپیئر', Icons.build_outlined, () => const RepairFormScreen()),
        BizPill('IMEI', 'IMEI', Icons.qr_code_scanner, () => const MobilesScreen(initialFilter: 'all', focusSearch: true)),
      ],
    Business.pharmacy => [
        if (admin) BizPill('New Medicine', 'نئی دوائی', Icons.add_box_outlined, () => const ProductScreen(), outlined: false),
        BizPill('Formula', 'فارمولا', Icons.medication_outlined, () => const MedicineScreen(openSearch: true)),
        BizPill('Expiry', 'ایکسپائری', Icons.event_busy_outlined, () => const MedicineScreen()),
      ],
    _ => const [],
  };
}

class BizKpi {
  final IconData icon;
  final String label, value;
  final String? hint;
  final BizTone tone;
  final Widget Function() open;
  const BizKpi(this.icon, this.label, this.value, this.tone, this.open, {this.hint});
}

/// Board ka ek card (khatam maal, repairing job, expire hone wali dawai).
class BizCard {
  final String chip, title, sub, left, right;

  /// Laal = foran tawajjo.
  final bool bad;

  /// Sabz chip (repairing tayyar).
  final bool good;
  final Widget Function() open;
  const BizCard(this.chip, this.title, this.sub, this.left, this.right, this.open, {this.bad = false, this.good = false});
}

class BizDash {
  final List<(String value, String label)> figures;
  final List<BizKpi> kpis;
  final String boardTitle, boardAll, emptyText;
  final Widget Function() boardOpen;
  final List<BizCard> cards;

  /// Button par laal ginti: link id -> number.
  final Map<String, int> badges;

  /// Ek item ke saare size / rang (dashboard ki "top" table mein ek line). [openItem] us ki screen.
  final List<TopGroup> groups;
  final Widget Function(String key)? openItem;
  const BizDash({
    required this.figures,
    required this.kpis,
    required this.boardTitle,
    required this.boardAll,
    required this.emptyText,
    required this.boardOpen,
    required this.cards,
    this.badges = const {},
    this.groups = const [],
    this.openItem,
  });
}

final _money = NumberFormat('#,##0');
String _rs(double v) => 'Rs ${_money.format(v.round())}';
String _n(double v) => v == v.roundToDouble() ? _money.format(v.round()) : v.toStringAsFixed(1);

/// Khatam / kam maal ka card: agri size, cloth rang, shoe size — teeno ek jaise.
BizCard _restock(String title, Iterable<String> outs, Iterable<String> lows, String left, String right, Widget Function() open) {
  String c(String s) => s.trim().isEmpty ? '—' : s;
  final out = outs.map(c).toSet();
  final low = lows.map(c).toSet().difference(out);
  return BizCard(
    out.isNotEmpty ? Loc.t('${out.length} FINISHED', '${out.length} ختم') : Loc.t('${low.length} LOW', '${low.length} کم'),
    title,
    [
      if (out.isNotEmpty) '${Loc.t('Out', 'ختم')}: ${out.join(', ')}',
      if (low.isNotEmpty) '${Loc.t('Low', 'کم')}: ${low.join(', ')}',
    ].join('  •  '),
    left,
    right,
    open,
    bad: out.isNotEmpty,
  );
}

/// Dashboard (aur roz ki notification) ka data. Counter / hardware => null.
Future<BizDash?> loadBizDash() async {
  final am = Session.isAdminOrManager;
  String stockLabel() => Loc.t('Stock value', 'سٹاک کی مالیت');
  final atCost = Loc.t('at cost', 'لاگت پر');
  final full = Loc.t('Full list', 'پوری لسٹ');
  switch (Business.current) {
    case Business.agri:
      final items = await AgriRepository.instance.items();
      final khataDue = (await AgRecordsRepository.instance.khataSummaries()).fold<double>(0.0, (a, s) => a + s.due);
      final expiring = (await AgLotsRepository.instance.expiring()).length;
      final quotes = (await AgRecordsRepository.instance.quotes()).where((q) => !q.sold).length;
      final need = items.where((a) => a.needsOrder).toList()
        ..sort((a, b) => b.outOfStock.length.compareTo(a.outOfStock.length));
      final out = items.fold(0, (a, x) => a + x.outOfStock.length);
      return BizDash(
        figures: [
          ('${items.fold(0, (a, x) => a + x.variants.length)}', Loc.t('Items in list', 'کل آئٹم')),
          ('$quotes', Loc.t('Open quotations', 'باقی کوٹیشن')),
        ],
        kpis: [
          BizKpi(Icons.grass, Loc.t('Fasal khata due', 'فصل کھاتوں پر بقایا'), _rs(khataDue), BizTone.purple, () => const KhatasScreen()),
          BizKpi(Icons.event_busy_outlined, Loc.t('Expiring batches', 'ایکسپائر ہوتے بیچ'), '$expiring', BizTone.coral,
              () => const AgExpiryScreen()),
          if (am)
            BizKpi(Icons.inventory_2_outlined, stockLabel(), _rs(items.fold(0.0, (a, x) => a + x.stockValue)), BizTone.amber,
                () => const AgriStockReportScreen(), hint: atCost),
          BizKpi(Icons.production_quantity_limits, Loc.t('Sizes finished', 'ختم سائز'), '$out', BizTone.coral,
              () => const AgriStockReportScreen()),
        ],
        boardTitle: Loc.t('ITEMS TO ORDER', 'منگوانے والا مال'),
        boardAll: full,
        boardOpen: () => const AgriStockReportScreen(),
        emptyText: items.isEmpty
            ? Loc.t('No items yet — add one with New Item', 'ابھی کوئی آئٹم نہیں — نیا آئٹم سے بنائیں')
            : Loc.t('Everything is in stock', 'سب مال موجود ہے'),
        cards: [
          for (final a in need)
            _restock(a.title, a.outOfStock.map((v) => v.label), a.low.map((v) => v.label), agG(a.group),
                Loc.t('${a.variants.length} sizes', '${a.variants.length} سائز'), () => AgriItemScreen(itemKey: a.key)),
        ],
        badges: {'ag_items': out, 'ag_expiry': expiring, 'ag_quotes': quotes},
        groups: [
          for (final a in items)
            TopGroup(key: a.key, name: a.item, brand: a.company, category: agG(a.group), products: [for (final v in a.variants) v.product]),
        ],
        openItem: (k) => AgriItemScreen(itemKey: k),
      );
    case Business.agency:
      final repo = AgencyRepository.instance;
      final items = await repo.items();
      final orders = await repo.orders();
      final today = AgencyRepository.dayStart();
      final due = orders.where((o) => o.day <= today).length;
      final open = [for (final l in await repo.loads(openOnly: true)) if (am || AgencyRepository.same(l.salesman, AgencyRepository.me())) await repo.view(l)];
      final now = DateTime.now();
      final day = await repo.report(today, DateTime(now.year, now.month, now.day + 1).millisecondsSinceEpoch);
      final low = [for (final i in items) if (i.product.stock <= i.product.reorderLevel) i]
        ..sort((a, b) => (a.product.stock / a.perPack).compareTo(b.product.stock / b.perPack));
      final expiring = (await AgLotsRepository.instance.expiring()).length;
      final claims = am ? (await repo.claims()).where((c) => c.pending).fold<double>(0.0, (a, c) => a + c.amount) : 0.0;
      final late = open.where((v) => v.load.at < today).length;
      final twice = am ? await repo.doubleBills() : const <BtDouble>[];
      final collect = (await repo.collection()).where((c) => c.now > 0.5).length;
      return BizDash(
        figures: [
          (_n(day.total.packs), Loc.t('Packs sold today', 'آج بکے پیک')),
          ('${open.length}', Loc.t('Vans out', 'باہر گاڑیاں')),
        ],
        kpis: [
          BizKpi(Icons.local_shipping_outlined, Loc.t('Vans out', 'باہر گاڑیاں'), '${open.length}', BizTone.teal, () => const BtLoadsScreen(),
              hint: open.isEmpty ? null : '${Loc.t('cash', 'کیش')} ${_rs(open.fold(0.0, (a, v) => a + v.cashDue))}'),
          BizKpi(Icons.event_note_outlined, Loc.t('Orders to deliver', 'پہنچانے والے آرڈر'), '${orders.length}', BizTone.pink,
              () => const BtOrdersScreen(), hint: due > 0 ? Loc.t('$due due now', '$due آج تک کے') : null),
          if (am)
            BizKpi(Icons.assignment_return_outlined, Loc.t('Claims pending', 'باقی کلیم'), _rs(claims), BizTone.coral, () => const BtClaimsScreen()),
          if (am)
            BizKpi(Icons.inventory_2_outlined, stockLabel(), _rs(items.fold(0.0, (a, i) => a + i.product.stock / i.perPack * i.product.cost)),
                BizTone.amber, () => const BtItemsScreen(), hint: atCost),
        ],
        boardTitle: Loc.t('BOTTLES TO ORDER', 'منگوانے والی بوتلیں'),
        boardAll: full,
        boardOpen: () => const BtItemsScreen(lowOnly: true),
        emptyText: items.isEmpty
            ? Loc.t('No bottles yet — add them from Bottles & Rates', 'ابھی کوئی بوتل نہیں — "بوتلیں اور ریٹ" سے شامل کریں')
            : Loc.t('Enough stock of every bottle', 'سب بوتلیں کافی ہیں'),
        cards: [
          for (final d in twice)
            BizCard(Loc.t('2 BILLS', 'دو بل'), d.order.shop, Loc.t('${d.bills.length} bills of one order', 'ایک آرڈر کے ${d.bills.length} بل'),
                Loc.t('extra', 'فالتو'), _rs(d.extra), () => const BtDoubleScreen(), bad: true),
          for (final v in open)
            if (v.load.at < today)
              BizCard(Loc.t('NOT SETTLED', 'حساب باقی'), v.load.salesman, Loc.t('Van of ${slipDate(DateTime.fromMillisecondsSinceEpoch(v.load.at))}', '${slipDate(DateTime.fromMillisecondsSinceEpoch(v.load.at))} کی گاڑی'),
                  Loc.t('cash', 'کیش'), _rs(v.cashDue), () => BtLoadScreen(id: v.load.id), bad: true),
          for (final i in low)
            BizCard(i.product.stock <= 0 ? Loc.t('FINISHED', 'ختم') : Loc.t('LOW', 'کم'), i.product.name, i.brand, i.size, btText(i.product.stock, i),
                () => const BtItemsScreen(lowOnly: true), bad: i.product.stock <= 0),
        ],
        badges: {'bt_orders': due + twice.length, 'bt_collect': collect, 'bt_vans': late, 'bt_items': low.length, 'bt_expiry': expiring},
      );
    case Business.cloth:
      final list = await ClothRepository.instance.articles();
      final suits = list.where((a) => !a.isFabric);
      final fabric = list.where((a) => a.isFabric);
      double sum(Iterable<ClothArticle> l) => l.fold(0.0, (a, x) => a + x.totalStock);
      final gaz = sum(fabric.where((a) => a.unit != ClothUnit.meter));
      final meter = sum(fabric.where((a) => a.unit == ClothUnit.meter));
      final onlyMeter = meter > 0 && gaz <= 0;
      final fabricLabel = onlyMeter ? Loc.t('Meter in stock', 'سٹاک میں میٹر') : Loc.t('Gaz in stock', 'سٹاک میں گز');
      final fabricValue = onlyMeter ? _n(meter) : '${_n(gaz)}${meter > 0 ? ' + ${_n(meter)}m' : ''}';
      final suitsLabel = Loc.t('Suits in stock', 'سٹاک میں سوٹ');
      final need = list.where((a) => a.outOfStock.isNotEmpty || a.low.isNotEmpty).toList()
        ..sort((a, b) => b.outOfStock.length.compareTo(a.outOfStock.length));
      final out = list.fold(0, (a, x) => a + x.outOfStock.length);
      return BizDash(
        figures: [(_n(sum(suits)), suitsLabel), (fabricValue, fabricLabel)],
        kpis: [
          BizKpi(Icons.checkroom_outlined, suitsLabel, _n(sum(suits)), BizTone.pink,
              () => const ClothArticlesScreen(initialKind: ClothKind.suit),
              hint: Loc.t('${suits.length} designs', '${suits.length} ڈیزائن')),
          BizKpi(Icons.straighten, fabricLabel, fabricValue, BizTone.blue,
              () => const ClothArticlesScreen(initialKind: ClothKind.fabric),
              hint: Loc.t('${fabric.length} than designs', '${fabric.length} تھان ڈیزائن')),
          if (am)
            BizKpi(Icons.inventory_2_outlined, stockLabel(), _rs(list.fold(0.0, (a, x) => a + x.stockValue)), BizTone.amber,
                () => const ClothStockReportScreen(), hint: atCost),
          BizKpi(Icons.palette_outlined, Loc.t('Colors finished', 'ختم رنگ'), '$out', BizTone.coral,
              () => const ClothStockReportScreen()),
        ],
        boardTitle: Loc.t('COLORS TO ORDER', 'منگوانے والے رنگ'),
        boardAll: full,
        boardOpen: () => const ClothStockReportScreen(),
        emptyText: list.isEmpty
            ? Loc.t('No designs yet — add one with New Design', 'ابھی کوئی ڈیزائن نہیں — نیا ڈیزائن سے بنائیں')
            : Loc.t('All colors in stock', 'سب رنگ موجود ہیں'),
        cards: [
          for (final a in need)
            _restock(
                a.title,
                a.outOfStock.map((v) => v.color),
                a.low.map((v) => v.color),
                a.fabric.isNotEmpty ? a.fabric : Loc.t(ClothKind.english(a.kind), ClothKind.urdu(a.kind)),
                '${_n(a.totalStock)} ${Loc.t(a.unit, ClothUnit.urdu(a.unit))}',
                () => ClothArticleScreen(articleKey: a.key)),
        ],
        badges: {'cloth_stock': out},
        groups: [
          for (final a in list)
            TopGroup(
                key: a.key,
                name: a.design,
                brand: a.brand,
                category: a.fabric.isNotEmpty ? a.fabric : Loc.t(ClothKind.english(a.kind), ClothKind.urdu(a.kind)),
                products: [for (final v in a.variants) v.product]),
        ],
        openItem: (k) => ClothArticleScreen(articleKey: k),
      );
    case Business.garments || Business.footwear:
      final list = await ShoeRepository.instance.articles();
      final need = list.where((a) => a.outOfStock.isNotEmpty || a.low.isNotEmpty).toList()
        ..sort((a, b) => b.outOfStock.length.compareTo(a.outOfStock.length));
      final out = list.fold(0, (a, x) => a + x.outOfStock.length);
      final pairs = _n(list.fold(0.0, (a, x) => a + x.totalPairs));
      final finished = Loc.t('Sizes finished', 'ختم سائز');
      return BizDash(
        figures: [(pairs, SizedKind.t('Pairs in stock', 'سٹاک میں جوڑے')), ('$out', finished)],
        kpis: [
          BizKpi(Icons.grid_view_outlined, SizedKind.t('Pairs in stock', 'سٹاک میں جوڑے'), pairs, BizTone.pink, () => const ShoeArticlesScreen(),
              hint: Loc.t('${list.length} articles', '${list.length} آرٹیکل')),
          if (am)
            BizKpi(Icons.inventory_2_outlined, stockLabel(), _rs(list.fold(0.0, (a, x) => a + x.stockValue)), BizTone.amber,
                () => const ShoeArticlesScreen(), hint: atCost),
          BizKpi(Icons.straighten, finished, '$out', BizTone.coral, () => const ShoeSizeReportScreen()),
        ],
        boardTitle: Loc.t('SIZES TO ORDER', 'منگوانے والے سائز'),
        boardAll: full,
        boardOpen: () => const ShoeSizeReportScreen(),
        emptyText: list.isEmpty
            ? Loc.t('No articles yet — add one with New Article', 'ابھی کوئی آرٹیکل نہیں — نیا آرٹیکل سے بنائیں')
            : Loc.t('All sizes in stock', 'سب سائز موجود ہیں'),
        cards: [
          for (final a in need)
            _restock(a.title, a.outOfStock.map((v) => '${v.color} ${v.size}'.trim()), a.low.map((v) => '${v.color} ${v.size}'.trim()),
                Loc.t('${a.variants.length} sizes', '${a.variants.length} سائز'),
                SizedKind.t('${_n(a.totalPairs)} pairs', '${_n(a.totalPairs)} جوڑے'), () => ShoeArticleScreen(articleKey: a.key)),
        ],
        badges: {Business.isGarments ? 'garments' : 'shoes': out},
        groups: [
          for (final a in list)
            TopGroup(key: a.key, name: a.article, brand: a.brand, category: a.category, products: [for (final v in a.variants) v.product]),
        ],
        openItem: (k) => ShoeArticleScreen(articleKey: k),
      );
    case Business.mobile:
      final m = MobileRepository.instance;
      final stock = m.summarize(await m.units(inStockOnly: true));
      final now = DateTime.now();
      final sold =
          (await m.soldBetween(DateTime(now.year, now.month, now.day), DateTime(now.year, now.month, now.day + 1))).count;
      final jobs = await RepairRepository.instance.all();
      final commission = (await WalletRepository.instance.day(now)).commission();
      int rank(RepairJob j) => j.status == RepairStatus.ready ? 0 : (j.overdue ? 1 : 2);
      final open = jobs.where((j) => j.isOpen).toList()
        ..sort((a, b) {
          final r = rank(a).compareTo(rank(b));
          return r != 0 ? r : a.createdAt.compareTo(b.createdAt);
        });
      final ready = jobs.where((j) => j.status == RepairStatus.ready).length;
      return BizDash(
        figures: [
          ('${stock.inStock}', Loc.t('Mobiles in stock', 'اسٹاک میں موبائل')),
          ('${open.length}', Loc.t('Open repairs', 'کھلے ریپیئر')),
        ],
        kpis: [
          BizKpi(Icons.phone_android, Loc.t('Mobiles in stock', 'اسٹاک میں موبائل'), '${stock.inStock}', BizTone.blue,
              () => const MobilesScreen(),
              hint: Loc.t('${stock.newInStock} new • ${stock.usedInStock} used', '${stock.newInStock} نئے • ${stock.usedInStock} پرانے')),
          BizKpi(Icons.sell_outlined, Loc.t('Mobiles sold today', 'آج بکے موبائل'), '$sold', BizTone.purple,
              () => const MobilesScreen(initialFilter: 'sold')),
          if (am)
            BizKpi(Icons.inventory_2_outlined, Loc.t('Mobile stock value', 'موبائل اسٹاک کی مالیت'), _rs(stock.stockValue), BizTone.amber,
                () => const MobilesScreen(), hint: atCost),
          BizKpi(Icons.account_balance_wallet_outlined, Loc.t('Load commission', 'لوڈ کمیشن'), _rs(commission),
              BizTone.teal, () => const WalletScreen(), hint: Loc.t('today', 'آج')),
        ],
        boardTitle: Loc.t('REPAIR BOARD', 'ریپیئر بورڈ'),
        boardAll: Loc.t('All jobs', 'سب جاب'),
        boardOpen: () => const RepairsScreen(),
        emptyText: jobs.isEmpty
            ? Loc.t('No repair jobs yet — add one with New Repair', 'ابھی کوئی ریپیئر نہیں — نیا ریپیئر سے بنائیں')
            : Loc.t('No pending repairs', 'کوئی ریپیئر باقی نہیں'),
        cards: [
          for (final j in open)
            BizCard(
              j.status == RepairStatus.ready ? Loc.t('READY', 'تیار') : (j.overdue ? Loc.t('LATE', 'دیر') : Loc.t('PENDING', 'باقی')),
              '${j.customerName} — ${j.device}',
              j.problem.isEmpty ? '—' : j.problem,
              [j.jobLabel, if (j.technician.isNotEmpty) j.technician].join('  •  '),
              _rs(j.charge),
              () => RepairDetailScreen(id: j.id),
              bad: j.status != RepairStatus.ready && j.overdue,
              good: j.status == RepairStatus.ready,
            ),
        ],
        badges: {'repairs': ready},
      );
    case Business.pharmacy:
      final dated = (await MedicalBatches.activeBatches()).where((b) => b.daysLeft != null).toList()
        ..sort((a, b) => a.daysLeft!.compareTo(b.daysLeft!));
      final expired = dated.where((b) => b.daysLeft! < 0).toList();
      final near = dated.where((b) => b.daysLeft! >= 0 && b.daysLeft! <= MedicalExpiry.nearDays).toList();
      final midnight = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day).millisecondsSinceEpoch;
      final rx = am ? (await RxRepository.instance.register(fromMillis: midnight)).length : 0;
      double value(List<ActiveBatch> l) => l.fold(0.0, (a, b) => a + b.costValue);
      final expiredLabel = Loc.t('Expired batches', 'ایکسپائر بیچ');
      final nearLabel = Loc.t('Expire in ${MedicalExpiry.nearDays} days', '${MedicalExpiry.nearDays} دن میں ایکسپائر');
      return BizDash(
        figures: [('${expired.length}', expiredLabel), ('${near.length}', nearLabel)],
        kpis: [
          BizKpi(Icons.event_busy_outlined, expiredLabel, '${expired.length}', BizTone.coral, () => const MedicineScreen(),
              hint: am ? _rs(value(expired)) : null),
          BizKpi(Icons.schedule, nearLabel, '${near.length}', BizTone.amber, () => const MedicineScreen(),
              hint: am ? _rs(value(near)) : null),
          if (am)
            BizKpi(Icons.assignment_outlined, Loc.t('Prescriptions today', 'آج کے نسخے'), '$rx', BizTone.purple,
                () => const RxRegisterScreen()),
        ],
        boardTitle: Loc.t('EXPIRING MEDICINES', 'ایکسپائر ہونے والی دوائیاں'),
        boardAll: full,
        boardOpen: () => const MedicineScreen(),
        emptyText: Loc.t('Nothing is expiring', 'کچھ ایکسپائر نہیں ہو رہا'),
        cards: [
          for (final b in [...expired, ...near])
            BizCard(
              b.daysLeft! < 0 ? Loc.t('EXPIRED', 'ایکسپائر') : Loc.t('${b.daysLeft} DAYS', '${b.daysLeft} دن'),
              b.product.name,
              [if (b.batchNo.isNotEmpty) 'Batch ${b.batchNo}', 'Exp ${MedicalExpiry.display(b.expiry)}'].join('  •  '),
              b.supplierName,
              b.stockText,
              () => const MedicineScreen(),
              bad: b.daysLeft! <= 30,
            ),
        ],
        badges: {'med_expiry': expired.length},
      );
    default:
      return null;
  }
}
