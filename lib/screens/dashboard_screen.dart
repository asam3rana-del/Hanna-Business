import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData, LogicalKeyboardKey;
import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../db/dashboard_board_repository.dart';
import '../db/dashboard_repository.dart';
import '../db/party_dashboard_repository.dart';
import '../desktop/desktop_prefs.dart';
import '../desktop/desktop_shell.dart';
import '../models/misc_entities.dart';
import '../models/product.dart';
import '../models/sized_kind.dart';
import '../services/dashboard_prefs.dart';
import '../services/biometric.dart';
import '../services/crash_handler.dart';
import '../services/crash_reporter.dart';
import '../services/error_log.dart';
import '../services/session.dart';
import '../sync/settings_sync.dart';
import '../services/business_type.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../widgets/party_quick_add_menu.dart' show showPartyPickerForPayment;
import '../widgets/role_guard.dart';
import 'backup_export_screen.dart';
import '../license/license_screen.dart';
import '../license/license_service.dart';
import 'bakery_orders_screen.dart';
import 'biz_kit.dart';
import 'counter_screen.dart';
import 'menu_screen.dart';
import 'milk_collection_screen.dart';
import 'milk_route_screen.dart';
import 'label_print_screen.dart';
import 'company_rates_screen.dart';
import 'hardware_item_form_screen.dart';
import 'hardware_item_screen.dart';
import 'hardware_items_screen.dart';
import 'mistris_screen.dart';
import 'quotes_screen.dart';
import 'sariya_calc_screen.dart';
import 'sites_screen.dart';
import 'hardware_stock_report_screen.dart';
import '../db/hw_records_repository.dart';
import '../db/hardware_repository.dart';
import '../models/hardware.dart';
import '../widgets/hardware_mark.dart';
import '../widgets/hw_ui.dart' show hwG;
import '../db/menu_repository.dart';
import '../db/milk_repository.dart';
import '../services/app_update.dart';
import '../services/permissions.dart';
import 'production_screen.dart';
import 'wastage_screen.dart';
import '../db/bakery_order_repository.dart';
import '../db/production_repository.dart';
import '../db/wastage_repository.dart';
import '../widgets/dash_board.dart';
import '../widgets/food_premium.dart';
import '../widgets/hanna_business_logo.dart';
import 'daily_bills_screen.dart';
import 'day_book_screen.dart';
import 'item_search_screen.dart';
import 'items_screen.dart';
import 'login_screen.dart';
import 'party_dashboard_screen.dart';
import 'party_transaction_screen.dart';
import 'purchase_screen.dart';
import 'sale_history_screen.dart';
import 'sale_screen.dart';
import 'settings_screen.dart';
import 'stock_report_screen.dart';
import 'bt_bill_screen.dart';
import 'bt_items_screen.dart';

part 'dashboard_home.dart';

/// Ek dashboard card. [open] aur [onTap] dono null => abhi port nahi hua ("Coming soon").
class _Action {
  final String en, ur, subEn, subUr;
  final IconData icon;
  final Color bg, fg;
  final Widget Function()? open;
  final VoidCallback? onTap;

  /// > 0 => icon ke saath chhota laal number (jaise overdue parties ki ginti).
  final int badge;
  const _Action(this.en, this.ur, this.subEn, this.subUr, this.icon, this.bg, this.fg,
      {this.open, this.onTap, this.badge = 0});
}

/// Mirrors MainActivity.kt — header (Settings / dark toggle / Quick Switch), live item-rate search,
/// Customer/Supplier search, QUICK ACTIONS grid, DUES SUMMARY (You'll get / give).
///
/// Data + faislay `lib/db/dashboard_repository.dart` mein hain (pure functions, test/dashboard_test.dart).
/// Kotlin Dashboard par sirf quick actions hain; baqi screens (Reports, Products, Zakat ...) Kotlin mein
/// Settings/Reports ke andar hain — Flutter mein bhi wahin (SettingsScreen link rows + ReportsScreen hub).
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  static const _am = {'admin', 'manager'};
  static const _admin = {'admin'};

  // Kotlin: get/give green & red semantic hain — theme badalne par bhi wahi rehte hain.
  static const _partyGreen = Color(0xFF1B8A4A);
  static Color get _partyRed => ThemeManager.isDark.value ? const Color(0xFFFF8A73) : const Color(0xFFD32F4A);
  static Color get _partyRedBg => ThemeManager.isDark.value ? const Color(0xFF45201A) : const Color(0xFFFCEBEB);

  static const _defaultShopName = 'Hanna Business';

  AppPalette get _p => ThemeManager.palette;

  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode(); // PC: Ctrl+F
  List<Product>? _products; // cache; doosri screen se wapas aane par reset
  List<Product> _matches = const [];
  String _query = '';

  // Party (Customer + Supplier) nateeje — ab wahi ek search bar (_searchCtrl) chalata hai.
  List<PartyRow>? _parties; // cache; doosri screen se wapas aane par reset
  List<PartyRow> _partyMatches = const [];
  bool _showCustomers = true;
  bool _showSuppliers = true;

  double _toGet = 0;
  double _toGive = 0;
  List<HwItem> _items = const []; // hardware ka maal (khatam size, Restock Board)
  double _siteDue = 0;
  int _openQuotes = 0;
  /// Jin items mein koi size khatam / kam hai (Restock Board), sab se zyada khatam pehle.
  List<HwItem> get _restock => _items.where((a) => a.needsOrder).toList()
    ..sort((a, b) => b.outOfStock.length.compareTo(a.outOfStock.length));
  int get _sizesOut => _items.fold(0, (a, x) => a + x.outOfStock.length);
  BizDash? _kit; // agri / cloth / footwear / mobile / pharmacy (biz_kit.dart)
  double get _stockValue => _items.fold(0.0, (a, x) => a + x.stockValue);

  BakeryOrderCounts _orders = const BakeryOrderCounts(); // aaj / kal ke orders
  List<BakeryOrder> _next = const []; // agle khule orders (Order Board)
  DashboardTotals? _today; // aaj ki sale (+ admin ko profit)
  DashBoardData? _board; // figures, chart, live sales, top maal
  DashPeriod _period = DashPeriod.days30;
  double _wasteToday = 0; // aaj ka wastage nuqsan (cost)
  int _bakedToday = 0; // aaj ki production entries
  ({double collected, double delivered, int pending}) _milk = (collected: 0, delivered: 0, pending: 0);
  bool _noMenu = false; // nayi dukaan: menu abhi khali
  int _pending = 0;
  String _shopName = '';
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    _refresh();
    DesktopShell.rootShown.addListener(_onRootShown);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _checkLastCrash();
      await _licenseGuard();
    });
    // Naya update (har 6 ghante mein ek dafa, internet ho to) — docs/UPDATES.md.
    WidgetsBinding.instance.addPostFrameCallback((_) => Future.delayed(const Duration(seconds: 4), () {
          if (mounted) AppUpdate.checkOnStart(context);
        }));
  }

  /// Update download chal raha ho to Dashboard par back dabane se app band nahi hoti (download toot jata) —
  /// sirf peeche chali jati hai.
  Widget _updateBackGuard(Widget child) => ValueListenableBuilder<double?>(
        valueListenable: AppUpdate.downloading,
        builder: (_, v, c) => PopScope(
          canPop: v == null,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && AppUpdate.busy) AppUpdate.moveAppToBack();
          },
          child: c!,
        ),
        child: child,
      );


  /// License / trial dobara check (app din bhar khuli reh sakti hai). Khatam => License screen; 7 din ya kam => yaad dihani.
  Future<void> _licenseGuard() async {
    final s = await LicenseService.check();
    if (!mounted) return;
    if (!s.allowed) {
      Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const LicenseScreen(gate: true)), (_) => false);
      return;
    }
    await maybeShowLicenseWarning(context);
  }

  /// Kotlin `showCrashDialog`: pichli baar crash hui ho to log dikhao (Share / Copy / Dismiss).
  Future<void> _checkLastCrash() async {
    ErrorLog.uploadIfAny().ignore(); // chupke se pakri sync / backup ghaltiyan: dialog nahi, sirf developer ko
    final text = await CrashHandler.getLastCrash();
    if (text == null || !mounted) return;
    // Cloud Sync juda ho to developer ko khud (Firestore crash_reports) — dialog ka intezar kiye baghair.
    CrashReporter.uploadIfNew(text).ignore();
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('App crashed last time', 'پچھلی بار ایپ کریش ہوئی تھی')),
        content: SingleChildScrollView(
          child: SelectableText(CrashHandler.preview(text), style: const TextStyle(fontSize: 12)),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              try {
                await launchUrl(CrashReporter.whatsAppUri(text), mode: LaunchMode.externalApplication);
              } catch (_) {}
              await CrashHandler.clearLastCrash();
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: Text(Loc.t('Send to developer', 'ڈیولپر کو بھیجیں')),
          ),
          TextButton(
            onPressed: () async {
              await Share.share(text, subject: 'Hanna Business Crash Log');
              await CrashHandler.clearLastCrash();
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: Text(Loc.t('Share', 'شیئر کریں')),
          ),
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              if (ctx.mounted) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  SnackBar(content: Text(Loc.t('Copied', 'کاپی ہو گیا'))),
                );
              }
            },
            child: Text(Loc.t('Copy', 'کاپی')),
          ),
          TextButton(
            onPressed: () async {
              await CrashHandler.clearLastCrash();
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: Text(Loc.t('Dismiss', 'برخاست کریں')),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    DesktopShell.rootShown.removeListener(_onRootShown);
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ data

  /// Kotlin onResume: loadDashboard + loadShopName + loadPartySummary + sync pending.
  /// Har hissa alag try mein — ek fail ho to baqi numbers phir bhi dikhen.
  Future<void> _refresh() async {
    final repo = DashboardRepository.instance;
    String? error;

    ({double toGet, double toGive})? party;
    int? pending;
    String? shop;
    BakeryOrderCounts? orders;
    List<BakeryOrder>? next;
    DashboardTotals? today;
    double? waste;
    int? baked;
    ({double collected, double delivered, int pending})? milk;
    bool? noMenu;
    List<HwItem>? items;
    double? siteDue;
    int? openQuotes;
    BizDash? kit;
    DashBoardData? board;
    final period = _period;
    try {
      await Business.load(); // doosre device se sync hua ho ya backup restore
      if (!mounted) return;
      if (Business.isHardware) {
        items = await HardwareRepository.instance.items();
        siteDue = (await HwRecordsRepository.instance.siteSummaries()).fold<double>(0.0, (a, s) => a + s.due);
        openQuotes = (await HwRecordsRepository.instance.quotes()).where((q) => !q.sold).length;
      } else if (Business.hasKit) {
        kit = await loadBizDash();
      } else {
        noMenu = (await MenuRepository.instance.all()).isEmpty;
      }
      if (Business.hasMilk) milk = await MilkRepository.instance.today();
    } catch (_) {}
    // Orders / production ka masla baqi dashboard ko na rokay: alag try, error toast nahi.
    try {
      final open = await BakeryOrderRepository.instance.open();
      orders = countOrders(open, DateTime.now());
      next = open.take(12).toList();
    } catch (_) {}
    try {
      today = await repo.todayTotals();
    } catch (_) {}
    try {
      board = await DashboardBoardRepository.instance.load(period, groups: _groups(items ?? _items, kit ?? _kit));
    } catch (e) {
      error ??= e.toString();
    }
    try {
      final n = DateTime.now();
      final from = DateTime(n.year, n.month, n.day);
      final to = DateTime(n.year, n.month, n.day + 1);
      if (Session.isAdminOrManager) {
        waste = (await WastageRepository.instance.between(from, to)).fold<double>(0, (a, r) => a + r.loss);
        baked = (await ProductionRepository.instance.log(from, to)).length;
      }
    } catch (_) {}
    try {
      party = await repo.partyTotalsNow();
    } catch (e) {
      error ??= e.toString();
    }
    try {
      pending = await repo.pendingSyncCount();
    } catch (e) {
      error ??= e.toString();
    }
    try {
      shop = await repo.shopName();
    } catch (e) {
      error ??= e.toString();
    }
    if (!mounted) return;
    setState(() {
      if (party != null) {
        _toGet = party.toGet;
        _toGive = party.toGive;
      }
      if (pending != null) _pending = pending;
      if (shop != null) _shopName = shop;
      if (orders != null) _orders = orders;
      if (next != null) _next = next;
      if (today != null) _today = today;
      // Is dauran muddat badal di ho to purana jawab nahi.
      if (board != null && period == _period) _board = board;
      if (waste != null) _wasteToday = waste;
      if (baked != null) _bakedToday = baked;
      if (milk != null) _milk = milk;
      _noMenu = noMenu ?? false;
      if (items != null) _items = items;
      if (kit != null) _kit = kit;
      if (siteDue != null) _siteDue = siteDue;
      if (openQuotes != null) _openQuotes = openQuotes;
    });
    if (error != null) _toast(error);
  }

  /// Ek hi search bar: items (rate) AUR parties (customer / supplier) dono ek sath dhundta hai.
  Future<void> _onSearch(String q) async {
    final t = q.trim();
    setState(() => _query = t);
    if (t.isEmpty) {
      setState(() {
        _matches = const [];
        _partyMatches = const [];
      });
      return;
    }
    try {
      _products ??= await DashboardRepository.instance.loadProducts();
    } catch (e) {
      _toast(e.toString());
      return;
    }
    // Parties ka load fail ho jaye to bhi items dikhen.
    try {
      _parties ??= await PartyDashboardRepository.instance.loadParties();
    } catch (_) {}
    // Is dauran user ne aur type kar diya ho to purana jawab na dikhayen.
    if (!mounted || _searchCtrl.text.trim() != t) return;
    setState(() {
      _matches = dashboardSearch(_products!, t);
      _partyMatches = _parties == null
          ? const []
          : dashboardPartySearch(_parties!, t, customers: _showCustomers, suppliers: _showSuppliers);
    });
  }

  /// Header ka Sync button: Settings wala Sync Now (internet nahi => message). Baad mein dashboard refresh.
  Future<void> _syncNow() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    try {
      final summary = await SettingsSync.syncNow();
      if (!mounted) return;
      _toast(summary ?? Loc.t('No internet connection', 'انٹرنیٹ کنکشن نہیں'));
    } catch (_) {
      if (mounted) _toast(Loc.t('Sync failed', 'سنک ناکام'));
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
    if (!mounted) return;
    _products = null;
    _parties = null;
    await _refresh();
    if (_query.isNotEmpty) _onSearch(_searchCtrl.text);
  }

  bool get _canSeeSuppliers => _am.contains(Session.role); // cashier ko supplier screen band

  /// PC sidebar se wapas Dashboard par aaye (yahan ka `_push` nahi chala) — numbers dobara padho.
  void _onRootShown() {
    if (!mounted) return;
    _products = null;
    _parties = null;
    _refresh();
    if (_query.isNotEmpty) _onSearch(_searchCtrl.text);
    _licenseGuard();
  }

  // ------------------------------------------------------------ navigation

  Future<void> _push(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    if (!mounted) return;
    _products = null; // products doosri screen par badal sakte hain
    _parties = null; // baqaya badal gaya ho sakta hai
    _refresh();
    if (_query.isNotEmpty) _onSearch(_searchCtrl.text);
  }

  /// Payment Received / Made: parties load karke seedha picker kholta hai; chunne par us party ka
  /// payment dialog (baqaya "Full due" ke saath) khulta hai.
  Future<void> _quickPayment({required bool forCustomer}) async {
    try {
      final parties = await PartyDashboardRepository.instance.loadParties();
      if (!mounted) return;
      await showPartyPickerForPayment(
        context,
        parties: parties,
        forCustomer: forCustomer,
        onPicked: (r) => _push(PartyTransactionScreen(
          partyId: r.id,
          partyName: r.name,
          isCustomer: r.isCustomer,
          openPayment: true,
          dueHint: r.closing > 0 ? r.closing : 0,
        )),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  void _run(_Action a) {
    if (a.onTap != null) {
      a.onTap!();
    } else if (a.open != null) {
      _push(a.open!());
    } else {
      _toast(Loc.t('Coming soon', 'جلد آ رہا ہے'));
    }
  }

  Future<void> _logout() async {
    await Session.clear();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const LoginScreen()), (_) => false);
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  // ------------------------------------------------------------ quick switch

  Future<void> _openQuickSwitch() async {
    final List<User> users;
    try {
      users = await DashboardRepository.instance.activeUsers();
    } catch (e) {
      _toast(e.toString());
      return;
    }
    if (!mounted || users.isEmpty) return;
    final picked = await showDialog<User>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Switch User', 'یوزر تبدیل کریں')),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [for (final u in users) _switchRow(ctx, u)],
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Cancel', 'منسوخ کریں')))],
      ),
    );
    if (picked == null || !mounted) return;
    await _attemptSwitch(picked);
  }

  Widget _switchRow(BuildContext ctx, User u) {
    final p = _p;
    final isCurrent = u.username == Session.username;
    final roleColor = Color(roleColorValue(u.role));
    final roleLabel = u.role.isEmpty ? '' : u.role[0].toUpperCase() + u.role.substring(1);
    return Opacity(
      opacity: isCurrent ? 0.55 : 1,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          color: p.cardWhite,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: p.border),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: isCurrent ? null : () => Navigator.pop(ctx, u),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              CircleAvatar(
                radius: 19,
                backgroundColor: roleColor,
                child: Text(
                  u.displayName.isEmpty ? '?' : u.displayName.substring(0, 1).toUpperCase(),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    isCurrent ? '${u.displayName} (${Loc.t('Current', 'موجودہ')})' : u.displayName,
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: p.textDark),
                  ),
                  const SizedBox(height: 2),
                  Text(roleLabel, style: TextStyle(fontSize: 11.5, color: roleColor)),
                ]),
              ),
              if (!isCurrent) Icon(Icons.chevron_right, color: p.textMuted),
            ]),
          ),
        ),
      ),
    );
  }

  /// Kotlin attemptQuickSwitch(): pehle fingerprint; na ho / cancel ho / fail ho to us user ka password.
  Future<void> _attemptSwitch(User user) async {
    if (await Biometric.isAvailable()) {
      final ok = await Biometric.authenticate(
        reason: Loc.t('Verify fingerprint to switch to ${user.displayName}',
            '${user.displayName} کے اکاؤنٹ پر جانے کے لیے فنگر پرنٹ سے تصدیق کریں'),
      );
      if (!mounted) return;
      if (ok) {
        await _completeSwitch(user);
        return;
      }
    }
    await _askPassword(user);
  }

  Future<void> _askPassword(User user) async {
    final typed = await showDialog<String>(context: context, builder: (_) => _PasswordDialog(name: user.displayName));
    if (typed == null || !mounted) return;
    final bool ok;
    try {
      ok = await DashboardRepository.instance.verifySwitchPassword(user, typed);
    } catch (e) {
      _toast(e.toString());
      return;
    }
    if (!mounted) return;
    if (ok) {
      await _completeSwitch(user);
    } else {
      _toast(Loc.t('Wrong password', 'غلط پاس ورڈ'));
    }
  }

  /// Kotlin completeQuickSwitch(): session badlo aur dashboard naye role ke hisaab se dobara banao (recreate()).
  Future<void> _completeSwitch(User user) async {
    await DashboardRepository.instance.completeSwitch(user);
    if (!mounted) return;
    _toast(Loc.t('Switched to ${user.displayName}', '${user.displayName} پر سوئچ ہو گیا'));
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const DashboardScreen()), (_) => false);
  }

  // ---------------------------------------------------------------- actions

  /// Kotlin `quickActions` list, usi tarteeb mein.
  List<_Action> _quickActions(AppPalette p) {
    final role = Session.role;
    return [
      if (Business.hasCounter) ...[
      _Action('Counter', 'کاؤنٹر', 'Tap and bill', 'بٹن دبائیں، بل بنائیں', Icons.touch_app_outlined, p.flatPurpleBg, p.flatPurpleFg,
          open: () => const CounterScreen()),
      if (Business.hasMilk)
        _Action('Home Milk', 'گھر کا دودھ', 'Daily delivery & month bill', 'روزانہ دودھ اور مہینے کا بل', Icons.home_outlined,
            p.flatBlueBg, p.flatBlueFg,
            open: () => const MilkRouteScreen(), badge: _milk.pending),
      if (Business.hasMilk && Permissions.can('milk_collection'))
        _Action('Milk Purchase', 'دودھ کی خریداری', 'From gawala, with fat / LR', 'گوالے سے، فیٹ / LR کے ساتھ', Icons.local_shipping_outlined,
            p.flatCoralBg, p.flatCoralFg,
            open: () => const MilkCollectionScreen()),
      if (_am.contains(role))
        _Action('Made Today', 'آج بنایا', Business.isBakery
                ? 'Bread, rusk, cake, mithai'
                : (Business.hasFood ? 'Biryani, samosa, dahi, khoya' : 'Dahi, khoya, ghee'),
            Business.isBakery ? 'ڈبل روٹی، رس، کیک، مٹھائی' : (Business.hasFood ? 'بریانی، سموسے، دہی، کھویا' : 'دہی، کھویا، گھی'), Icons.soup_kitchen_outlined, p.flatAmberBg, p.flatAmberFg,
            open: () => const ProductionScreen()),
      _Action('Menu & Rates', 'مینو اور ریٹ', Business.hasFood && !Business.isBakery ? 'Items, half plate, rates' : 'Items and rates',
          Business.hasFood && !Business.isBakery ? 'آئٹم، آدھی پلیٹ، ریٹ' : 'آئٹم اور ریٹ', Icons.restaurant_menu, p.flatTealBg,
          p.flatTealFg,
          open: () => const MenuScreen()),
      ],
      // Agency mein "Sale" us ki apni screen hai (dukandar + pack); ye aam wali "Counter Sale".
      if (!Business.isAgency || _am.contains(role)) ...[
      _Action(Business.isAgency ? 'Counter Sale' : 'Sale', Business.isAgency ? 'کاؤنٹر سیل' : 'سیل', 'Full bill with khata & units', 'پورا بل، کھاتہ اور یونٹ', Icons.shopping_cart_outlined, p.flatPurpleBg, p.flatPurpleFg,
          open: () => const SaleScreen()),
      _Action('Quick Sale', 'کوئیک سیل', 'Fast single-item sale', 'ایک آئٹم کی تیز سیل', Icons.timer_outlined, p.flatPurpleBg,
          p.flatPurpleFg,
          open: () => const SaleScreen(openQuickSale: true)),
      ], // agency ka salesman sirf "Sale" se (us ki had wahin lagti hai)
      if (role == 'admin')
        _Action('Purchase', 'خریداری', 'Record a purchase', 'خریداری درج کریں', Icons.inventory_2_outlined, p.flatCoralBg, p.flatCoralFg,
            open: () => const RoleGuard(allowed: _admin, child: PurchaseScreen())),
      // Daily Bills (admin/manager) ab seedha dashboard par; Cash in/out dashboard se hata diya
      // (Settings -> Cash & Bank aur Customers & Suppliers se ab bhi khulta hai).
      if (_am.contains(role))
        _Action('Daily Bills', 'روزانہ بلز', 'One bill per customer per day', 'ہر کسٹمر کا دن کا ایک بل', Icons.receipt_long_outlined,
            p.flatAmberBg, p.flatAmberFg,
            open: () => const DailyBillsScreen()),
      // Payments ke do alag tiles: ek tap => seedha party picker (beech ki Customers screen / chooser khatam).
      _Action('Payment\nReceived', 'ادائیگی\nوصول', 'Money received from a customer', 'کسٹمر سے رقم وصول', Icons.south_west, p.flatTealBg,
          p.flatTealFg,
          onTap: () => _quickPayment(forCustomer: true)),
      // Supplier screen cashier ke liye band (PartyTransactionScreen ki tarah).
      if (_am.contains(role))
        _Action('Payment\nMade', 'ادائیگی\nادا', 'Money paid to a supplier', 'سپلائر کو رقم ادا', Icons.north_east, p.flatCoralBg,
            p.flatCoralFg,
            onTap: () => _quickPayment(forCustomer: false)),
      if (Business.hasCounter) ...[
      // Advance orders (advance + delivery date). Badge = aaj ki delivery + der wale.
      _Action(Business.isBakery ? 'Cake Orders' : 'Advance Orders', Business.isBakery ? 'کیک آرڈرز' : 'ایڈوانس آرڈرز', 'Bookings, advance & delivery', 'بکنگ، ایڈوانس اور ڈیلیوری', Icons.event_note_outlined,
          p.flatPinkBg, p.flatPinkFg,
          open: () => const BakeryOrdersScreen(), badge: _orders.dueToday + _orders.late),
      if (_am.contains(role))
        _Action('Wastage', 'ویسٹیج', 'Stale / damaged goods & loss', 'باسی / خراب مال اور نقصان', Icons.delete_sweep_outlined,
            _partyRedBg, _partyRed,
            open: () => const WastageScreen()),
      ],
      if (Business.isHardware) ...[
      _Action('Quotations', 'کوٹیشن', 'Give rates, bill later', 'ریٹ لکھ کر دیں، بل بعد میں', Icons.request_quote_outlined,
          p.flatAmberBg, p.flatAmberFg,
          open: () => const QuotesScreen(), badge: _openQuotes),
      _Action('Items &\nSizes', 'مال اور\nسائز', 'Sizes, rates & stock', 'سائز، ریٹ اور سٹاک', Icons.hardware, p.flatBlueBg,
          p.flatBlueFg,
          open: () => const HardwareItemsScreen(), badge: _sizesOut),
      _Action('Contractor\nSites', 'ٹھیکیدار کی\nسائٹس', 'Each site, its own account', 'ہر سائٹ کا الگ حساب',
          Icons.location_city_outlined, p.flatPurpleBg, p.flatPurpleFg,
          open: () => const SitesScreen()),
      _Action('Mistri\nCommission', 'مستری\nکمیشن', 'Who sent customers, what to pay', 'کس نے گاہک بھیجے، کیا دینا ہے',
          Icons.engineering_outlined, p.flatTealBg, p.flatTealFg,
          open: () => const MistrisScreen()),
      if (Session.isAdmin)
        _Action('Company\nRate Update', 'کمپنی\nریٹ اپڈیٹ', 'Raise all rates by %', 'سب ریٹ ایک ساتھ بدلیں', Icons.price_change_outlined,
            p.flatCoralBg, p.flatCoralFg,
            open: () => const CompanyRatesScreen()),
      _Action('Stock\nReport', 'سٹاک\nرپورٹ', 'What to order, value', 'کیا منگوانا ہے، مالیت', Icons.assessment_outlined,
          p.flatAmberBg, p.flatAmberFg,
          open: () => const HardwareStockReportScreen()),
      _Action('Sariya\nWeight', 'سریا کا\nوزن', 'Sutar and feet to kg', 'سوتر اور فٹ سے کلو', Icons.calculate_outlined, p.flatPurpleBg,
          p.flatPurpleFg,
          open: () => const SariyaCalcScreen()),
      _Action('Barcode\nStickers', 'بارکوڈ\nاسٹیکر', 'Print size labels', 'سائز لیبل پرنٹ', Icons.qr_code_2, p.flatBlueBg,
          p.flatBlueFg,
          open: () => const LabelPrintScreen()),
      ],
      for (final l in bizLinks())
        _Action(l.en, l.ur, l.subEn, l.subUr, l.icon, bizTone(p, l.tone).$1, bizTone(p, l.tone).$2,
            open: l.open, badge: _kit?.badges[l.id] ?? 0),
      _Action('Customers &\nSuppliers', 'گاہک اور\nسپلائر', 'Manage ledgers & dues', 'کھاتے اور بقایا', Icons.people_outline, p.flatPinkBg,
          p.flatPinkFg,
          open: () => const PartyDashboardScreen()),
      _Action('Low Stock', 'کم اسٹاک', 'Items needing restock', 'دوبارہ منگوانے والی اشیاء', Icons.warning_amber_rounded, _partyRedBg,
          _partyRed,
          open: () => Business.isAgency ? const BtItemsScreen(lowOnly: true) : const StockReportScreen(lowStockOnly: true), // agency: pack mein
          badge: Business.isAgency ? _kit?.badges['bt_items'] ?? 0 : 0),
      // Kotlin jaisa: Items tile sab roles ko (koi gate nahi). ItemsScreen ke andar cashier ko cost nahi
      // dikhta aur add/edit/delete sirf admin (lib/screens/items_screen.dart, items_repository.dart).
      _Action('Items', 'آئٹمز', 'Products, categories & units', 'پروڈکٹس، کیٹیگریز اور یونٹس', Icons.list_alt, p.flatBlueBg, p.flatBlueFg,
          open: () => const ItemsScreen()),
      if (_am.contains(role))
        _Action('Backup', 'بیک اپ', 'Export data (CSV + PDF)', 'ڈیٹا ایکسپورٹ', Icons.save_outlined, p.flatBlueBg, p.flatBlueFg,
            open: () => const BackupExportScreen()),
      _Action('Day book', 'روزنامچہ', 'View daily ledger', 'روزانہ کھاتہ', Icons.menu_book_outlined, p.flatTealBg, p.flatTealFg,
          open: () => const DayBookScreen()),
      if (showsLogoutTile(role))
        _Action('Logout', 'لاگ آؤٹ', 'Sign out of this session', 'اس سیشن سے سائن آؤٹ کریں', Icons.logout, _partyRedBg, _partyRed,
            onTap: _logout),
    ];
  }

  // ------------------------------------------------------------------ build

  /// Hardware ka maal yahin, baqi karobar ka biz_kit se. Mobile / dawai / khana: har cheez apne naam se.
  static List<TopGroup> _groups(List<HwItem> items, BizDash? kit) => Business.isHardware
      ? [
          for (final a in items)
            TopGroup(key: a.key, name: a.item, brand: a.company, category: hwG(a.group), products: [for (final v in a.variants) v.product]),
        ]
      : (Business.hasKit ? (kit?.groups ?? const []) : const []);

  Future<void> _setPeriod(DashPeriod v) async {
    if (v == _period) return;
    setState(() => _period = v);
    try {
      final b = await DashboardBoardRepository.instance.load(v, groups: _groups(_items, _kit));
      if (mounted && _period == v) setState(() => _board = b);
    } catch (e) {
      _toast(e.toString());
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
        valueListenable: DashboardPrefs.boardStyle,
        builder: (context, _, __) => _updateBackGuard(_buildBody(context)),
      );

  final Set<String> _shown = {}; // Classic: jin ki chhupi raqam abhi dikh rahi hai (sale / get / give)

  /// Extension (dashboard_home.dart) se setState.
  void _set(VoidCallback f) => setState(f);

  /// Phone: ek ke neeche ek. Tablet / PC: baayen menu (PC par DesktopShell ka apna), upar patti, 4 card,
  /// chart ke saath live sales, phir top maal ki table. Har karobar ka apna board aur apne figures.
  Widget _buildBody(BuildContext context) {
    final p = _p;
    final mq = MediaQuery.of(context);
    // Settings > Dashboard design: naya board ya pehle wala.
    if (!DashboardPrefs.useBoard(mq.size.width)) return _homeBody(p, mq);
    final tablet = !DesktopPrefs.isDesktop && mq.size.width >= 700;
    final menu = tablet || DesktopPrefs.wide(mq.size.width); // baayen menu maujood hai
    final page = RefreshIndicator(
      color: ThemeManager.gold,
      onRefresh: _refresh,
      child: LayoutBuilder(builder: (context, c) {
        final pad = c.maxWidth >= 640 ? 18.0 : 12.0;
        final w = c.maxWidth - pad * 2;
        final wide = w >= 600;
        // Orders, repairing aur expiry aaj ka kaam hai: table se pehle. Khatam maal baad mein.
        final boardFirst = Business.hasCounter || Business.isMobile || Business.isPharmacy;
        return ListView(
          padding: EdgeInsets.fromLTRB(pad, wide ? 14 : 10, pad, 28 + mq.padding.bottom),
          children: [
            _topBar(p, wide: wide),
            if (_query.isNotEmpty) _unifiedResults(p),
            if (_noMenu) _starterCard(p),
            const SizedBox(height: 14),
            _statCards(p, w),
            const SizedBox(height: 14),
            if (menu) ...[_quickRow(), const SizedBox(height: 14)],
            ..._chartAndLive(p, w, menu: menu, textScale: mq.textScaler.scale(1)),
            if (boardFirst) ..._boardSection(p),
            if (DashboardBoardRepository.canSeePeriods) ...[
              const SizedBox(height: 14),
              DashPanel(
                title: Loc.t('Top Selling Items', 'سب سے زیادہ بکنے والا مال'),
                subtitle: DashPeriodPicker.label(_period),
                padding: EdgeInsets.zero,
                child: DashTopTable(items: _board?.top ?? const [], onTap: _openTop, icon: _itemIcon, showStock: !Business.hasCounter),
              ),
            ],
            if (!boardFirst) ..._boardSection(p),
            PremiumSection(Loc.t('TODAY & DUES', 'آج اور لین دین')),
            _kpis(p, dashboardColumns(w)),
            if (_pending > 0) _syncPendingLabel(),
          ],
        );
      }),
    );
    final body = tablet
        ? Row(children: [
            SizedBox(
              width: mq.size.width >= 1000 ? 224 : 76,
              child: ShellSidebar(
                items: shellNavItems(),
                activeId: 'dashboard',
                collapsed: mq.size.width < 1000,
                onTap: (i) {
                  final screen = i.screen;
                  if (screen != null) _push(screen());
                },
                onLogout: _confirmLogout,
              ),
            ),
            Expanded(child: SafeArea(left: false, child: page)),
          ])
        : SafeArea(bottom: false, child: page);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () => _searchFocus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.f5): _onRootShown,
      },
      child: Focus(
        autofocus: DesktopPrefs.isDesktop,
        skipTraversal: true,
        child: Scaffold(backgroundColor: p.bg, body: body),
      ),
    );
  }

  IconData get _itemIcon => switch (Business.current) {
        Business.hardware => Icons.hardware,
        Business.agri => Icons.compost,
        Business.agency => Icons.local_drink_outlined,
        Business.cloth || Business.garments => Icons.checkroom_outlined,
        Business.mobile => Icons.phone_android,
        Business.pharmacy => Icons.medication_outlined,
        Business.footwear => Icons.straighten,
        _ => Icons.restaurant_menu,
      };

  Future<void> _confirmLogout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(Loc.t('Logout?', 'لاگ آؤٹ کریں؟')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(Loc.t('Cancel', 'منسوخ کریں'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(Loc.t('Logout', 'لاگ آؤٹ'))),
        ],
      ),
    );
    if (ok == true) await _logout();
  }

  void _openTop(TopItem x) {
    final k = x.groupKey;
    if (k != null && Business.isHardware) {
      _push(HardwareItemScreen(itemKey: k));
    } else if (k != null && _kit?.openItem != null) {
      _push(_kit!.openItem!(k));
    } else if (x.barcode != null) {
      _push(ItemSearchScreen(preselectBarcode: x.barcode!));
    }
  }

  /// Karobar ka apna board: khatam size / rang, repairing, expiry ya advance orders.
  List<Widget> _boardSection(AppPalette p) {
    final k = _kit;
    if (Business.isHardware) return [_boardTitle(), _restock.isEmpty ? _emptyBoard(p) : _restockStrip(p)];
    if (!Business.hasKit) return [_bakeBoardTitle(), _next.isEmpty ? _emptyBoard(p) : _deliveryStrip(p)];
    if (k == null) return const [];
    return [
      _kitTitle(k),
      if (k.cards.isEmpty)
        _emptyBoard(p)
      else
        SizedBox(
          height: 150,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: k.cards.length > 12 ? 12 : k.cards.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (_, i) => _kitCard(p, k.cards[i], width: 236),
          ),
        ),
    ];
  }

  // ------------------------------------------------------------ upar ki patti

  Widget _topBar(AppPalette p, {required bool wide}) {
    final shop = _shopName.isEmpty ? _defaultShopName : _shopName;
    final role = Session.role;
    final who = (Session.username ?? '').trim();
    Widget icon(IconData i, String tip, VoidCallback? onTap, {bool dot = false, bool busy = false}) => IconButton(
          tooltip: tip,
          visualDensity: VisualDensity.compact,
          onPressed: onTap,
          icon: busy
              ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: p.teal))
              : Badge(isLabelVisible: dot, smallSize: 8, backgroundColor: p.red, child: Icon(i, size: 21, color: p.textMuted)),
        );
    final title = Row(children: [
      const HannaBusinessLogo(size: 38),
      const SizedBox(width: 10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(shop, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: p.textDark)),
          Text(
              [
                DateFormat('EEE, d MMM').format(DateTime.now()),
                Business.name(Business.current),
                if (who.isNotEmpty) '$who (${role.isEmpty ? '' : role[0].toUpperCase() + role.substring(1)})',
              ].join('  •  '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: p.textMuted)),
        ]),
      ),
    ]);
    final icons = Row(mainAxisSize: MainAxisSize.min, children: [
      icon(Icons.sync, Loc.t('Sync now', 'ابھی سنک کریں'), _syncing ? null : _syncNow, dot: _pending > 0, busy: _syncing),
      icon(Icons.swap_horiz, Loc.t('Switch user', 'یوزر تبدیل کریں'), _openQuickSwitch),
      icon(Icons.settings_outlined, Loc.t('Settings', 'سیٹنگز'), () => _push(const SettingsScreen())),
    ]);
    final newSale = FilledButton.icon(
      onPressed: () => _push(Business.isAgency ? const BtBillScreen() : Business.hasCounter ? const CounterScreen() : const SaleScreen()),
      icon: Icon(Business.hasCounter ? Icons.touch_app_outlined : Icons.add, size: 19),
      label: Text(Business.hasCounter ? Loc.t('Counter', 'کاؤنٹر') : Loc.t('New Sale', 'نئی سیل')),
    );
    return Material(
      color: p.cardWhite,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.border)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
        child: wide
            ? Row(children: [
                Expanded(flex: 4, child: title),
                const SizedBox(width: 12),
                Expanded(flex: 5, child: _searchBar(p)),
                const SizedBox(width: 6),
                icons,
                const SizedBox(width: 6),
                newSale,
              ])
            : Column(children: [
                Row(children: [Expanded(child: title), icons]),
                const SizedBox(height: 10),
                Row(children: [Expanded(child: _searchBar(p)), const SizedBox(width: 8), newSale]),
              ]),
      ),
    );
  }

  // ------------------------------------------------------------ figure cards, chart

  static final _money = NumberFormat('#,##0');
  String _rs(double v) => 'Rs ${_money.format(v.round())}';

  /// Is karobar ka sab se aham number (munafa na dikhe to chautha card).
  (String value, String label) get _mainFigure {
    if (Business.isHardware) return ('$_sizesOut', Loc.t('Sizes finished', 'ختم سائز'));
    final f = _kit?.figures ?? const [];
    if (Business.hasKit) return f.isEmpty ? ('0', '') : f.first;
    return ('${_orders.late + _orders.dueToday}', Loc.t('Orders due today', 'آج کے آرڈرز'));
  }

  Widget _statCards(AppPalette p, double width) {
    final b = _board;
    final n = b?.now ?? const DashFigures(), o = b?.before ?? const DashFigures();
    final full = DashboardBoardRepository.canSeePeriods;
    final vs = switch (_period) {
      DashPeriod.days30 => Loc.t('vs previous 30 days', 'پچھلے 30 دن سے'),
      DashPeriod.months3 => Loc.t('vs previous 3 months', 'پچھلے 3 ماہ سے'),
      _ => Loc.t('vs last year', 'پچھلے سال سے'),
    };
    final today = _rs(_today?.sale ?? 0);
    final sales = DashboardBoardRepository.canSeeLive ? () => _push(const SaleHistoryScreen()) : null;
    final main = _mainFigure;
    final mainCard = DashStatCard(icon: _itemIcon, label: main.$2, value: main.$1, fg: p.flatTealFg, bg: p.flatTealBg);
    final average = DashStatCard(
        icon: Icons.insert_chart_outlined, label: Loc.t('Average bill', 'اوسط بل'), value: _rs(n.average),
        change: full ? percentChange(n.average, o.average) : null, hint: full ? vs : null, fg: p.flatAmberFg, bg: p.flatAmberBg);
    final cards = full
        ? [
            DashStatCard(
                icon: Icons.payments_outlined, label: Loc.t('Total sale', 'کل سیل'), value: _rs(n.sale), change: percentChange(n.sale, o.sale),
                hint: Loc.t('Today $today', 'آج $today'), fg: p.flatPinkFg, bg: p.flatPinkBg, onTap: sales),
            DashStatCard(
                icon: Icons.receipt_long_outlined, label: Loc.t('Total bills', 'کل بل'), value: _money.format(n.bills),
                change: percentChange(n.bills.toDouble(), o.bills.toDouble()),
                hint: Business.hasSizes ? SizedKind.t('${dashQty(n.pieces)} pairs sold', '${dashQty(n.pieces)} جوڑے بکے') : vs,
                fg: p.flatPurpleFg, bg: p.flatPurpleBg, onTap: sales),
            average,
            if (n.profit != null)
              DashStatCard(
                  icon: Icons.account_balance_wallet_outlined, label: Loc.t('Net profit', 'خالص منافع'), value: dashRs(n.profit!),
                  change: percentChange(n.profit!, o.profit ?? 0), hint: Loc.t('after expenses', 'اخراجات کے بعد'), fg: p.flatTealFg, bg: p.flatTealBg)
            else
              mainCard,
          ]
        : [
            DashStatCard(icon: Icons.payments_outlined, label: Loc.t("Today's sale", 'آج کی سیل'), value: _rs(n.sale), fg: p.flatPinkFg, bg: p.flatPinkBg),
            DashStatCard(icon: Icons.receipt_long_outlined, label: Loc.t('Bills today', 'آج کے بل'), value: '${n.bills}', fg: p.flatPurpleFg, bg: p.flatPurpleBg),
            average,
            mainCard,
          ];
    final cols = width >= 600 ? 4 : 2;
    final w = (width - (cols - 1) * 12) / cols;
    return Wrap(spacing: 12, runSpacing: 12, children: [for (final c in cards) SizedBox(width: w, child: c)]);
  }

  List<Widget> _chartAndLive(AppPalette p, double w, {required bool menu, required double textScale}) {
    final b = _board;
    final beside = w >= 600;
    final chart = !DashboardBoardRepository.canSeePeriods
        ? null
        : DashPanel(
            title: Loc.t('SALE VS EXPENSES', 'سیل اور اخراجات'),
            subtitle: Loc.t('Tap the chart for exact figures', 'اصل رقم کے لیے چارٹ دبائیں'),
            trailing: DashPeriodPicker(value: _period, onChanged: _setPeriod),
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            child: b == null
                ? const SizedBox(height: 250, child: Center(child: CircularProgressIndicator()))
                : DashChart(data: b, height: beside ? 336 : 210),
          );
    final live = !DashboardBoardRepository.canSeeLive
        ? null
        : DashPanel(
            title: Loc.t('Live Sales', 'تازہ سیل'),
            padding: EdgeInsets.zero,
            child: DashLiveSales(sales: b?.live ?? const [], onOpen: () => _push(const SaleHistoryScreen())),
          );
    // Phone par baayen menu nahi, is liye kaam ke button chart ke foran baad.
    final actions = menu
        ? const <Widget>[]
        : [
            PremiumSection(Loc.t('SHOP', 'دکان')),
            _grid(_quickActions(p), dashboardColumns(w), p, extent: 50 + 96 * textScale),
            const SizedBox(height: 14),
          ];
    if (beside && chart != null && live != null) {
      return [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: chart),
          const SizedBox(width: 14),
          SizedBox(width: w >= 940 ? 330 : 236, child: live),
        ]),
        ...actions,
      ];
    }
    return [if (chart != null) chart, ...actions, if (live != null) live];
  }

  /// Menu wali screen par rozana ke tez button (jo menu mein seedhe nahi).
  Widget _quickRow() {
    Widget b(IconData i, String t, VoidCallback f) => OutlinedButton.icon(onPressed: f, icon: Icon(i, size: 18), label: Text(t));
    return Wrap(spacing: 10, runSpacing: 8, children: [
      if (Business.isHardware && Session.isAdmin)
        b(Icons.add_box_outlined, Loc.t('New Item', 'نیا آئٹم'), () => _push(const HardwareItemFormScreen())),
      if (Business.hasKit)
        for (final x in bizPills()) b(x.icon, Loc.t(x.en, x.ur), () => _push(x.open())),
      if (Business.hasCounter) b(Icons.event_note_outlined, Loc.t('Order', 'آرڈر'), () => _push(const BakeryOrderFormScreen())),
      b(Icons.south_west, Loc.t('Payment Received', 'ادائیگی وصول'), () => _quickPayment(forCustomer: true)),
      if (_canSeeSuppliers) b(Icons.north_east, Loc.t('Payment Made', 'ادائیگی ادا'), () => _quickPayment(forCustomer: false)),
    ]);
  }

  // ------------------------------------------------------------ bake board (agle orders)

  Widget _boardTitle() => PremiumSection(
        Loc.t('SIZES TO ORDER', 'منگوانے والے سائز'),
        trailing: TextButton(
          onPressed: () => _push(const HardwareStockReportScreen()),
          child: Text(Loc.t('Full list', 'پوری لسٹ')),
        ),
      );

  Widget _kitTitle(BizDash k) => PremiumSection(
        k.boardTitle,
        trailing: TextButton(onPressed: () => _push(k.boardOpen()), child: Text(k.boardAll)),
      );

  Widget _kitCard(AppPalette p, BizCard c, {double? width}) {
    final color = c.bad ? p.red : (c.good ? p.flatTealFg : p.amber);
    return SizedBox(
      width: width,
      height: 150,
      child: Material(
        color: p.cardWhite,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: c.bad ? p.red.withValues(alpha: 0.5) : p.border),
        ),
        child: InkWell(
          customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          onTap: () => _push(c.open()),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
                child: Text(c.chip, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 0.3)),
              ),
              const SizedBox(height: 10),
              Text(c.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.textDark)),
              const SizedBox(height: 2),
              Text(c.sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
              const Spacer(),
              Row(children: [
                Expanded(
                  child: Text(c.left,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: p.textMuted, fontWeight: FontWeight.w700)),
                ),
                Text(c.right, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: p.teal)),
              ]),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _bakeBoardTitle() => PremiumSection(
        Business.isBakery ? Loc.t('CAKE ORDERS', 'کیک آرڈرز') : Loc.t('ADVANCE ORDERS', 'ایڈوانس آرڈرز'),
        trailing: TextButton(
          onPressed: () => _push(const BakeryOrdersScreen()),
          child: Text(Loc.t('All orders', 'سب آرڈرز')),
        ),
      );

  Widget _emptyBoard(AppPalette p) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
            color: p.cardWhite, borderRadius: BorderRadius.circular(20), border: Border.all(color: p.border)),
        child: Row(children: [
          Icon(Icons.event_note_outlined, color: p.textMuted),
          const SizedBox(width: 12),
          Expanded(child: Text(
                  Business.hasKit
                      ? (_kit?.emptyText ?? '')
                      : Business.isHardware
                      ? (_items.isEmpty
                          ? Loc.t('No items yet — add one with New Item', 'ابھی کوئی آئٹم نہیں — نیا آئٹم سے بنائیں')
                          : Loc.t('All sizes in stock', 'سب سائز موجود ہیں'))
                      : Loc.t('No open orders', 'کوئی کھلا آرڈر نہیں'),
                  style: TextStyle(color: p.textMuted))),
        ]),
      );

  Widget _deliveryStrip(AppPalette p) => SizedBox(
        height: 150,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: _next.length,
          separatorBuilder: (_, __) => const SizedBox(width: 10),
          itemBuilder: (_, i) => _deliveryCard(p, _next[i], width: 236),
        ),
      );

  /// Ek order: waqt chip (gold), status, customer, item, baqi raqam.
  Widget _deliveryCard(AppPalette p, BakeryOrder o, {double? width}) {
    final now = DateTime.now();
    final t = o.deliveryTime;
    final today = DateTime(now.year, now.month, now.day);
    final late = t.isBefore(now);
    final day = late
        ? Loc.t('LATE', 'لیٹ')
        : (t.isBefore(today.add(const Duration(days: 1)))
            ? Loc.t('TODAY', 'آج')
            : (t.isBefore(today.add(const Duration(days: 2))) ? Loc.t('TOMORROW', 'کل') : DateFormat('d MMM').format(t)));
    final ready = o.status == BakeryOrderStatus.ready;
    final accent = late ? p.red : (ready ? p.flatTealFg : p.teal);
    return SizedBox(
      width: width,
      height: 150,
      child: Material(
        color: p.cardWhite,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: late ? p.red.withValues(alpha: 0.5) : p.border),
        ),
        child: InkWell(
          customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          onTap: () => _push(const BakeryOrdersScreen()),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(color: accent.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
                  child: Text('$day  ${DateFormat('h:mm a').format(t)}',
                      style: TextStyle(color: accent, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 0.3)),
                ),
                const Spacer(),
                Icon(ready ? Icons.check_circle : (o.homeDelivery ? Icons.delivery_dining : Icons.storefront_outlined),
                    size: 18, color: ready ? p.flatTealFg : p.textMuted),
              ]),
              const SizedBox(height: 10),
              Text(o.customerName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.textDark)),
              const SizedBox(height: 2),
              Text(
                [o.item, if (o.weight > 0) '${o.weight == o.weight.roundToDouble() ? o.weight.round() : o.weight} ${o.weightUnit}']
                    .join(' • '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: p.textMuted),
              ),
              const Spacer(),
              Row(children: [
                Text(o.number, style: TextStyle(fontSize: 11, color: p.textMuted, fontWeight: FontWeight.w700)),
                const Spacer(),
                Text(
                  o.balance > 0 ? '${Loc.t('Due', 'باقی')} ${_rs(o.balance)}' : Loc.t('PAID', 'ادا شدہ'),
                  style: TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w900, color: o.balance > 0 ? p.red : p.flatTealFg),
                ),
              ]),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _restockStrip(AppPalette p) => SizedBox(
        height: 150,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: _restock.length > 12 ? 12 : _restock.length,
          separatorBuilder: (_, __) => const SizedBox(width: 10),
          itemBuilder: (_, i) => _restockCard(p, _restock[i], width: 236),
        ),
      );

  /// Ek item: naam, khatam (laal) aur kam (peela) size.
  Widget _restockCard(AppPalette p, HwItem a, {double? width}) {
    String c(HwVariant v) => v.label.isEmpty ? '—' : v.label;
    final out = {for (final v in a.outOfStock) c(v)}.toList();
    final low = {for (final v in a.low) c(v)}.difference(out.toSet()).toList();
    return SizedBox(
      width: width,
      height: 150,
      child: Material(
        color: p.cardWhite,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: out.isNotEmpty ? p.red.withValues(alpha: 0.5) : p.border),
        ),
        child: InkWell(
          customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          onTap: () => _push(HardwareItemScreen(itemKey: a.key)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                      color: (out.isNotEmpty ? p.red : p.amber).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10)),
                  child: Text(
                      out.isNotEmpty
                          ? Loc.t('${out.length} FINISHED', '${out.length} ختم')
                          : Loc.t('${low.length} LOW', '${low.length} کم'),
                      style: TextStyle(
                          color: out.isNotEmpty ? p.red : p.amber,
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.3)),
                ),
                const Spacer(),
                HardwareMark(size: 20, color: p.textMuted),
              ]),
              const SizedBox(height: 10),
              Text(a.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.textDark)),
              const SizedBox(height: 2),
              Text(
                [
                  if (out.isNotEmpty) '${Loc.t('Out', 'ختم')}: ${out.join(', ')}',
                  if (low.isNotEmpty) '${Loc.t('Low', 'کم')}: ${low.join(', ')}',
                ].join('  •  '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: p.textMuted),
              ),
              const Spacer(),
              Row(children: [
                Text(hwG(a.group), style: TextStyle(fontSize: 11, color: p.textMuted, fontWeight: FontWeight.w700)),
                const Spacer(),
                Text(Loc.t('${a.variants.length} sizes', '${a.variants.length} سائز'),
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: p.teal)),
              ]),
            ]),
          ),
        ),
      ),
    );
  }

  /// Nayi dukaan: pehla kaam menu.
  Widget _starterCard(AppPalette p) => Container(
        margin: const EdgeInsets.only(top: 16),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: p.savedHighlightBg, borderRadius: BorderRadius.circular(20), border: Border.all(color: p.teal)),
        child: Row(children: [
          Icon(Icons.restaurant_menu, color: p.teal),
          const SizedBox(width: 12),
          Expanded(
            child: Text(Loc.t('Start here: make your menu and write rates', 'یہاں سے شروع کریں: مینو بنائیں اور ریٹ لکھیں'),
                style: TextStyle(color: p.textDark, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 8),
          FilledButton(onPressed: () => _push(const MenuScreen()), child: Text(Loc.t('MENU', 'مینو'))),
        ]),
      );

  // ------------------------------------------------------------ KPIs

  Widget _kpis(AppPalette p, int cols) {
    final tiles = <Widget>[
      if (Business.hasMilk) ...[
        if (Permissions.can('milk_collection'))
          KpiTile(
            icon: Icons.local_shipping_outlined,
            label: Loc.t('Milk received today', 'آج دودھ آیا'),
            value: milkQty(_milk.collected),
            color: p.flatCoralFg,
            soft: p.flatCoralBg,
            onTap: () => _push(const MilkCollectionScreen()),
          ),
        KpiTile(
          icon: Icons.home_outlined,
          label: Loc.t('Milk to homes today', 'آج گھروں کو دودھ'),
          value: milkQty(_milk.delivered),
          hint: _milk.pending > 0 ? Loc.t('${_milk.pending} homes remaining', '${_milk.pending} گھر باقی') : null,
          color: p.flatBlueFg,
          soft: p.flatBlueBg,
          onTap: () => _push(const MilkRouteScreen()),
        ),
      ],
      KpiTile(
        icon: Icons.south_west,
        label: Loc.t("You'll get", 'آپ کو ملنا ہے'),
        value: _rs(_toGet),
        color: p.flatTealFg,
        soft: p.flatTealBg,
        onTap: () => _push(const PartyDashboardScreen()),
      ),
      KpiTile(
        icon: Icons.north_east,
        label: Loc.t("You'll give", 'آپ کو دینا ہے'),
        value: _rs(_toGive),
        color: p.red,
        soft: p.flatCoralBg,
        onTap: () => _push(const PartyDashboardScreen()),
      ),
      if (Business.isHardware) ...[
      KpiTile(
        icon: Icons.location_city_outlined,
        label: Loc.t('Due on sites', 'سائٹس پر بقایا'),
        value: _rs(_siteDue),
        color: p.flatPurpleFg,
        soft: p.flatPurpleBg,
        onTap: () => _push(const SitesScreen()),
      ),
      ],
      if (Business.hasKit)
        for (final k in _kit?.kpis ?? const <BizKpi>[])
          KpiTile(
            icon: k.icon,
            label: k.label,
            value: k.value,
            hint: k.hint,
            color: bizTone(p, k.tone).$2,
            soft: bizTone(p, k.tone).$1,
            onTap: () => _push(k.open()),
          ),
      if (Business.hasCounter)
        KpiTile(
        icon: Icons.event_note_outlined,
        label: Loc.t('Open orders', 'کھلے آرڈرز'),
        value: '${_orders.open}',
        hint: Loc.t('${_orders.ready} ready • ${_rs(_orders.balanceDue)} due', '${_orders.ready} تیار • ${_rs(_orders.balanceDue)} باقی'),
        color: p.flatPinkFg,
        soft: p.flatPinkBg,
        onTap: () => _push(const BakeryOrdersScreen()),
      ),
      if (_today?.profit != null)
        KpiTile(
          icon: Icons.trending_up,
          label: Loc.t("Today's profit", 'آج کا منافع'),
          value: _rs(_today!.profit!),
          hint: Loc.t('Sale − cost of goods', 'سیل − مال کی لاگت'),
          color: p.flatAmberFg,
          soft: p.flatAmberBg,
        ),
      if (Business.isHardware) ...[
      if (_am.contains(Session.role))
        KpiTile(
          icon: Icons.inventory_2_outlined,
          label: Loc.t('Stock value', 'سٹاک کی مالیت'),
          value: _rs(_stockValue),
          hint: Loc.t('at cost', 'لاگت پر'),
          color: p.flatAmberFg,
          soft: p.flatAmberBg,
          onTap: () => _push(const HardwareStockReportScreen()),
        ),
      KpiTile(
        icon: Icons.production_quantity_limits,
        label: Loc.t('Sizes finished', 'ختم سائز'),
        value: '$_sizesOut',
        hint: Loc.t('${_restock.length} items to restock', '${_restock.length} آئٹم منگوانے ہیں'),
        color: p.red,
        soft: p.flatCoralBg,
        onTap: () => _push(const HardwareStockReportScreen()),
      ),
      ],
      if (Business.hasCounter) ...[
      if (_am.contains(Session.role))
        KpiTile(
          icon: Icons.soup_kitchen_outlined,
          label: Loc.t('Made today', 'آج تیار ہوا'),
          value: '$_bakedToday',
          hint: Loc.t('production entries', 'پروڈکشن اندراج'),
          color: p.flatAmberFg,
          soft: p.flatAmberBg,
          onTap: () => _push(const ProductionScreen()),
        ),
      if (_am.contains(Session.role))
        KpiTile(
          icon: Icons.delete_sweep_outlined,
          label: Loc.t('Wastage today', 'آج کا ویسٹیج'),
          value: _rs(_wasteToday),
          hint: Loc.t('loss at cost', 'لاگت پر نقصان'),
          color: p.red,
          soft: p.flatCoralBg,
          onTap: () => _push(const WastageScreen()),
        ),
      ],
    ];
    return LayoutBuilder(builder: (context, c) {
      final n = cols < 2 ? 2 : (cols > 3 ? 3 : cols);
      final w = (c.maxWidth - (n - 1) * 12) / n;
      return Wrap(spacing: 12, runSpacing: 12, children: [for (final t in tiles) SizedBox(width: w, child: t)]);
    });
  }

  Widget _searchBar(AppPalette p) {
    final fg = p.textDark;
    final muted = p.textMuted;
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 4, 8, 4),
      decoration: BoxDecoration(
        color: p.fieldFill,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border),
      ),
      child: Row(children: [
        Icon(Icons.search, size: 20, color: p.textMuted),
        const SizedBox(width: 10),
        Expanded(
          child: TextField(
            controller: _searchCtrl,
            focusNode: _searchFocus,
            onChanged: _onSearch,
            textInputAction: TextInputAction.search,
            cursorColor: p.teal,
            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: fg),
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(vertical: 9),
              hintText: _canSeeSuppliers
                  ? Loc.t('Search item, customer, supplier…', 'آئٹم، کسٹمر، سپلائر سرچ کریں…')
                  : Loc.t('Search item, customer…', 'آئٹم، کسٹمر سرچ کریں…'),
              hintStyle: TextStyle(color: muted, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        if (_query.isNotEmpty)
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.close, size: 18, color: muted),
            onPressed: () {
              _searchCtrl.clear();
              _onSearch('');
            },
          ),
      ]),
    );
  }

  /// Ek search ke nateeje: pehle Items (rate), phir Parties (chips ke sath).
  Widget _unifiedResults(AppPalette p) {
    Widget header(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 4),
          child: Text(text, style: TextStyle(fontSize: 11.5, letterSpacing: 0.6, fontWeight: FontWeight.bold, color: p.textMuted)),
        );
    Widget empty(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 12),
          child: Text(text, style: TextStyle(fontSize: 13, color: p.textMuted)),
        );
    return Container(
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        color: p.cardWhite,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: p.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        header(Loc.t('ITEMS', 'آئٹمز')),
        if (_matches.isEmpty) empty(Loc.t('No matching items', 'کوئی آئٹم نہیں ملا')) else _itemRows(p),
        Divider(height: 1, thickness: 1, color: p.border),
        header(Loc.t('PARTIES', 'پارٹیاں')),
        if (_canSeeSuppliers)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 0),
            child: Wrap(spacing: 8, children: [
              _partyChip(p, Loc.t('All', 'سب'), _showCustomers && _showSuppliers, () => _setPartyFilter(true, true)),
              _partyChip(p, Loc.t('Customers', 'کسٹمرز'), _showCustomers && !_showSuppliers, () => _setPartyFilter(true, false)),
              _partyChip(p, Loc.t('Suppliers', 'سپلائرز'), !_showCustomers && _showSuppliers, () => _setPartyFilter(false, true)),
            ]),
          ),
        if (_partyMatches.isEmpty)
          empty(Loc.t('No matching party', 'کوئی پارٹی نہیں ملی'))
        else
          Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: _partyResults(p)),
        const SizedBox(height: 6),
      ]),
    );
  }

  /// Kotlin runItemSearch(): pehle 6 match; tap => ItemSearchScreen usi item par khuli hui.
  Widget _itemRows(AppPalette p) {
    return Column(children: [
      for (var i = 0; i < _matches.length; i++) ...[
        InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => _push(ItemSearchScreen(preselectBarcode: _matches[i].barcode)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Row(children: [
              Expanded(
                child: Text(_matches[i].name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: p.textDark)),
              ),
              const SizedBox(width: 10),
              Text(dashboardAmount(_matches[i].salePrice),
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: p.flatBlueFg)),
            ]),
          ),
        ),
        if (i != _matches.length - 1) Divider(height: 1, thickness: 1, indent: 18, endIndent: 18, color: p.border),
      ],
    ]);
  }

  void _setPartyFilter(bool customers, bool suppliers) {
    setState(() {
      _showCustomers = customers;
      _showSuppliers = suppliers;
    });
    if (_query.isNotEmpty) _onSearch(_searchCtrl.text);
  }

  Widget _partyChip(AppPalette p, String label, bool selected, VoidCallback onTap) {
    return ChoiceChip(
      label: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: selected ? p.flatPinkFg : p.textMuted)),
      selected: selected,
      selectedColor: p.flatPinkBg,
      backgroundColor: p.cardWhite,
      side: BorderSide(color: p.border),
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      onSelected: (_) => onTap(),
    );
  }

  Widget _partyResults(AppPalette p) {
    if (_partyMatches.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
        child: Text(Loc.t('No matching party', 'کوئی پارٹی نہیں ملی'), style: TextStyle(fontSize: 13, color: p.textMuted)),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(children: [
        for (var i = 0; i < _partyMatches.length; i++) ...[
          _partyRow(p, _partyMatches[i]),
          if (i != _partyMatches.length - 1) Divider(height: 1, thickness: 1, color: p.border),
        ],
      ]),
    );
  }

  Widget _partyRow(AppPalette p, PartyRow r) {
    final settled = r.isSettled;
    final color = settled ? p.textMuted : (r.isGive ? _partyRed : _partyGreen);
    final status = settled
        ? Loc.t('Settled', 'برابر')
        : (r.isGive ? Loc.t("You'll give", 'دینا ہے') : Loc.t("You'll get", 'ملنا ہے'));
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => _push(PartyTransactionScreen(
        partyId: r.id,
        partyName: r.name,
        isCustomer: r.isCustomer,
        dueHint: r.closing > 0 ? r.closing : 0,
      )),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: p.textDark)),
              const SizedBox(height: 3),
              Text(
                [
                  r.isCustomer ? Loc.t('Customer', 'کسٹمر') : Loc.t('Supplier', 'سپلائر'),
                  if (r.phone.isNotEmpty) r.phone,
                ].join(' • '),
                style: TextStyle(fontSize: 11, color: p.textMuted),
              ),
            ]),
          ),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(dashboardAmount(r.closing.abs()), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: color)),
            const SizedBox(height: 3),
            Text(status, style: TextStyle(fontSize: 11, color: color)),
          ]),
        ]),
      ),
    );
  }

  /// sync_queue mein na bheji hui rows — tap => Settings (Kotlin: Sync History wahin hai).
  Widget _syncPendingLabel() {
    final msg = syncPendingMessage(_pending, urdu: Loc.isUrdu);
    if (msg == null) return const SizedBox.shrink();
    return InkWell(
      onTap: () => _push(const SettingsScreen()),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
        child: Text(msg, style: TextStyle(fontSize: 12, color: _partyRed)),
      ),
    );
  }

  /// Kotlin buildQuickActionRows(): har row mein [cols] card (2 / 3 / 4).
  Widget _grid(List<_Action> actions, int cols, AppPalette p, {double extent = 146}) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: cols,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        mainAxisExtent: extent + 8, // do line ka naam + do line ki tafseel (tablet par 1px kam parta tha)
      ),
      itemCount: actions.length,
      itemBuilder: (_, i) => _actionCard(actions[i], p),
    );
  }

  /// Dukaan tile: rang wala icon (gol chokor), naam, chhoti tafseel, gold teer.
  Widget _actionCard(_Action a, AppPalette p) {
    final comingSoon = a.open == null && a.onTap == null;
    return Material(
      color: p.cardWhite,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: p.border)),
      child: InkWell(
        customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        onTap: () => _run(a),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: a.bg,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: a.fg.withValues(alpha: 0.18)),
                ),
                child: Icon(a.icon, size: 21, color: a.fg),
              ),
              const Spacer(),
              if (a.badge > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: _partyRed, borderRadius: BorderRadius.circular(10)),
                  child: Text('${a.badge}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white)),
                )
              else
                Icon(Icons.arrow_outward, size: 16, color: p.teal.withValues(alpha: 0.8)),
            ]),
            const Spacer(),
            Text(
              Loc.t(a.en, a.ur).replaceAll('\n', ' '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: comingSoon ? p.textMuted : p.textDark),
            ),
            const SizedBox(height: 3),
            Text(
              Loc.t(a.subEn, a.subUr),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: p.textMuted),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Kotlin askPasswordForSwitch() ka dialog. Apna controller khud sambhalta hai (dialog band hone par dispose).
class _PasswordDialog extends StatefulWidget {
  final String name;
  const _PasswordDialog({required this.name});

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _ctrl = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(Loc.t('Verify Password', 'پاس ورڈ کی تصدیق')),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        obscureText: _obscure,
        onSubmitted: (v) => Navigator.pop(context, v),
        decoration: InputDecoration(
          hintText: Loc.t("${widget.name}'s password", '${widget.name} کا پاس ورڈ'),
          suffixIcon: IconButton(
            icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility),
            onPressed: () => setState(() => _obscure = !_obscure),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(Loc.t('Cancel', 'منسوخ کریں'))),
        FilledButton(onPressed: () => Navigator.pop(context, _ctrl.text), child: Text(Loc.t('Switch', 'سوئچ کریں'))),
      ],
    );
  }
}
