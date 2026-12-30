// File: lib/features/admin/presentation/analytics_screen.dart
// Purpose: Doctor-only zero-PII Analytics screen showing visits, revenue, dues, and common diagnoses by branch/date.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/veayos_tokens.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import '../data/admin_repository.dart';
import '../domain/branch_models.dart';
import 'admin_reports_panel.dart';

/// Doctor-only `/analytics` workspace with assigned-branch filtering and Doctor-only common diagnoses.
class AnalyticsScreen extends ConsumerWidget {
  /// Creates an [AnalyticsScreen].
  const AnalyticsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(authControllerProvider).valueOrNull?.role;
    if (role != ClinicRole.doctor) {
      return const Padding(
        padding: EdgeInsets.all(VeayosSpace.s6),
        child: VeayosAlertBanner(
          severity: VeayosAlertSeverity.critical,
          title: 'Doctor access only',
          message:
              'Common diagnoses and clinical analytics are restricted to clinic Doctors.',
        ),
      );
    }

    final branches =
        ref.watch(myBranchesProvider).valueOrNull ?? const <BranchModel>[];
    return SingleChildScrollView(
      padding: const EdgeInsets.all(VeayosSpace.s5),
      child: AdminReportsPanel(
        clinics: const [],
        branches: branches,
        isPlatformAdmin: false,
        isDoctorView: true,
      ),
    );
  }
}
