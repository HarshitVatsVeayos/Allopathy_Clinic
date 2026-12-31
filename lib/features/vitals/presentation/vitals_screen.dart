// File: lib/features/vitals/presentation/vitals_screen.dart
// Purpose: S4 Vitals entry (with blood sugar + fasting/random/PP) and trend charts.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/connectivity_provider.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/widgets/veayos_state_view.dart';
import '../../../core/widgets/veayos_trend_chart.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../../patients/data/patient_repository.dart';
import '../data/vitals_repository.dart';
import '../domain/vitals_models.dart';

/// Vitals entry and trend charts screen (`S4`, Doctor & Receptionist only).
class VitalsScreen extends ConsumerStatefulWidget {
  /// Creates a [VitalsScreen], optionally pre-selecting [initialPatientId].
  const VitalsScreen({super.key, this.initialPatientId});

  final String? initialPatientId;

  @override
  ConsumerState<VitalsScreen> createState() => _VitalsScreenState();
}

class _VitalsScreenState extends ConsumerState<VitalsScreen> {
  String _patientId = '';

  @override
  void initState() {
    super.initState();
    final initial = widget.initialPatientId ?? '';
    if (initial.isNotEmpty) {
      _patientId = initial;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadHistory(initial);
      });
    }
  }

  String _sys = '';
  String _dia = '';
  String _pulse = '';
  String _temp = '';
  String _spo2 = '';
  String _weight = '';
  String _height = '';
  String _sugar = '';
  String _sugarType = 'Random';

  bool _loading = false;
  String? _error;
  List<VitalsModel> _history = [];

  Future<void> _loadHistory(String pid) async {
    setState(() {
      _patientId = pid;
      _loading = true;
      _error = null;
    });
    try {
      final list = await ref
          .read(vitalsRepositoryProvider)
          .getVitalsHistory(pid);
      if (mounted) setState(() => _history = list);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveVitals() async {
    if (_patientId.isEmpty) {
      setState(() => _error = 'Select a patient first.');
      return;
    }
    setState(() => _error = null);
    try {
      await ref
          .read(vitalsRepositoryProvider)
          .recordVitals(
            patientId: _patientId,
            bpSystolic: int.tryParse(_sys.trim()),
            bpDiastolic: int.tryParse(_dia.trim()),
            pulseBpm: int.tryParse(_pulse.trim()),
            tempF: double.tryParse(_temp.trim()),
            spo2Pct: int.tryParse(_spo2.trim()),
            weightKg: double.tryParse(_weight.trim()),
            heightCm: double.tryParse(_height.trim()),
            bloodSugarMgDl: double.tryParse(_sugar.trim()),
            sugarType: _sugarType,
          );
      await _loadHistory(_patientId);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final conn = ref.watch(connectivityProvider);
    final role =
        ref.watch(authControllerProvider).valueOrNull?.role ??
        ClinicRole.receptionist;
    if (role != ClinicRole.doctor && role != ClinicRole.receptionist) {
      return const Padding(
        padding: EdgeInsets.all(VeayosSpace.s6),
        child: VeayosAlertBanner(
          severity: VeayosAlertSeverity.critical,
          title: 'Access restricted',
          message:
              'Only Doctor and Receptionist roles can record or view vitals.',
        ),
      );
    }

    final patients = ref.watch(patientListProvider).valueOrNull ?? [];
    final latest = _history.isNotEmpty ? _history.last : null;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(VeayosSpace.s5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_error != null) ...[
            VeayosAlertBanner(
              severity: VeayosAlertSeverity.critical,
              title: 'Vitals error',
              message: _error!,
            ),
            const SizedBox(height: VeayosSpace.s3),
          ],
          VeayosSectionCard(
            title: 'Record Vitals',
            trailing: DropdownButton<String>(
              value: _patientId.isEmpty ? null : _patientId,
              hint: const Text('Select patient'),
              items: [
                for (final p in patients)
                  DropdownMenuItem(
                    value: p.id,
                    child: Text('${p.uhid} · ${p.name}'),
                  ),
              ],
              onChanged: (v) {
                if (v != null) _loadHistory(v);
              },
            ),
            child: Wrap(
              spacing: VeayosSpace.s3,
              runSpacing: VeayosSpace.s3,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                SizedBox(
                  width: 115,
                  child: VeayosField(
                    label: 'BP Systolic',
                    unit: 'mmHg',
                    isNumeric: true,
                    onChanged: (v) => _sys = v,
                  ),
                ),
                SizedBox(
                  width: 115,
                  child: VeayosField(
                    label: 'BP Diastolic',
                    unit: 'mmHg',
                    isNumeric: true,
                    onChanged: (v) => _dia = v,
                  ),
                ),
                SizedBox(
                  width: 105,
                  child: VeayosField(
                    label: 'Pulse',
                    unit: 'bpm',
                    isNumeric: true,
                    onChanged: (v) => _pulse = v,
                  ),
                ),
                SizedBox(
                  width: 105,
                  child: VeayosField(
                    label: 'Temp',
                    unit: '°F',
                    isNumeric: true,
                    onChanged: (v) => _temp = v,
                  ),
                ),
                SizedBox(
                  width: 105,
                  child: VeayosField(
                    label: 'SpO2',
                    unit: '%',
                    isNumeric: true,
                    onChanged: (v) => _spo2 = v,
                  ),
                ),
                SizedBox(
                  width: 105,
                  child: VeayosField(
                    label: 'Weight',
                    unit: 'kg',
                    isNumeric: true,
                    onChanged: (v) => _weight = v,
                  ),
                ),
                SizedBox(
                  width: 105,
                  child: VeayosField(
                    label: 'Height',
                    unit: 'cm',
                    isNumeric: true,
                    onChanged: (v) => _height = v,
                  ),
                ),
                SizedBox(
                  width: 120,
                  child: VeayosField(
                    label: 'Blood Sugar',
                    unit: 'mg/dL',
                    isNumeric: true,
                    onChanged: (v) => _sugar = v,
                  ),
                ),
                DropdownButton<String>(
                  value: _sugarType,
                  items: const [
                    DropdownMenuItem(value: 'Random', child: Text('Random')),
                    DropdownMenuItem(value: 'Fasting', child: Text('Fasting')),
                    DropdownMenuItem(value: 'PP', child: Text('PP')),
                  ],
                  onChanged: (v) => setState(() => _sugarType = v ?? 'Random'),
                ),
                VeayosButton(
                  label: 'Save Vitals',
                  onPressed: conn == VeayosConnectionState.offline
                      ? null
                      : _saveVitals,
                ),
              ],
            ),
          ),
          const SizedBox(height: VeayosSpace.s4),
          VeayosSectionCard(
            title: 'Latest Vitals & Trend Charts',
            child: VeayosStateView(
              isLoading: _loading,
              isEmpty: latest == null,
              connectionState: conn,
              errorMessage: _error,
              emptyTitle: 'No vitals recorded',
              emptyMessage: 'Select a patient and save vitals to see trends.',
              child: latest == null
                  ? const SizedBox.shrink()
                  : Column(
                      children: [
                        VeayosVitalsRow(
                          label: 'Blood Pressure',
                          value:
                              (latest.bpSystolic != null &&
                                  latest.bpDiastolic != null)
                              ? '${latest.bpSystolic}/${latest.bpDiastolic}'
                              : null,
                          unit: 'mmHg',
                        ),
                        VeayosVitalsRow(
                          label: 'Temperature',
                          value: latest.tempF?.toString(),
                          unit: '°F',
                          state: (latest.tempF ?? 98.6) >= 100.4
                              ? VeayosVitalsState.outOfRange
                              : VeayosVitalsState.normal,
                          flagText: 'Fever',
                        ),
                        VeayosVitalsRow(
                          label: 'Blood Sugar ($_sugarType)',
                          value: latest.bloodSugarMgDl?.toString(),
                          unit: 'mg/dL',
                        ),
                        VeayosVitalsRow(
                          label: 'BMI (Server)',
                          value: latest.bmi?.toString(),
                          unit: 'kg/m²',
                        ),
                        const SizedBox(height: VeayosSpace.s4),
                        Row(
                          children: [
                            Expanded(
                              child: VeayosTrendChart(
                                title: 'Systolic BP Trend',
                                unit: 'mmHg',
                                values: _history
                                    .where((v) => v.bpSystolic != null)
                                    .map((v) => v.bpSystolic!.toDouble())
                                    .toList(),
                              ),
                            ),
                            const SizedBox(width: VeayosSpace.s3),
                            Expanded(
                              child: VeayosTrendChart(
                                title: 'Blood Sugar Trend',
                                unit: 'mg/dL',
                                values: _history
                                    .where((v) => v.bloodSugarMgDl != null)
                                    .map((v) => v.bloodSugarMgDl!)
                                    .toList(),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
