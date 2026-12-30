// File: lib/core/router/app_router.dart
// Purpose: go_router configuration with authentication and role-based route guards.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/admin/presentation/admin_screen.dart';
import '../../features/admin/presentation/analytics_screen.dart';
import '../../features/auth/data/auth_repository.dart';
import '../../features/auth/domain/auth_models.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/billing/presentation/billing_screen.dart';
import '../../features/consultation/presentation/consultation_review_screen.dart';
import '../../features/consultation/presentation/consultation_screen.dart';
import '../../features/documents/presentation/documents_screen.dart';
import '../../features/lab/presentation/lab_screen.dart';
import '../../features/patients/presentation/patients_screen.dart';
import '../../features/pharmacy/presentation/pharmacy_screen.dart';
import '../../features/preventive_care/presentation/preventive_screen.dart';
import '../../features/queue/presentation/queue_screen.dart';
import '../../features/vitals/presentation/vitals_screen.dart';
import '../preview/component_preview_screen.dart';
import 'app_shell.dart';

/// Provides the [GoRouter] configured with Cognito auth and role guards.
final appRouterProvider = Provider<GoRouter>((ref) {
  final authState = ref.watch(authControllerProvider);

  return GoRouter(
    initialLocation: '/login',
    redirect: (context, state) {
      if (authState.isLoading) return null;
      final session = authState.valueOrNull;
      final onLogin = state.matchedLocation == '/login';

      if (session == null) {
        return onLogin ? null : '/login';
      }
      if (onLogin) {
        return _homeForRole(session.role);
      }

      // Why: Prevent roles from opening routes they are not permitted to access.
      final loc = state.matchedLocation;
      if (loc.startsWith('/admin') &&
          session.role != ClinicRole.platformAdmin &&
          session.role != ClinicRole.admin) {
        return _homeForRole(session.role);
      }
      if (loc.startsWith('/analytics') && session.role != ClinicRole.doctor) {
        return _homeForRole(session.role);
      }
      if (session.role == ClinicRole.platformAdmin &&
          !loc.startsWith('/admin') &&
          !loc.startsWith('/preview')) {
        return '/admin';
      }
      if (loc.startsWith('/vitals') &&
          session.role != ClinicRole.doctor &&
          session.role != ClinicRole.nurse) {
        return _homeForRole(session.role);
      }
      if (loc.startsWith('/consult') &&
          session.role != ClinicRole.doctor &&
          session.role != ClinicRole.nurse) {
        return _homeForRole(session.role);
      }
      if (loc.startsWith('/queue') &&
          (session.role == ClinicRole.admin ||
              session.role == ClinicRole.platformAdmin ||
              session.role == ClinicRole.pharmacist)) {
        return _homeForRole(session.role);
      }
      if (loc.startsWith('/patients') &&
          (session.role == ClinicRole.admin ||
              session.role == ClinicRole.platformAdmin)) {
        return '/admin';
      }
      if (loc.startsWith('/billing') &&
          (session.role == ClinicRole.nurse ||
              session.role == ClinicRole.platformAdmin)) {
        return _homeForRole(session.role);
      }
      if (loc.startsWith('/lab') &&
          session.role != ClinicRole.doctor &&
          session.role != ClinicRole.nurse &&
          session.role != ClinicRole.receptionist) {
        return _homeForRole(session.role);
      }
      if (loc.startsWith('/pharmacy') &&
          session.role != ClinicRole.pharmacist &&
          session.role != ClinicRole.doctor) {
        return _homeForRole(session.role);
      }
      if (loc.startsWith('/care') &&
          session.role != ClinicRole.doctor &&
          session.role != ClinicRole.nurse) {
        return _homeForRole(session.role);
      }
      if (loc.startsWith('/documents') && session.role != ClinicRole.doctor) {
        return _homeForRole(session.role);
      }
      return null;
    },
    routes: [
      GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
      ShellRoute(
        builder: (context, state, child) => AppShell(child: child),
        routes: [
          GoRoute(path: '/queue', builder: (_, __) => const QueueScreen()),
          GoRoute(
            path: '/patients',
            builder: (_, __) => const PatientsScreen(),
          ),
          GoRoute(path: '/vitals', builder: (_, __) => const VitalsScreen()),
          GoRoute(
            path: '/lab',
            builder: (context, state) => LabScreen(
              initialPatientId: state.uri.queryParameters['patientId'],
            ),
          ),
          GoRoute(
            path: '/consult/:patientId',
            builder: (context, state) => ConsultationScreen(
              patientId: state.pathParameters['patientId'] ?? '',
            ),
          ),
          GoRoute(
            path: '/consult/:patientId/review',
            builder: (context, state) => ConsultationReviewScreen(
              patientId: state.pathParameters['patientId'] ?? '',
            ),
          ),
          GoRoute(path: '/billing', builder: (_, __) => const BillingScreen()),
          GoRoute(
            path: '/pharmacy',
            builder: (_, __) => const PharmacyScreen(),
          ),
          GoRoute(
            path: '/care',
            builder: (context, state) => PreventiveScreen(
              initialPatientId: state.uri.queryParameters['patientId'],
            ),
          ),
          GoRoute(
            path: '/documents',
            builder: (context, state) => DocumentsScreen(
              initialPatientId: state.uri.queryParameters['patientId'],
              initialVisitId: state.uri.queryParameters['visitId'],
            ),
          ),
          GoRoute(
            path: '/analytics',
            builder: (_, __) => const AnalyticsScreen(),
          ),
          GoRoute(path: '/admin', builder: (_, __) => const AdminScreen()),
          GoRoute(
            path: '/preview',
            builder: (context, state) => Consumer(
              builder: (context, ref, _) => ComponentPreviewScreen(
                isDarkMode: ref.watch(isDarkModeProvider),
                onToggleTheme: (v) =>
                    ref.read(isDarkModeProvider.notifier).state = v,
              ),
            ),
          ),
        ],
      ),
    ],
  );
});

String _homeForRole(ClinicRole role) => switch (role) {
  ClinicRole.platformAdmin || ClinicRole.admin => '/admin',
  ClinicRole.pharmacist => '/pharmacy',
  _ => '/queue',
};
