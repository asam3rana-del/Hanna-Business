import 'package:flutter/material.dart';

import '../db/ag_records_repository.dart';
import '../models/agri.dart' show fmtQty;
import '../models/ag_records.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/slip_pdf_data.dart' show slipDate, slipMoney;
import '../widgets/ag_dialogs.dart';
import '../widgets/ag_ui.dart';

/// Field agent / munshi jo gahak bhejte hain: kis ka kitna commission bana, kitna diya, kitna baqi.
class AgentsScreen extends StatefulWidget {
  const AgentsScreen({super.key});

  @override
  State<AgentsScreen> createState() => _AgentsScreenState();
}

class _AgentsScreenState extends State<AgentsScreen> {
  List<AgAgentSummary>? _all;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await AgRecordsRepository.instance.agentSummaries();
    if (mounted) setState(() => _all = l..sort((a, b) => b.balance.compareTo(a.balance)));
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final all = _all;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: agBar(Loc.t('Agent Commission', 'ایجنٹ کمیشن')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          if (await showAgentDialog(context) != null) _load();
        },
        icon: const Icon(Icons.person_add_alt),
        label: Text(Loc.t('New Agent', 'نیا ایجنٹ')),
      ),
      body: all == null
          ? const Center(child: CircularProgressIndicator())
          : all.isEmpty
              ? AgEmpty(
                  Loc.t('No agent yet.\nAdd one, then choose him on the Sale screen when he sends a customer.',
                      'ابھی کوئی ایجنٹ نہیں۔\nشامل کریں، پھر جب وہ گاہک بھیجے تو سیل سکرین پر اسے چنیں۔'),
                  icon: Icons.engineering_outlined)
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 820),
                    child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 96), children: [
                      AgFigures([
                        (Loc.t('Sales through them', 'ان کے ذریعے سیل'), slipMoney(all.fold(0.0, (a, m) => a + m.sales)), null),
                        (Loc.t('Commission to pay', 'دینا باقی'), slipMoney(all.fold(0.0, (a, m) => a + (m.balance > 0 ? m.balance : 0))), p.red),
                      ]),
                      const SizedBox(height: 10),
                      for (final m in all)
                        AgCard(
                          onTap: () async {
                            await Navigator.of(context)
                                .push(MaterialPageRoute(builder: (_) => AgentDetailScreen(agentId: m.agent.id)));
                            _load();
                          },
                          child: Row(children: [
                            CircleAvatar(
                                backgroundColor: p.flatAmberBg, child: Icon(Icons.engineering, color: p.flatAmberFg, size: 20)),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(m.agent.name,
                                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: p.textDark)),
                                Text(
                                    [
                                      if (m.agent.trade.isNotEmpty) m.agent.trade,
                                      '${fmtQty(m.agent.percent)}%',
                                      Loc.t('${m.bills.length} bills', '${m.bills.length} بل'),
                                    ].join('  •  '),
                                    style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                              ]),
                            ),
                            Text(slipMoney(m.balance),
                                style: TextStyle(
                                    fontSize: 16, fontWeight: FontWeight.w900, color: m.balance > 0.5 ? p.red : p.teal)),
                          ]),
                        ),
                    ]),
                  ),
                ),
    );
  }
}

class AgentDetailScreen extends StatefulWidget {
  const AgentDetailScreen({super.key, required this.agentId});
  final String agentId;

  @override
  State<AgentDetailScreen> createState() => _AgentDetailScreenState();
}

class _AgentDetailScreenState extends State<AgentDetailScreen> {
  AgAgentSummary? _m;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final m =
        (await AgRecordsRepository.instance.agentSummaries()).where((x) => x.agent.id == widget.agentId).firstOrNull;
    if (mounted) {
      setState(() {
        _m = m;
        _loading = false;
      });
    }
  }

  Future<void> _pay(AgAgentSummary m) async {
    final ok = await showMoneyDialog(
      context,
      title: Loc.t('Pay ${m.agent.name}', '${m.agent.name} کو ادائیگی'),
      message: Loc.t('Also written in Expenses (Agent Commission) and Cash.', 'اخراجات (ایجنٹ کمیشن) اور کیش میں بھی لکھا جائے گا۔'),
      suggested: m.balance > 0 ? m.balance : 0,
      save: (a, method, n) => AgRecordsRepository.instance.payAgent(m.agent, a, method: method.toLowerCase(), note: n),
    );
    if (ok) _load();
  }

  Future<void> _undo(AgAgentPayment x) async {
    if (!await agConfirm(
        context,
        Loc.t('Remove this payment?', 'یہ ادائیگی ہٹائیں؟'),
        Loc.t('${slipMoney(x.amount)} will also be removed from Expenses and Cash.',
            '${slipMoney(x.amount)} اخراجات اور کیش سے بھی ہٹ جائے گی۔'),
        Loc.t('Remove', 'ہٹائیں'),
        danger: true)) {
      return;
    }
    try {
      await AgRecordsRepository.instance.undoAgentPayment(x);
    } catch (e) {
      if (mounted) agToast(context, agError(e));
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final m = _m;
    final canPay = Session.isAdminOrManager;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: agBar(m?.agent.name ?? '', actions: [
        if (m != null && canPay)
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'edit') {
                await showAgentDialog(context, edit: m.agent);
              } else if (await agConfirm(
                  context,
                  Loc.t('Remove ${m.agent.name}?', '${m.agent.name} کو ہٹائیں؟'),
                  Loc.t('He will not appear on the Sale screen. Any unpaid commission stays visible.',
                      'وہ سیل سکرین پر نہیں آئے گا۔ باقی کمیشن نظر آتا رہے گا۔'),
                  Loc.t('Remove', 'ہٹائیں'),
                  danger: true)) {
                await AgRecordsRepository.instance.saveAgent(m.agent.copyWith(deleted: true));
                if (context.mounted) Navigator.of(context).pop();
                return;
              }
              _load();
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'edit', child: Text(Loc.t('Edit', 'ترمیم'))),
              PopupMenuItem(value: 'delete', child: Text(Loc.t('Remove', 'ہٹائیں'))),
            ],
          ),
      ]),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : m == null
              ? AgEmpty(Loc.t('Not found', 'نہیں ملا'))
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 820),
                    child: ListView(padding: const EdgeInsets.all(14), children: [
                      AgFigures([
                        (Loc.t('Earned', 'بنا'), slipMoney(m.earned), null),
                        (Loc.t('Paid', 'دیا'), slipMoney(m.paid), null),
                        (Loc.t('To pay', 'باقی'), slipMoney(m.balance), m.balance > 0.5 ? p.red : p.teal),
                      ]),
                      const SizedBox(height: 12),
                      if (canPay)
                        FilledButton.icon(
                            onPressed: () => _pay(m),
                            icon: const Icon(Icons.north_east, size: 18),
                            label: Text(Loc.t('Pay commission', 'کمیشن دیں'))),
                      if (m.payments.isNotEmpty) AgSection(Loc.t('Payments', 'ادائیگیاں')),
                      for (final x in m.payments)
                        AgCard(
                          child: Row(children: [
                            Expanded(
                                child: Text(
                                    [slipDate(DateTime.fromMillisecondsSinceEpoch(x.at)), if (x.note.isNotEmpty) x.note].join('  •  '),
                                    style: TextStyle(color: p.textMuted))),
                            Text(slipMoney(x.amount), style: TextStyle(fontWeight: FontWeight.w900, color: p.textDark)),
                            if (canPay)
                              IconButton(
                                  tooltip: Loc.t('Remove', 'ہٹائیں'),
                                  onPressed: () => _undo(x),
                                  icon: Icon(Icons.undo, size: 20, color: p.red)),
                          ]),
                        ),
                      AgSection(Loc.t('Bills', 'بل')),
                      if (m.bills.isEmpty)
                        Text(Loc.t('No bills yet', 'ابھی کوئی بل نہیں'), style: TextStyle(color: p.textMuted)),
                      for (final b in m.bills)
                        AgCard(
                          child: Row(children: [
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(b.customer.isEmpty ? Loc.t('Walk-in customer', 'عام گاہک') : b.customer,
                                    style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark)),
                                Text(
                                    '${slipDate(DateTime.fromMillisecondsSinceEpoch(b.createdAt))}  •  ${slipMoney(b.total)}  •  ${fmtQty(b.link.percent)}%',
                                    style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                              ]),
                            ),
                            Text(slipMoney(b.commission), style: TextStyle(fontWeight: FontWeight.w900, color: p.teal)),
                          ]),
                        ),
                    ]),
                  ),
                ),
    );
  }
}
