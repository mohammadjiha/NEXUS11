import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

/// NEXUS Scan — a machine TYPE (the library: "leg press") and a gym's
/// actual MACHINES of that type ("Leg press — machine 2", its own QR,
/// place and status).
///
/// machineTypes/{typeId}            — the library, edited by the super admin
///                                    on top of [kDefaultMachineTypes].
/// gyms/{gymId}/machines/{machineId} — the gym's machines, by its owner or a
///                                    coach the owner allowed.

/// A kind of machine, from the library.
class MachineType {
  const MachineType({
    required this.id,
    required this.en,
    required this.ar,
    this.equipment = 'machine',
    this.muscles = const [],
    this.hints = const [],
    this.howToAr = '',
    this.howToEn = '',
    this.videoUrl = '',
  });

  final String id;
  final String en;
  final String ar;

  /// The library's equipment word for it ('machine', 'cable', 'smith
  /// machine', 'bench'…) — what «أجهزة النادي» turns on and off.
  final String equipment;

  /// Library muscle groups ('Chest', 'Legs'…).
  final List<String> muscles;

  /// Words of the library exercises done on it ('leg press'): the exercises
  /// a new machine of this type is offered first.
  final List<String> hints;

  /// How to set it up and use it.
  final String howToAr;
  final String howToEn;
  final String videoUrl;

  /// Whether the library exercise [name] is one of this type's.
  bool suits(String name) {
    final n = name.toLowerCase();
    return hints.any((h) => n.contains(h.toLowerCase()));
  }

  Map<String, dynamic> toJson() => {
        'en': en,
        'ar': ar,
        'equipment': equipment,
        'muscles': muscles,
        'hints': hints,
        'howToAr': howToAr,
        'howToEn': howToEn,
        'videoUrl': videoUrl,
      };

  factory MachineType.fromJson(String id, Map<String, dynamic> m) =>
      MachineType(
        id: id,
        en: _str(m['en']),
        ar: _str(m['ar']),
        equipment: _str(m['equipment'], 'machine'),
        muscles: _strings(m['muscles']),
        hints: _strings(m['hints']),
        howToAr: _str(m['howToAr']),
        howToEn: _str(m['howToEn']),
        videoUrl: _str(m['videoUrl']),
      );
}

/// Whether a machine can be used.
enum MachineStatus {
  available,
  maintenance,
  outOfService;

  static MachineStatus parse(Object? v) => switch (v) {
        'maintenance' => MachineStatus.maintenance,
        'out' => MachineStatus.outOfService,
        _ => MachineStatus.available,
      };

  String get wire => switch (this) {
        MachineStatus.available => 'available',
        MachineStatus.maintenance => 'maintenance',
        MachineStatus.outOfService => 'out',
      };
}

/// One machine on a gym's floor.
class GymMachine {
  const GymMachine({
    required this.id,
    required this.typeId,
    required this.name,
    required this.code,
    required this.qrToken,
    this.location = '',
    this.exercises = const [],
    this.howTo = '',
    this.videoUrl = '',
    this.status = MachineStatus.available,
    this.flagged = false,
  });

  final String id;
  final String typeId;

  /// What players see: «ضغط أرجل — جهاز 2».
  final String name;

  /// The short number on the sticker ("LP-02") — staff can tell the machine
  /// even when the code won't scan.
  final String code;

  /// The secret the QR carries ([machineQrPayload]). A new one is issued
  /// when a sticker is damaged or copied; the old one stops working.
  final String qrToken;

  final String location;

  /// Library names of the exercises done on it.
  final List<String> exercises;

  /// The gym's own instructions and video; empty → the type's.
  final String howTo;
  final String videoUrl;

  final MachineStatus status;

  /// Two or more members reported it broken and nobody has looked yet
  /// (set by the server, cleared by staff): «في بلاغ عطل — قيد التحقق».
  final bool flagged;

  bool get usable => status == MachineStatus.available;

  /// Whether [exerciseName] is done on this machine.
  bool has(String exerciseName) {
    final n = exerciseName.toLowerCase();
    return exercises.any((e) => e.toLowerCase() == n);
  }

  Map<String, dynamic> toJson() => {
        'typeId': typeId,
        'name': name,
        'code': code,
        'qrToken': qrToken,
        'location': location,
        'exercises': exercises,
        'howTo': howTo,
        'videoUrl': videoUrl,
        'status': status.wire,
      };

  GymMachine copyWith({
    String? typeId,
    String? name,
    String? code,
    String? qrToken,
    String? location,
    List<String>? exercises,
    String? howTo,
    String? videoUrl,
    MachineStatus? status,
  }) =>
      GymMachine(
        id: id,
        typeId: typeId ?? this.typeId,
        name: name ?? this.name,
        code: code ?? this.code,
        qrToken: qrToken ?? this.qrToken,
        location: location ?? this.location,
        exercises: exercises ?? this.exercises,
        howTo: howTo ?? this.howTo,
        videoUrl: videoUrl ?? this.videoUrl,
        status: status ?? this.status,
        flagged: flagged,
      );

  factory GymMachine.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const <String, dynamic>{};
    return GymMachine(
      id: d.id,
      typeId: _str(m['typeId']),
      name: _str(m['name']),
      code: _str(m['code']),
      qrToken: _str(m['qrToken']),
      location: _str(m['location']),
      exercises: _strings(m['exercises']),
      howTo: _str(m['howTo']),
      videoUrl: _str(m['videoUrl']),
      status: MachineStatus.parse(m['status']),
      flagged: m['flagged'] == true,
    );
  }
}

String _str(Object? v, [String fallback = '']) =>
    v is String ? v : fallback;

List<String> _strings(Object? v) =>
    v is List ? [for (final x in v) if (x is String && x.isNotEmpty) x] : const [];

// ── The QR ──────────────────────────────────────────────────────────────────

/// What a NEXUS machine QR holds: a prefix and the machine's secret token —
/// no player data, not even the machine's id.
const kMachineQrPrefix = 'NEXUS-M1:';

String machineQrPayload(String token) => '$kMachineQrPrefix$token';

/// The token in a scanned code, or null when it isn't a NEXUS machine code.
String? machineTokenOf(String raw) {
  final s = raw.trim();
  if (!s.startsWith(kMachineQrPrefix)) return null;
  final t = s.substring(kMachineQrPrefix.length);
  return RegExp(r'^[A-Za-z0-9]{20,64}$').hasMatch(t) ? t : null;
}

/// A fresh secret token (24 letters and digits, from a secure source).
String newMachineToken([Random? random]) {
  const chars =
      'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789';
  final r = random ?? Random.secure();
  return List.generate(24, (_) => chars[r.nextInt(chars.length)]).join();
}

/// The next short code for a machine of [type] in a gym that already uses
/// [taken]: the type's prefix and the next free number ("LP-03").
String nextMachineCode(MachineType type, Iterable<String> taken) {
  final words = type.en
      .split(RegExp(r'[^A-Za-z]+'))
      .where((w) => w.isNotEmpty)
      .toList();
  var prefix = words.length >= 2
      ? '${words[0][0]}${words[1][0]}'
      : (words.isEmpty ? 'MC' : words[0].substring(0, min(2, words[0].length)));
  prefix = prefix.toUpperCase();
  final used = {for (final c in taken) c.toUpperCase()};
  for (var n = 1;; n++) {
    final code = '$prefix-${n.toString().padLeft(2, '0')}';
    if (!used.contains(code)) return code;
  }
}
