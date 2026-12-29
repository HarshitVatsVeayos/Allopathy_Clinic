// File: lib/features/vitals/domain/vitals_models.dart
// Purpose: Domain model for patient Vitals measurements and server-computed BMI.

/// Recorded patient vital signs.
class VitalsModel {
  /// Creates a [VitalsModel].
  const VitalsModel({
    required this.id,
    required this.patientId,
    required this.recordedAt,
    this.bpSystolic,
    this.bpDiastolic,
    this.pulseBpm,
    this.tempF,
    this.spo2Pct,
    this.weightKg,
    this.heightCm,
    this.bmi,
    this.bloodSugarMgDl,
  });

  /// Parses a JSON map returned by the server.
  factory VitalsModel.fromJson(Map<String, dynamic> json) => VitalsModel(
    id: json['id'] as String? ?? '',
    patientId: json['patientId'] as String? ?? '',
    recordedAt: json['recordedAt'] as String? ?? '',
    bpSystolic: (json['bpSystolic'] as num?)?.toInt(),
    bpDiastolic: (json['bpDiastolic'] as num?)?.toInt(),
    pulseBpm: (json['pulseBpm'] as num?)?.toInt(),
    tempF: (json['tempF'] as num?)?.toDouble(),
    spo2Pct: (json['spo2Pct'] as num?)?.toInt(),
    weightKg: (json['weightKg'] as num?)?.toDouble(),
    heightCm: (json['heightCm'] as num?)?.toDouble(),
    bmi: (json['bmi'] as num?)?.toDouble(),
    bloodSugarMgDl: (json['bloodSugarMgDl'] as num?)?.toDouble(),
  );

  final String id;
  final String patientId;
  final String recordedAt;
  final int? bpSystolic;
  final int? bpDiastolic;
  final int? pulseBpm;
  final double? tempF;
  final int? spo2Pct;
  final double? weightKg;
  final double? heightCm;
  final double? bmi;
  final double? bloodSugarMgDl;
}
