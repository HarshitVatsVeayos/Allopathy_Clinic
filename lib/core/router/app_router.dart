// File: lib/core/router/app_router.dart
// Purpose: go_router configuration with authentication and role-based route guards.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/admin/data/onboarding_repository.dart';
import '../../features/admin/presentation/admin_screen.dart';
import '../../features/admin/presentation/analytics_screen.dart';
import '../../features/admin/presentation/clinic_settings_screens.dart';
import '../../features/admin/presentation/letterhead_screen.dart';
import '../../features/admin/presentation/platform_admin_screen.dart';
import '../../features/auth/data/auth_repository.dart';
import '../../features/auth/domain/auth_models.dart';
import '../../features/auth/presentation/doctor_welcome_flow.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/billing/presentation/billing_screen.dart';
import '../../features/billing/presentation/records_screen.dart';
import '../../features/consultation/presentation/consultation_queue_screen.dart';
import '../../features/consultation/presentation/consultation_review_screen.dart';
import '../../features/consultation/presentation/consultation_screen.dart';
import '../../features/consultation/presentation/print_rx_screen.dart';
import '../../features/dashboard/presentation/doctor_dashboard_screen.dart';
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
  final refresh = ValueNotifier<int>(0);
  ref.onDispose(refresh.dispose);
  ref.listen(authControllerProvider, (_, __) => refresh.value++);
  ref.listen(doctorOnboardingStateProvider, (_, __) => refresh.value++);

  return GoRouter(
    initialLocation: '/login',
    refreshListenable: refresh,
    redirect: (context, state) {
      final authState = ref.read(authControllerProvider);
      final doctorOnboardingAsync = ref.read(doctorOnboardingStateProvider);
      if (authState.isLoading) return null;
      final session = authState.valueOrNull;
      final loc = state.matchedLocation;
      final onLogin = loc == '/login';

      if (session == null) {
        return onLogin ? null : '/login';
      }

      final needsWelcome =
          session.role == ClinicRole.doctor &&
          doctorOnboardingAsync.valueOrNull?.hasSeenWelcome == false;

      if (onLogin) {
        return needsWelcome ? '/welcome' : _homeForRole(session.role);
      }

      if (session.role == ClinicRole.doctor) {
        if (needsWelcome && !loc.startsWith('/welcome')) {
          return '/welcome';
        }
        if (loc.startsWith('/welcome') &&
            doctorOnboardingAsync.valueOrNull?.hasSeenWelcome == true) {
          return '/dashboard';
        }
      } else if (loc.startsWith('/welcome')) {
        return _homeForRole(session.role);
      }
      if (loc.startsWith('/dashboard') && session.role != ClinicRole.doctor) {
        return _homeForRole(session.role);
      }

      // Why: Prevent roles from opening routes they are not permitted to access.
      if (session.role == ClinicRole.platformAdmin) {
        if (loc == '/admin') return '/admin/onboard';
        if (!loc.startsWith('/admin') && !loc.startsWith('/preview')) {
          return '/admin/onboard';
        }
        return null;
      }

      if (loc == '/admin/onboard' ||
          loc == '/admin/presets' ||
          loc == '/admin/access') {
        return session.role == ClinicRole.doctor
            ? '/admin'
            : _homeForRole(session.role);
      }

      if (loc.startsWith('/admin') && session.role != ClinicRole.doctor) {
        return _homeForRole(session.role);
      }
      if ((loc.startsWith('/my-settings') || loc.startsWith('/letterhead')) &&
          session.role != ClinicRole.doctor) {
        return _homeForRole(session.role);
      }
      if (loc.startsWith('/analytics') && session.role != ClinicRole.doctor) {
        return _homeForRole(session.role);
      }
      if (loc.startsWith('/vitals') && session.role != ClinicRole.doctor) {
        return _homeForRole(session.role);
      }
      if (loc.startsWith('/consult') && session.role != ClinicRole.doctor) {
        return _homeForRole(session.role);
      }
      if (loc.startsWith('/queue') && session.role == ClinicRole.pharmacist) {
        return _homeForRole(session.role);
      }
      if (loc.startsWith('/lab') &&
          session.role != ClinicRole.doctor &&
          session.role != ClinicRole.receptionist) {
        return _homeForRole(session.role);
      }
      if (loc.startsWith('/pharmacy') &&
          session.role != ClinicRole.pharmacist &&
          session.role != ClinicRole.doctor) {
        return _homeForRole(session.role);
      }
      if (loc.startsWith('/care') && session.role != ClinicRole.doctor) {
        return _homeForRole(session.role);
      }
      if (loc.startsWith('/documents') && session.role != ClinicRole.doctor) {
        return _homeForRole(session.role);
      }
      if ((loc.startsWith('/print-rx') || loc.startsWith('/records')) &&
          session.role != ClinicRole.doctor &&
          session.role != ClinicRole.receptionist) {
        return _homeForRole(session.role);
      }
      return null;
    },
    routes: [
      GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
      GoRoute(
        path: '/welcome',
        builder: (_, __) => const DoctorWelcomeScreen(),
      ),
      ShellRoute(
        builder: (context, state, child) => AppShell(child: child),
        routes: [
          GoRoute(
            path: '/dashboard',
            builder: (_, __) => const DoctorDashboardScreen(),
          ),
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
            path: '/consultation',
            builder: (_, __) => const StartOrResumeConsultationScreen(),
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
            path: '/records',
            builder: (_, __) => const ReceptionRecordsScreen(),
          ),
          GoRoute(
            path: '/print-rx',
            builder: (context, state) => PrintRxScreen(
              initialVisitId: state.uri.queryParameters['visitId'],
            ),
          ),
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
          GoRoute(
            path: '/admin/onboard',
            builder: (_, __) => const PlatformAdminScreen(
              section: PlatformAdminSection.onboard,
            ),
          ),
          GoRoute(
            path: '/admin/presets',
            builder: (_, __) => const PlatformAdminScreen(
              section: PlatformAdminSection.presets,
            ),
          ),
          GoRoute(
            path: '/admin/access',
            builder: (_, __) =>
                const PlatformAdminScreen(section: PlatformAdminSection.access),
          ),
          GoRoute(path: '/admin', builder: (_, __) => const AdminScreen()),
          GoRoute(
            path: '/my-settings/clinic',
            builder: (_, __) => const AdminScreen(),
          ),
          GoRoute(
            path: '/my-settings/letterhead',
            builder: (_, __) => const LetterheadScreen(),
          ),
          GoRoute(
            path: '/my-settings/profile',
            builder: (_, __) => const DoctorProfileClinicScreen(),
          ),
          GoRoute(
            path: '/my-settings/permits',
            builder: (_, __) => const RegulatoryPermitsScreen(),
          ),
          GoRoute(
            path: '/my-settings/security',
            builder: (_, __) => const LoginSecurityScreen(),
          ),
          GoRoute(
            path: '/letterhead',
            builder: (_, __) => const LetterheadScreen(),
          ),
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
  ClinicRole.platformAdmin => '/admin/onboard',
  ClinicRole.doctor => '/dashboard',
  ClinicRole.pharmacist => '/pharmacy',
  _ => '/queue',
};
