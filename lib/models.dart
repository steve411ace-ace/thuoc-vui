import 'dart:convert';

import 'strings.dart';

/// Một loại thuốc người dùng cần uống.
class Medicine {
  final String id;
  final String name;
  final String dose; // ví dụ: "1 viên", "5 ml"
  final String form; // vien, nuoc, tiem, xit, khac
  final String? shape;
  final bool refillWarning;
  final int color; // ARGB
  final List<String> times; // ["08:00", "20:00"]
  final List<int> weekdays; // 1=Thứ 2 ... 7=Chủ nhật
  final String startDate; // yyyy-MM-dd
  final String? endDate; // yyyy-MM-dd hoặc null = dài hạn
  final String mealNote; // truoc_an, sau_an, khong
  final String note;
  // Đếm viên (v1.3, tùy chọn): totalPills = 0 nghĩa là không theo dõi.
  // startPill = ngày bắt đầu là viên thứ mấy trong hộp (mặc định 1).
  // stockFrom = ngày bắt đầu tính hộp hiện tại (mặc định = startDate;
  // khi bấm "Đã mua hộp mới" thì đặt thành hôm nay, startPill = 1).
  // stockFromAt (1.2.30) = thời điểm bấm "Đã mua hộp mới" (ISO, '' =
  // chưa có mốc): chỉ tính các lần uống từ sau mốc này trở đi, vì
  // stockFrom theo ngày vẫn tính cả lần uống cùng ngày nhưng trước
  // lúc mua (uống từ hộp cũ) vào hộp mới, làm số viên không đổi
  // dù đã mua hộp mới.
  int totalPills;
  int startPill;
  int pillsPerDose;
  String stockFrom;
  String stockFromAt;

  Medicine({
    required this.id,
    required this.name,
    required this.dose,
    required this.form,
    this.shape,
    this.refillWarning = true,
    required this.color,
    required this.times,
    required this.weekdays,
    required this.startDate,
    this.endDate,
    required this.mealNote,
    required this.note,
    this.totalPills = 0,
    this.startPill = 1,
    this.pillsPerDose = 1,
    this.stockFrom = '',
    this.stockFromAt = '',
  });

  String get displayShape =>
      shape ??
      switch (form) {
        'nuoc' || 'tiem' || 'xit' => 'drop',
        'khac' => 'pack',
        _ => 'tablet',
      };

  String get mealTiming => switch (mealNote) {
        'truoc_an' => tr('Trước ăn', 'Before meal'),
        'trong_bua' => tr('Trong bữa', 'With meal'),
        'sau_an' => tr('Sau ăn', 'After meal'),
        'truoc_ngu' => tr('Trước khi ngủ', 'Before bed'),
        _ => tr('Không dặn', 'Anytime'),
      };

  String get formEmoji {
    switch (form) {
      case 'nuoc':
        return '💧';
      case 'tiem':
        return '💉';
      case 'xit':
        return '🌬️';
      case 'khac':
        return '💊';
      case 'vien':
      default:
        return '💊';
    }
  }

  String get formLabel {
    switch (form) {
      case 'nuoc':
        return tr('Thuốc nước', 'Liquid');
      case 'tiem':
        return tr('Thuốc tiêm', 'Injection');
      case 'xit':
        return tr('Thuốc xịt', 'Spray');
      case 'khac':
        return tr('Thuốc khác', 'Other');
      case 'vien':
      default:
        return tr('Thuốc viên', 'Tablet / Pill');
    }
  }

  String get mealLabel {
    switch (mealNote) {
      case 'truoc_an':
        return tr('Uống trước ăn', 'Take before meal');
      case 'sau_an':
        return tr('Uống sau ăn', 'Take after meal');
      case 'trong_bua':
        return tr('Uống trong bữa', 'Take with meal');
      case 'truoc_ngu':
        return tr('Uống trước khi ngủ', 'Take before bed');
      default:
        return tr('Không dặn trước/sau ăn', 'No meal restriction');
    }
  }

  bool activeOn(DateTime day) {
    final d = DateTime(day.year, day.month, day.day);
    final start = DateTime.parse(startDate);
    if (d.isBefore(start)) return false;
    if (endDate != null && endDate!.isNotEmpty) {
      final end = DateTime.parse(endDate!);
      if (d.isAfter(end)) return false;
    }
    return weekdays.contains(d.weekday);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'dose': dose,
        'form': form,
        if (shape != null) 'shape': shape,
        'refillWarning': refillWarning,
        'color': color,
        'times': times,
        'weekdays': weekdays,
        'startDate': startDate,
        'endDate': endDate,
        'mealNote': mealNote,
        'note': note,
        'totalPills': totalPills,
        'startPill': startPill,
        'pillsPerDose': pillsPerDose,
        'stockFrom': stockFrom,
        'stockFromAt': stockFromAt,
      };

  factory Medicine.fromJson(Map<String, dynamic> j) => Medicine(
        id: j['id'] as String,
        name: j['name'] as String,
        dose: j['dose'] as String? ?? '',
        form: j['form'] as String? ?? 'vien',
        shape: j['shape'] as String?,
        refillWarning: j['refillWarning'] as bool? ?? true,
        color: j['color'] as int? ?? 0xFF2BB3A3,
        times: (j['times'] as List<dynamic>).map((e) => e.toString()).toList(),
        weekdays: (j['weekdays'] as List<dynamic>)
            .map((e) => (e as num).toInt())
            .toList(),
        startDate: j['startDate'] as String,
        endDate: j['endDate'] as String?,
        mealNote: j['mealNote'] as String? ?? 'khong',
        note: j['note'] as String? ?? '',
        totalPills: (j['totalPills'] as num?)?.toInt() ?? 0,
        startPill: (j['startPill'] as num?)?.toInt() ?? 1,
        pillsPerDose: (j['pillsPerDose'] as num?)?.toInt() ?? 1,
        stockFrom: j['stockFrom'] as String? ?? '',
        stockFromAt: j['stockFromAt'] as String? ?? '',
      );
}

/// Một lần uống cụ thể trong một ngày (thuốc + giờ).
class DoseSlot {
  final Medicine medicine;
  final String time; // HH:mm
  final DateTime day;

  DoseSlot({required this.medicine, required this.time, required this.day});

  String get key {
    final d =
        '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
    return '${medicine.id}|$d|$time';
  }

  DateTime get dateTime {
    final parts = time.split(':');
    return DateTime(
        day.year, day.month, day.day, int.parse(parts[0]), int.parse(parts[1]));
  }
}

/// Trạng thái check-in của một lần uống: taken = đúng giờ, late = uống trễ, skipped = bỏ qua.
class DoseLog {
  final String status; // taken, skipped
  final String at; // ISO thời điểm check-in
  final String reason; // lý do bỏ qua (nếu có)

  DoseLog({required this.status, required this.at, this.reason = ''});

  Map<String, dynamic> toJson() =>
      {'status': status, 'at': at, 'reason': reason};

  factory DoseLog.fromJson(Map<String, dynamic> j) => DoseLog(
        status: j['status'] as String,
        at: j['at'] as String? ?? '',
        reason: j['reason'] as String? ?? '',
      );
}

String todayKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String formatTimeLabel(String hhmm) => hhmm;

String formatDateVn(DateTime d) => '${d.day}/${d.month}/${d.year}';

/// Hash ổn định qua các lần chạy (không dùng String.hashCode vì có thể đổi).
int stableHash(String s) {
  var h = 5381;
  for (var i = 0; i < s.length; i++) {
    h = ((h << 5) + h + s.codeUnitAt(i)) & 0x7fffffff;
  }
  return h;
}

Map<String, dynamic> decodeJson(String raw) {
  return jsonDecode(raw) as Map<String, dynamic>;
}

/// Một danh hiệu (badge) khi uống thuốc đúng giờ.
class BadgeInfo {
  final String id;
  final String emoji;
  final String titleVi;
  final String titleEn;
  final String descVi;
  final String descEn;
  const BadgeInfo({
    required this.id,
    required this.emoji,
    required this.titleVi,
    required this.titleEn,
    required this.descVi,
    required this.descEn,
  });

  String get title => tr(titleVi, titleEn);
  String get desc => tr(descVi, descEn);
}

const List<BadgeInfo> allBadges = [
  BadgeInfo(
      id: 'first_ontime',
      emoji: '🌱',
      titleVi: 'Bước đầu tiên',
      titleEn: 'First step',
      descVi: 'Uống đúng giờ lần đầu tiên',
      descEn: 'First dose taken on time'),
  BadgeInfo(
      id: 'perfect_day',
      emoji: '⭐',
      titleVi: 'Ngày hoàn hảo',
      titleEn: 'Perfect day',
      descVi: '1 ngày uống đủ và đúng giờ hết',
      descEn: 'All doses taken on time for a full day'),
  BadgeInfo(
      id: 'streak_3',
      emoji: '🔥',
      titleVi: '3 ngày vàng',
      titleEn: '3-day streak',
      descVi: '3 ngày liên tiếp đúng giờ',
      descEn: '3 consecutive days on time'),
  BadgeInfo(
      id: 'streak_7',
      emoji: '👑',
      titleVi: 'Tuần vàng',
      titleEn: 'Golden week',
      descVi: '7 ngày liên tiếp đúng giờ',
      descEn: '7 consecutive days on time'),
  BadgeInfo(
      id: 'streak_30',
      emoji: '💎',
      titleVi: 'Tháng vàng',
      titleEn: 'Golden month',
      descVi: '30 ngày liên tiếp đúng giờ',
      descEn: '30 consecutive days on time'),
  BadgeInfo(
      id: 'ontime_50',
      emoji: '💪',
      titleVi: 'Bền bỉ',
      titleEn: 'Steady',
      descVi: '50 lần uống đúng giờ',
      descEn: '50 doses taken on time'),
  BadgeInfo(
      id: 'ontime_100',
      emoji: '🏆',
      titleVi: 'Bậc thầy đúng giờ',
      titleEn: 'On-time master',
      descVi: '100 lần uống đúng giờ',
      descEn: '100 doses taken on time'),
];

class PurchaseRecord {
  final String id;
  final String medicineId;
  final String? medicineName;
  final String date;
  final int boxes;
  final int pricePerBox;
  final int pillsPerBox;

  const PurchaseRecord({
    required this.id,
    required this.medicineId,
    this.medicineName,
    required this.date,
    required this.boxes,
    required this.pricePerBox,
    this.pillsPerBox = 10,
  });

  int get total => boxes * pricePerBox;

  PurchaseRecord copyWith({
    String? id,
    String? medicineId,
    String? medicineName,
    String? date,
    int? boxes,
    int? pricePerBox,
    int? pillsPerBox,
  }) =>
      PurchaseRecord(
        id: id ?? this.id,
        medicineId: medicineId ?? this.medicineId,
        medicineName: medicineName ?? this.medicineName,
        date: date ?? this.date,
        boxes: boxes ?? this.boxes,
        pricePerBox: pricePerBox ?? this.pricePerBox,
        pillsPerBox: pillsPerBox ?? this.pillsPerBox,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'medicineId': medicineId,
        if (medicineName != null) 'medicineName': medicineName,
        'date': date,
        'boxes': boxes,
        'pricePerBox': pricePerBox,
        'pillsPerBox': pillsPerBox,
      };

  factory PurchaseRecord.fromJson(Map<String, dynamic> json) {
    final rawName = json['medicineName'] as String?;
    final trimmedName = rawName?.trim();
    return PurchaseRecord(
      id: json['id'] as String,
      medicineId: json['medicineId'] as String,
      medicineName:
          trimmedName == null || trimmedName.isEmpty ? null : trimmedName,
      date: json['date'] as String,
      boxes: json['boxes'] as int,
      pricePerBox: json['pricePerBox'] as int? ?? 0,
      pillsPerBox: json['pillsPerBox'] as int? ?? 10,
    );
  }
}

/// Thống kê tuân thủ theo ngày (cho biểu đồ cột 7 ngày).
class DailyAdherence {
  final DateTime day;
  final String weekdayLabel;
  final double rate;
  final int total;
  final int onTime;

  const DailyAdherence({
    required this.day,
    required this.weekdayLabel,
    required this.rate,
    required this.total,
    required this.onTime,
  });
}

/// Thống kê tuân thủ theo từng thuốc.
class MedicineAdherence {
  final Medicine medicine;
  final double onTimeRate;
  final int totalDoses;
  final int onTimeDoses;

  const MedicineAdherence({
    required this.medicine,
    required this.onTimeRate,
    required this.totalDoses,
    required this.onTimeDoses,
  });
}
