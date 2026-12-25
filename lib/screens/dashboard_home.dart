part of 'dashboard_screen.dart';

/// CLASSIC phone Dashboard (Hanna POS wala): upar salaam + dukaan + aaj ki sale / lene / dene ek card mein, search,
/// bara "Naya Bill" button, 9 fauri kaam aur baqi sab "Mazeed" mein. Rang palette se — har scheme, Light / Dark.
extension _DashboardHome on _DashboardScreenState {
  /// Bara button: har karobar ka asal kaam. Baqi do (andar) dobara tile mein nahi aate.
  static Set<String> get _inHero => Business.isAgency
      ? const {'Sale', 'Purchase'}
      : Business.hasCounter
          ? const {'Counter', 'Purchase'}
          : const {'Sale', 'Quick Sale', 'Purchase'};

  /// 9 fauri kaam: pehle is karobar ke apne (5 tak), phir lena-dena, phir aam kaam. Jo is user ke liye na ho wo nikal jata hai.
  static List<_Action> _primaryOf(List<_Action> all) {
    if (Business.isAgency) {
      return _pick(all, const [
        'Routes & Shops', 'Orders', 'Vans', 'Collection', 'Payment\nReceived', 'Payment\nMade', //
        'Customers &\nSuppliers', 'Daily Report', 'Daily Bills', //
        'Items', 'Low Stock', 'Bottles & Rates', 'Schemes', 'Chillers',
      ], 12);
    }
    final own = Business.isHardware
        ? const ['Items &\nSizes', 'Quotations', 'Contractor\nSites', 'Mistri\nCommission', 'Stock\nReport']
        : Business.hasCounter
            ? const ['Home Milk', 'Milk Purchase', 'Cake Orders', 'Advance Orders', 'Made Today', 'Menu & Rates', 'Wastage']
            : [for (final l in bizLinks()) l.en];
    final first = _pick(all, own, 5);
    return [
      ...first,
      ..._pick(
          [for (final a in all) if (!first.contains(a)) a],
          const ['Payment\nReceived', 'Payment\nMade', 'Customers &\nSuppliers', 'Daily Bills', 'Low Stock', 'Items', 'Day book'],
          9 - first.length),
    ];
  }

  static List<_Action> _pick(List<_Action> all, List<String> names, int max) => [
        for (final n in names) ...all.where((a) => a.en == n && !_inHero.contains(n)).take(1),
      ].take(max).toList();

  Widget _homeBody(AppPalette p, MediaQueryData mq) {
    final all = _quickActions(p);
    final byName = {for (final a in all) a.en: a};
    final primary = _primaryOf(all);
    final more = [for (final a in all) if (!_inHero.contains(a.en) && !primary.contains(a)) a];
    final cols = mq.size.width >= 600 ? 4 : 3;
    final page = RefreshIndicator(
      onRefresh: _refresh,
      color: p.teal,
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, mq.padding.top + 16, 16, 28 + mq.padding.bottom),
        children: [
          ValueListenableBuilder<bool>(
            valueListenable: DashboardPrefs.hideAmounts,
            builder: (_, hide, __) => _heroCard(p, hide),
          ),
          const SizedBox(height: 16),
          _searchBar(p),
          if (_query.isNotEmpty) _unifiedResults(p),
          if (_noMenu && Business.hasCounter) _starterCard(p),
          const SizedBox(height: 16),
          if (byName['Purchase'] case final purchase?)
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(flex: 3, child: _saleButton(p, compact: true)),
                const SizedBox(width: 10),
                Expanded(flex: 2, child: _purchaseButton(p, purchase)),
              ]),
            )
          else
            _saleButton(p),
          const SizedBox(height: 22),
          _homeLabel(p, Loc.t('QUICK ACTIONS', 'فوری کام')),
          const SizedBox(height: 12),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              mainAxisExtent: 100.0 * mq.textScaler.scale(1).clamp(1.0, 1.4).toDouble(),
            ),
            itemCount: primary.length,
            itemBuilder: (_, i) => _homeTile(p, primary[i]),
          ),
          if (more.isNotEmpty) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: p.teal,
                side: BorderSide(color: p.teal.withValues(alpha: 0.35)),
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              onPressed: () => _openMore(p, more),
              icon: const Icon(Icons.grid_view_rounded, size: 18),
              label: Text(Loc.t('More', 'مزید'), style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
          if ((_kit?.cards.isNotEmpty ?? false) || (Business.isHardware && _restock.isNotEmpty) || (Business.hasCounter && _next.isNotEmpty))
            ..._boardSection(p),
          if (_pending > 0) _syncPendingLabel(),
        ],
      ),
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () => _searchFocus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.f5): _onRootShown,
      },
      child: Focus(
        autofocus: DesktopPrefs.isDesktop,
        skipTraversal: true,
        child: Scaffold(
          backgroundColor: p.bg,
          body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 900), child: page)),
        ),
      ),
    );
  }

  static const _cream = Color(0xFFF7F1E3);

  /// EXECUTIVE CARD: gehra (scheme ka) rang, sunehri kinara; logo + salaam + dukaan; aaj ki sale bari sunehri raqam;
  /// neeche Lene hain / Dene hain. Raqam chhupane ki setting aur tap / long-press pehle jaise.
  Widget _heroCard(AppPalette p, bool hide) {
    final role = Session.role;
    final roleLabel = role.isEmpty ? '' : role[0].toUpperCase() + role.substring(1);
    final user = Session.username ?? '';
    final gold = ThemeManager.gold;
    final t = _today;
    const keys = ['sale', 'get', 'give'];
    final allShown = keys.every(_shown.contains);
    void openReport() {
      if (DashboardBoardRepository.canSeeLive) _push(const SaleHistoryScreen());
    }

    void openParties() => _push(const PartyDashboardScreen());
    final saleHidden = _isHidden(hide, 'sale');

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [p.navy, p.navyLight, p.navy],
          stops: const [0, 0.6, 1],
        ),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: gold.withValues(alpha: 0.32)),
        boxShadow: [
          BoxShadow(color: p.navy.withValues(alpha: 0.28), blurRadius: 22, offset: const Offset(0, 10)),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(children: [
        // Halka sunehra daira (sajawat) — kone mein.
        PositionedDirectional(
          top: -60,
          end: -50,
          child: Container(
            width: 190,
            height: 190,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: gold.withValues(alpha: 0.10), width: 22),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 14, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const HannaBusinessLogo(size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    user.isEmpty
                        ? Loc.t('Assalam-o-Alaikum', 'السلام علیکم')
                        : '${Loc.t('Assalam-o-Alaikum', 'السلام علیکم')}, $user',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: _cream.withValues(alpha: 0.7), letterSpacing: 0.3),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _shopName.isEmpty ? _DashboardScreenState._defaultShopName : _shopName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 18, height: 1.15, fontWeight: FontWeight.w900, color: gold, letterSpacing: 0.3),
                  ),
                ]),
              ),
              _ringButton(p, Icons.swap_horiz, Loc.t('Switch user', 'یوزر تبدیل کریں'), _openQuickSwitch),
              const SizedBox(width: 6),
              _homeSyncButton(p),
              const SizedBox(width: 6),
              _ringButton(p, Icons.settings_outlined, Loc.t('Settings', 'سیٹنگز'), () => _push(const SettingsScreen())),
            ]),
            const SizedBox(height: 18),
            // Aaj ki sale — bari sunehri raqam.
            Row(children: [
              Text(Loc.t("TODAY'S SALE", 'آج کی سیل'),
                  style: TextStyle(
                      fontSize: 11, letterSpacing: 1.8, fontWeight: FontWeight.w800, color: _cream.withValues(alpha: 0.65))),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: gold.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text('${t?.bills ?? 0} ${Loc.t('bills', 'بل')}',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: gold)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text('${_dateLine(DateTime.now())}${roleLabel.isEmpty ? '' : '  ·  $roleLabel'}',
                    maxLines: 1,
                    textAlign: TextAlign.end,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: _cream.withValues(alpha: 0.6))),
              ),
            ]),
            const SizedBox(height: 4),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _tapAmount(hide, 'sale', openReport),
              onLongPress: openReport,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(saleHidden ? 'Rs ••••••' : _rs(t?.sale ?? 0),
                          style: TextStyle(
                              fontSize: 34, fontWeight: FontWeight.w900, color: saleHidden ? _cream.withValues(alpha: 0.5) : gold)),
                    ),
                  ),
                  if (hide) ...[
                    const SizedBox(width: 10),
                    InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => _set(() {
                        if (allShown) {
                          _shown.clear();
                        } else {
                          _shown.addAll(keys);
                        }
                      }),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(allShown ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                            size: 20, color: _cream.withValues(alpha: 0.7)),
                      ),
                    ),
                  ],
                ]),
              ),
            ),
            const SizedBox(height: 14),
            // Lene hain / Dene hain — shishe jaisi patti.
            Container(
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
              ),
              child: IntrinsicHeight(
                child: Row(children: [
                  Expanded(
                    child: _heroStat(
                      label: Loc.t('To get', 'لینے ہیں'),
                      icon: Icons.south_west_rounded,
                      iconColor: const Color(0xFF7FD6B0),
                      value: _toGet,
                      hidden: _isHidden(hide, 'get'),
                      onTap: () => _tapAmount(hide, 'get', openParties),
                      onLongPress: openParties,
                    ),
                  ),
                  VerticalDivider(width: 1, thickness: 1, indent: 12, endIndent: 12, color: Colors.white.withValues(alpha: 0.10)),
                  Expanded(
                    child: _heroStat(
                      label: Loc.t('To give', 'دینے ہیں'),
                      icon: Icons.north_east_rounded,
                      iconColor: const Color(0xFFF2A28C),
                      value: _toGive,
                      hidden: _isHidden(hide, 'give'),
                      onTap: () => _tapAmount(hide, 'give', openParties),
                      onLongPress: openParties,
                    ),
                  ),
                ]),
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _heroStat({
    required String label,
    required IconData icon,
    required Color iconColor,
    required double value,
    required bool hidden,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
  }) =>
      InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Row(children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(color: iconColor.withValues(alpha: 0.16), shape: BoxShape.circle),
              child: Icon(icon, size: 16, color: iconColor),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, maxLines: 1, style: TextStyle(fontSize: 11.5, color: _cream.withValues(alpha: 0.65))),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(hidden ? 'Rs ••••' : _rs(value),
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: hidden ? _cream.withValues(alpha: 0.5) : _cream)),
                ),
              ]),
            ),
          ]),
        ),
      );

  /// Gol button (gehre card par): halka shisha, sunehra icon.
  Widget _ringButton(AppPalette p, IconData icon, String tooltip, VoidCallback? onTap, {Widget? child}) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white.withValues(alpha: 0.07),
        shape: CircleBorder(side: BorderSide(color: ThemeManager.gold.withValues(alpha: 0.30))),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 40,
            height: 40,
            child: child ?? Icon(icon, size: 18, color: ThemeManager.gold),
          ),
        ),
      ),
    );
  }

  Widget _homeSyncButton(AppPalette p) {
    final fg = ThemeManager.gold;
    return _ringButton(
      p,
      Icons.sync,
      Loc.t('Sync now', 'ابھی سنک کریں'),
      _syncing ? null : _syncNow,
      child: Stack(alignment: Alignment.center, children: [
        _syncing
            ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
            : Icon(Icons.sync, size: 19, color: fg),
        if (_pending > 0 && !_syncing)
          Positioned(
            top: 9,
            right: 9,
            child: Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: _DashboardScreenState._partyRed,
                shape: BoxShape.circle,
                border: Border.all(color: p.navy, width: 1.5),
              ),
            ),
          ),
      ]),
    );
  }

  String _dateLine(DateTime d) {
    const enDays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    const urDays = ['پیر', 'منگل', 'بدھ', 'جمعرات', 'جمعہ', 'ہفتہ', 'اتوار'];
    const enMonths = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December',
    ];
    const urMonths = [
      'جنوری', 'فروری', 'مارچ', 'اپریل', 'مئی', 'جون',
      'جولائی', 'اگست', 'ستمبر', 'اکتوبر', 'نومبر', 'دسمبر',
    ];
    final i = d.weekday - 1;
    final m = d.month - 1;
    return Loc.isUrdu ? '${urDays[i]}، ${d.day} ${urMonths[m]}' : '${enDays[i]}, ${d.day} ${enMonths[m]}';
  }

  /// Section ka unwan: chhoti sunehri lakeer + halke huroof.
  Widget _homeLabel(AppPalette p, String text) => Padding(
        padding: const EdgeInsetsDirectional.only(start: 2),
        child: Row(children: [
          Container(width: 18, height: 3, decoration: BoxDecoration(color: p.teal, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 8),
          Text(text, style: TextStyle(fontSize: 11.5, letterSpacing: 1.6, fontWeight: FontWeight.w800, color: p.textMuted)),
        ]),
      );

  bool _isHidden(bool hide, String key) => hide && !_shown.contains(key);

  /// Chhupi raqam par tap => dikhao / phir chhupao. Setting band ho (sab dikhta) to tap => us ki screen.
  void _tapAmount(bool hide, String key, VoidCallback open) {
    if (!hide) {
      open();
      return;
    }
    _set(() => _shown.contains(key) ? _shown.remove(key) : _shown.add(key));
  }

  /// (naam, chhoti tafseel, icon, tap, der tak dabana).
  static (String, String, IconData, Widget Function(), Widget Function()) get _hero => Business.isAgency
      ? (Loc.t('Sale', 'سیل'), Loc.t('Long press: counter sale', 'دیر تک دبائیں: کاؤنٹر سیل'), Icons.shopping_cart_outlined,
          () => const BtBillScreen(), () => Session.isAdminOrManager ? const SaleScreen() : const BtBillScreen())
      : Business.hasCounter
          ? (Loc.t('Counter', 'کاؤنٹر'), Loc.t('Long press: full bill', 'دیر تک دبائیں: پورا بل'), Icons.touch_app_outlined,
              () => const CounterScreen(), () => const SaleScreen())
          : (Loc.t('New Sale', 'نئی سیل'), Loc.t('Long press: Quick Sale', 'دیر تک دبائیں: کوئیک سیل'), Icons.shopping_cart_outlined,
              () => const SaleScreen(), () => const SaleScreen(openQuickSale: true));

  Widget _saleButton(AppPalette p, {bool compact = false}) {
    final bg = p.teal;
    final fg = ThemeManager.onAccent;
    final chip = ThemeManager.onAccent;
    final chipFg = p.teal;
    return Semantics(
      button: true,
      label: '${_hero.$1}. ${_hero.$2}',
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          boxShadow: [BoxShadow(color: bg.withValues(alpha: 0.35), blurRadius: 18, offset: const Offset(0, 8))],
        ),
        child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Ink(
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [bg, Color.lerp(bg, Colors.black, 0.14)!]),
          borderRadius: BorderRadius.circular(20),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => _push(_hero.$4()),
          onLongPress: () => _push(_hero.$5()),
          child: Container(
            constraints: const BoxConstraints(minHeight: 70),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: chip, borderRadius: BorderRadius.circular(14)),
                child: Icon(_hero.$3, color: chipFg, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_hero.$1,
                      style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: fg)),
                  const SizedBox(height: 2),
                  Text(_hero.$2,
                      maxLines: compact ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: compact ? 11.5 : 12.5, color: fg.withValues(alpha: 0.75))),
                ]),
              ),
              if (!compact) Icon(Icons.add_rounded, color: fg, size: 26),
            ]),
          ),
        ),
        ),
        ),
      ),
    );
  }

  /// New Sale ke saath Purchase: card ka rang, sunehra kinara + icon (Sale se halka — Sale hi asal kaam).
  Widget _purchaseButton(AppPalette p, _Action a) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          boxShadow: ThemeManager.isDark.value
              ? null
              : [BoxShadow(color: p.navy.withValues(alpha: 0.06), blurRadius: 12, offset: const Offset(0, 4))],
        ),
        child: Material(
          color: p.cardWhite,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20), side: BorderSide(color: p.teal.withValues(alpha: 0.45))),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _run(a),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: p.savedHighlightBg, borderRadius: BorderRadius.circular(13)),
                  child: Icon(Icons.inventory_2_outlined, color: p.teal, size: 21),
                ),
                const SizedBox(height: 6),
                Text(Loc.t('Purchase', 'خریداری'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.textDark)),
              ]),
            ),
          ),
        ),
      );

  Widget _homeTile(AppPalette p, _Action a) {
    final iconBg = a.bg;
    final iconFg = a.fg;
    final edge = p.border;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: ThemeManager.isDark.value
            ? null
            : [BoxShadow(color: p.navy.withValues(alpha: 0.06), blurRadius: 12, offset: const Offset(0, 4))],
      ),
      child: Material(
      color: p.cardWhite,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: edge)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _run(a),
        child: Stack(children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [iconBg, Color.lerp(iconBg, iconFg, 0.12)!],
                    ),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(a.icon, size: 21, color: iconFg),
                ),
                const SizedBox(height: 8),
                Text(
                  Loc.t(a.en, a.ur).replaceAll('\n', ' '),
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, height: 1.2, fontWeight: FontWeight.w700, color: p.textDark),
                ),
              ]),
            ),
          ),
          if (a.badge > 0)
            PositionedDirectional(
              top: 7,
              end: 8,
              child: Container(
                constraints: const BoxConstraints(minWidth: 20),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: _DashboardScreenState._partyRed,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  a.badge > 99 ? '99+' : '${a.badge}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: ThemeManager.onAccent,
                  ),
                ),
              ),
            ),
        ]),
      ),
      ),
    );
  }

  /// "Mazeed": baqi kaam (Daily Bills, Amanat, Backup, Day book, Logout …) neeche sheet mein.
  Future<void> _openMore(AppPalette p, List<_Action> more) async {
    final picked = await showModalBottomSheet<_Action>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), children: [
          for (final a in more)
            ListTile(
              leading: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: a.bg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(a.icon, size: 19, color: a.fg),
              ),
              title: Text(Loc.t(a.en, a.ur).replaceAll('\n', ' ')),
              subtitle: Text(Loc.t(a.subEn, a.subUr)),
              onTap: () => Navigator.pop(ctx, a),
            ),
        ]),
      ),
    );
    if (picked != null && mounted) _run(picked);
  }
}
