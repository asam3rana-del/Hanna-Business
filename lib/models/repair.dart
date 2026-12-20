import 'dart:convert';

/// Repairing job ka haal.
class RepairStatus {
  RepairStatus._();
  static const pending = 'pending'; // aaya, kaam chal raha / baaqi
  static const ready = 'ready'; // theek ho gaya, customer ko bulana hai
  static const delivered = 'delivered'; // customer le gaya
  static const returned = 'returned'; // theek nahi hua, waise hi wapas
  static const cancelled = 'cancelled'; // ghalti se bana / customer ne nahi diya (list se chhup jata hai)

  static const open = [pending, ready];
  static const all = [pending, ready, delivered, returned];

  static String english(String s) => switch (s) {
        pending => 'Pending',
        ready => 'Ready',
        delivered => 'Delivered',
        returned => 'Returned (not fixed)',
        cancelled => 'Cancelled',
        _ => s,
      };

  static String urdu(String s) => switch (s) {
        pending => 'زیرِ مرمت',
        ready => 'تیار',
        delivered => 'دے دیا',
        returned => 'بغیر مرمت واپس',
        cancelled => 'منسوخ',
        _ => s,
      };
}

/// Ek repairing job. `app_settings` mein `repair:<id>` = JSON ([toJson]) — is se bina naye table / Firestore
/// rule ke sab devices par sync aur backup mein shamil.
class RepairJob {
  const RepairJob({
    required this.id,
    required this.jobNo,
    required this.createdAt,
    required this.customerName,
    this.customerPhone = '',
    required this.device,
    this.imei = '',
    this.problem = '',
    this.accessories = '',
    this.technician = '',
    this.estimate = 0,
    this.advance = 0,
    this.partsCost = 0,
    this.finalCharge = 0,
    this.paidOnDelivery = 0,
    this.status = RepairStatus.pending,
    this.promisedAt = 0,
    this.readyAt = 0,
    this.deliveredAt = 0,
    this.notes = '',
    this.staff = '',
    this.updatedAt = 0,
  });

  /// `<deviceTag>-<millis>` — har device ka apna, takrao nahi.
  final String id;

  /// Customer ko dikhne wala chhota number (slip par).
  final int jobNo;
  final int createdAt;
  final String customerName;
  final String customerPhone;
  final String device;
  final String imei;
  final String problem;

  /// Saath kya chhora (SIM, cover, memory card, charger...).
  final String accessories;
  final String technician;
  final double estimate;
  final double advance;
  final double partsCost;
  final double finalCharge;
  final double paidOnDelivery;
  final String status;

  /// Customer ko kab tak dene ka wada (millis, 0 = nahi).
  final int promisedAt;
  final int readyAt;
  final int deliveredAt;
  final String notes;
  final String staff;
  final int updatedAt;

  bool get isOpen => RepairStatus.open.contains(status);
  bool get isClosed => status == RepairStatus.delivered || status == RepairStatus.returned;

  /// Customer se kul lena (deliver ke baad final, warna andaza).
  double get charge => isClosed ? finalCharge : estimate;

  /// Abhi tak mila (advance + deliver par).
  double get received => advance + paidOnDelivery;

  /// Baaqi lena (manfi = customer ko wapas dena).
  double get balance => charge - received;

  /// Dukaan ka munafa (sirf band job).
  double get profit => isClosed ? finalCharge - partsCost : 0;

  bool get overdue => isOpen && promisedAt > 0 && DateTime.now().millisecondsSinceEpoch > promisedAt;

  String get jobLabel => 'R-${jobNo.toString().padLeft(4, '0')}';

  RepairJob copyWith({
    String? customerName,
    String? customerPhone,
    String? device,
    String? imei,
    String? problem,
    String? accessories,
    String? technician,
    double? estimate,
    double? advance,
    double? partsCost,
    double? finalCharge,
    double? paidOnDelivery,
    String? status,
    int? promisedAt,
    int? readyAt,
    int? deliveredAt,
    String? notes,
    int? updatedAt,
  }) =>
      RepairJob(
        id: id,
        jobNo: jobNo,
        createdAt: createdAt,
        customerName: customerName ?? this.customerName,
        customerPhone: customerPhone ?? this.customerPhone,
        device: device ?? this.device,
        imei: imei ?? this.imei,
        problem: problem ?? this.problem,
        accessories: accessories ?? this.accessories,
        technician: technician ?? this.technician,
        estimate: estimate ?? this.estimate,
        advance: advance ?? this.advance,
        partsCost: partsCost ?? this.partsCost,
        finalCharge: finalCharge ?? this.finalCharge,
        paidOnDelivery: paidOnDelivery ?? this.paidOnDelivery,
        status: status ?? this.status,
        promisedAt: promisedAt ?? this.promisedAt,
        readyAt: readyAt ?? this.readyAt,
        deliveredAt: deliveredAt ?? this.deliveredAt,
        notes: notes ?? this.notes,
        staff: staff,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'jobNo': jobNo,
        'createdAt': createdAt,
        'customerName': customerName,
        'customerPhone': customerPhone,
        'device': device,
        'imei': imei,
        'problem': problem,
        'accessories': accessories,
        'technician': technician,
        'estimate': estimate,
        'advance': advance,
        'partsCost': partsCost,
        'finalCharge': finalCharge,
        'paidOnDelivery': paidOnDelivery,
        'status': status,
        'promisedAt': promisedAt,
        'readyAt': readyAt,
        'deliveredAt': deliveredAt,
        'notes': notes,
        'staff': staff,
        'updatedAt': updatedAt,
      };

  String encode() => jsonEncode(toJson());

  static RepairJob? decode(String raw) {
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return null;
      double d(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
      int i(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
      String s(Object? v) => v == null ? '' : '$v';
      final id = s(m['id']);
      if (id.isEmpty) return null;
      return RepairJob(
        id: id,
        jobNo: i(m['jobNo']),
        createdAt: i(m['createdAt']),
        customerName: s(m['customerName']),
        customerPhone: s(m['customerPhone']),
        device: s(m['device']),
        imei: s(m['imei']),
        problem: s(m['problem']),
        accessories: s(m['accessories']),
        technician: s(m['technician']),
        estimate: d(m['estimate']),
        advance: d(m['advance']),
        partsCost: d(m['partsCost']),
        finalCharge: d(m['finalCharge']),
        paidOnDelivery: d(m['paidOnDelivery']),
        status: s(m['status']).isEmpty ? RepairStatus.pending : s(m['status']),
        promisedAt: i(m['promisedAt']),
        readyAt: i(m['readyAt']),
        deliveredAt: i(m['deliveredAt']),
        notes: s(m['notes']),
        staff: s(m['staff']),
        updatedAt: i(m['updatedAt']),
      );
    } catch (_) {
      return null;
    }
  }

  bool matches(String q) {
    final t = q.trim().toLowerCase();
    if (t.isEmpty) return true;
    final hay = [jobLabel, '$jobNo', customerName, customerPhone, device, imei, problem, technician]
        .join(' ')
        .toLowerCase();
    return t.split(RegExp(r'\s+')).every(hay.contains);
  }
}
