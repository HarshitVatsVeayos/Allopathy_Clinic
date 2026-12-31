// File: lib/core/router/app_shell.dart
// Purpose: Expanded labeled clinical sidebar (matching Derma reference with bottom MY SETTINGS for Doctor) and responsive phone drawer/bottom nav.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/admin/data/admin_repository.dart';
import '../../features/auth/data/auth_repository.dart';
import '../../features/auth/domain/auth_models.dart';
import '../network/connectivity_provider.dart';
import '../theme/veayos_theme.dart';
import '../theme/veayos_tokens.dart';
import '../theme/veayos_typography.dart';
import '../widgets/veayos_widgets.dart';

/// Holds dark-mode preference across the app shell.
final isDarkModeProvider = StateProvider<bool>((ref) => false);

typedef _NavEntry = ({
  String route,
  String label,
  IconData icon,
  List<String>? matchPrefixes,
});

/// Responsive clinical shell:
/// - `>= 860px`: expanded labeled left sidebar with bottom `MY SETTINGS` for Doctors
/// - `< 860px`: slide-out navigation drawer + bottom navigation bar
class AppShell extends ConsumerWidget {
  /// Creates an [AppShell].
  const AppShell({super.key, required this.child});

  final Widget child;

  bool _isActive(String location, _NavEntry item) {
    if (location.startsWith(item.route)) return true;
    final extras = item.matchPrefixes;
    if (extras != null) {
      for (final prefix in extras) {
        if (location.startsWith(prefix)) return true;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.veayosColors;
    final session = ref.watch(authControllerProvider).valueOrNull;
    final role = session?.role ?? ClinicRole.receptionist;
    final isDark = ref.watch(isDarkModeProvider);
    final conn = ref.watch(connectivityProvider);
    final location = GoRouterState.of(context).matchedLocation;
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 860;
    final sidebarWidth = width >= 1100 ? 224.0 : 192.0;

    final clinic = role == ClinicRole.platformAdmin
        ? null
        : ref.watch(clinicSettingsProvider).valueOrNull;
    final inventoryEnabled = clinic?.inventoryEnabled ?? true;
    final mainItems = _mainItemsForRole(
      role,
      inventoryEnabled: inventoryEnabled,
    );
    final settingsItems = role == ClinicRole.doctor
        ? _doctorSettingsItems
        : const <_NavEntry>[];

    final activeIdx = mainItems.indexWhere((i) => _isActive(location, i));

    Widget buildSidebarContent({required bool closeDrawerOnTap}) {
      final displayName = (clinic?.doctorName ?? '').trim().isNotEmpty
          ? clinic!.doctorName!
          : (session?.email.split('@').first ?? role.label);
      final clinicSubtitle = role == ClinicRole.platformAdmin
          ? 'VEAYOS Platform'
          : (clinic?.name ?? session?.clinicId ?? '');

      return Container(
        color: c.surfaceBrand,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Brand header + theme icon
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  VeayosSpace.s4,
                  VeayosSpace.s4,
                  VeayosSpace.s3,
                  VeayosSpace.s3,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(VeayosRadius.md),
                      ),
                      alignment: Alignment.center,
                      child: const Text(
                        'V',
                        style: TextStyle(
                          color: Color(0xFF0A4B94),
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    const SizedBox(width: VeayosSpace.s2),
                    Expanded(
                      child: Text(
                        'VEAYOS',
                        style: VeayosTypography.headingH4.copyWith(
                          color: c.textOnBrand,
                          letterSpacing: 0.5,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      tooltip: isDark
                          ? 'Switch to light mode'
                          : 'Switch to dark mode',
                      iconSize: 18,
                      color: c.textOnBrand.withValues(alpha: 0.85),
                      onPressed: () =>
                          ref.read(isDarkModeProvider.notifier).state = !isDark,
                      icon: Icon(
                        isDark
                            ? Icons.light_mode_outlined
                            : Icons.dark_mode_outlined,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: VeayosSpace.s2,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final item in mainItems)
                        _SidebarTile(
                          icon: item.icon,
                          label: item.label,
                          active: _isActive(location, item),
                          accentColor: c.actionAccent,
                          textColor: c.textOnBrand,
                          onTap: () {
                            if (closeDrawerOnTap) Navigator.of(context).pop();
                            context.go(item.route);
                          },
                        ),
                    ],
                  ),
                ),
              ),
              if (settingsItems.isNotEmpty) ...[
                Divider(height: 1, color: Colors.white.withValues(alpha: 0.14)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    VeayosSpace.s3,
                    VeayosSpace.s3,
                    VeayosSpace.s2,
                    VeayosSpace.s2,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(
                          left: VeayosSpace.s2,
                          bottom: VeayosSpace.s1,
                        ),
                        child: Text(
                          'MY SETTINGS',
                          style: VeayosTypography.caption.copyWith(
                            color: c.actionAccent,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.7,
                            fontSize: 10.5,
                          ),
                        ),
                      ),
                      for (final sItem in settingsItems)
                        _SidebarTile(
                          icon: sItem.icon,
                          label: sItem.label,
                          active: _isActive(location, sItem),
                          accentColor: c.actionAccent,
                          textColor: c.textOnBrand,
                          dense: true,
                          onTap: () {
                            if (closeDrawerOnTap) Navigator.of(context).pop();
                            context.go(sItem.route);
                          },
                        ),
                    ],
                  ),
                ),
              ],
              Divider(height: 1, color: Colors.white.withValues(alpha: 0.14)),
              Padding(
                padding: const EdgeInsets.all(VeayosSpace.s3),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      displayName,
                      style: VeayosTypography.bodySmall.copyWith(
                        color: c.textOnBrand,
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      '${role.label} · $clinicSubtitle',
                      style: VeayosTypography.caption.copyWith(
                        color: c.textOnBrand.withValues(alpha: 0.74),
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: VeayosSpace.s2),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: c.textOnBrand,
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.28),
                        ),
                        padding: const EdgeInsets.symmetric(
                          vertical: VeayosSpace.s2,
                          horizontal: VeayosSpace.s3,
                        ),
                      ),
                      icon: const Icon(Icons.logout, size: 16),
                      label: const Text('Sign out'),
                      onPressed: () =>
                          ref.read(authControllerProvider.notifier).signOut(),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      drawer: isWide
          ? null
          : Drawer(
              width: 248,
              child: buildSidebarContent(closeDrawerOnTap: true),
            ),
      bottomNavigationBar: isWide || mainItems.length < 2
          ? null
          : NavigationBar(
              backgroundColor: c.surfaceDefault,
              selectedIndex:
                  activeIdx >= 0 && activeIdx < mainItems.take(5).length
                  ? activeIdx
                  : 0,
              onDestinationSelected: (idx) =>
                  context.go(mainItems.take(5).elementAt(idx).route),
              destinations: [
                for (final item in mainItems.take(5))
                  NavigationDestination(
                    icon: Icon(item.icon),
                    label: item.label,
                  ),
              ],
            ),
      body: Row(
        children: [
          if (isWide)
            SizedBox(
              width: sidebarWidth,
              child: buildSidebarContent(closeDrawerOnTap: false),
            ),
          Expanded(
            child: Column(
              children: [
                _TopBar(
                  isWide: isWide,
                  clinicId: session?.clinicId ?? '',
                  clinicName: clinic?.name,
                  role: role,
                  isDark: isDark,
                  onToggleDark: (v) =>
                      ref.read(isDarkModeProvider.notifier).state = v,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: VeayosSpace.s4,
                    vertical: VeayosSpace.s2,
                  ),
                  child: VeayosConnectionBar(state: conn),
                ),
                Expanded(child: child),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static const List<_NavEntry> _doctorSettingsItems = [
    (
      route: '/my-settings/clinic',
      label: 'Clinic & GST Settings',
      icon: Icons.tune_outlined,
      matchPrefixes: ['/admin'],
    ),
    (
      route: '/my-settings/letterhead',
      label: 'Letterhead & A4',
      icon: Icons.branding_watermark_outlined,
      matchPrefixes: ['/letterhead'],
    ),
    (
      route: '/my-settings/profile',
      label: 'Profile & Clinic',
      icon: Icons.person_outline,
      matchPrefixes: null,
    ),
    (
      route: '/my-settings/permits',
      label: 'Permits',
      icon: Icons.verified_user_outlined,
      matchPrefixes: null,
    ),
    (
      route: '/my-settings/security',
      label: 'Login & Security',
      icon: Icons.lock_outline,
      matchPrefixes: null,
    ),
  ];

  List<_NavEntry> _mainItemsForRole(
    ClinicRole role, {
    required bool inventoryEnabled,
  }) {
    if (role == ClinicRole.receptionist) {
      return const [
        (
          route: '/queue',
          label: 'Queue',
          icon: Icons.format_list_numbered,
          matchPrefixes: null,
        ),
        (
          route: '/patients',
          label: 'Patients',
          icon: Icons.people_outline,
          matchPrefixes: null,
        ),
        (
          route: '/records',
          label: 'Records',
          icon: Icons.folder_shared_outlined,
          matchPrefixes: ['/billing'],
        ),
        (
          route: '/print-rx',
          label: 'Print Rx',
          icon: Icons.print_outlined,
          matchPrefixes: null,
        ),
        (
          route: '/lab',
          label: 'Lab slip',
          icon: Icons.biotech_outlined,
          matchPrefixes: null,
        ),
      ];
    }
    if (role == ClinicRole.platformAdmin) {
      return const [
        (
          route: '/admin/onboard',
          label: 'Onboard doctor',
          icon: Icons.person_add_alt_1_outlined,
          matchPrefixes: null,
        ),
        (
          route: '/admin/presets',
          label: 'Presets',
          icon: Icons.upload_file_outlined,
          matchPrefixes: null,
        ),
        (
          route: '/admin/access',
          label: 'Access',
          icon: Icons.verified_user_outlined,
          matchPrefixes: null,
        ),
      ];
    }
    if (role == ClinicRole.pharmacist) {
      return const [
        (
          route: '/pharmacy',
          label: 'Pharmacy',
          icon: Icons.local_pharmacy_outlined,
          matchPrefixes: null,
        ),
        (
          route: '/patients',
          label: 'Patients',
          icon: Icons.people_outline,
          matchPrefixes: null,
        ),
        (
          route: '/records',
          label: 'Records',
          icon: Icons.receipt_long_outlined,
          matchPrefixes: ['/billing'],
        ),
      ];
    }

    // Doctor (clean Derma-style list + conditional Pharmacy add-on)
    return [
      (
        route: '/dashboard',
        label: 'Dashboard',
        icon: Icons.bar_chart_rounded,
        matchPrefixes: ['/analytics'],
      ),
      (
        route: '/queue',
        label: 'Queue',
        icon: Icons.format_list_numbered,
        matchPrefixes: null,
      ),
      (
        route: '/patients',
        label: 'Patients',
        icon: Icons.people_outline,
        matchPrefixes: ['/care', '/vitals'],
      ),
      (
        route: '/consultation',
        label: 'Consultation',
        icon: Icons.medical_services_outlined,
        matchPrefixes: ['/consult'],
      ),
      (
        route: '/lab',
        label: 'Lab',
        icon: Icons.biotech_outlined,
        matchPrefixes: null,
      ),
      (
        route: '/records',
        label: 'Records',
        icon: Icons.receipt_long_outlined,
        matchPrefixes: ['/billing'],
      ),
      (
        route: '/print-rx',
        label: 'Print Rx',
        icon: Icons.print_outlined,
        matchPrefixes: null,
      ),
      (
        route: '/documents',
        label: 'Docs',
        icon: Icons.description_outlined,
        matchPrefixes: null,
      ),
      if (inventoryEnabled)
        (
          route: '/pharmacy',
          label: 'Pharmacy',
          icon: Icons.local_pharmacy_outlined,
          matchPrefixes: null,
        ),
    ];
  }
}

class _SidebarTile extends StatelessWidget {
  const _SidebarTile({
    required this.icon,
    required this.label,
    required this.active,
    required this.accentColor,
    required this.textColor,
    required this.onTap,
    this.dense = false,
  });

  final IconData icon;
  final String label;
  final bool active;
  final Color accentColor;
  final Color textColor;
  final VoidCallback onTap;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: dense ? 2 : 4),
      child: Material(
        color: active
            ? Colors.white.withValues(alpha: 0.14)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(VeayosRadius.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(VeayosRadius.md),
          onTap: onTap,
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: VeayosSpace.s3,
              vertical: dense ? 7 : 10,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(VeayosRadius.md),
              border: Border(
                left: BorderSide(
                  color: active ? accentColor : Colors.transparent,
                  width: 3,
                ),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: dense ? 17 : 19,
                  color: active
                      ? Colors.white
                      : textColor.withValues(alpha: 0.85),
                ),
                const SizedBox(width: VeayosSpace.s3),
                Expanded(
                  child: Text(
                    label,
                    style:
                        (dense
                                ? VeayosTypography.caption
                                : VeayosTypography.bodySmall)
                            .copyWith(
                              color: Colors.white,
                              fontWeight: active
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.isWide,
    required this.clinicId,
    this.clinicName,
    required this.role,
    required this.isDark,
    required this.onToggleDark,
  });

  final bool isWide;
  final String clinicId;
  final String? clinicName;
  final ClinicRole role;
  final bool isDark;
  final ValueChanged<bool> onToggleDark;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final titleSuffix = (clinicName ?? '').isNotEmpty ? clinicName! : clinicId;
    return Container(
      height: VeayosSize.topbar,
      padding: const EdgeInsets.symmetric(horizontal: VeayosSpace.s4),
      decoration: BoxDecoration(
        color: c.surfaceDefault,
        border: Border(
          bottom: BorderSide(
            color: c.borderDefault,
            width: VeayosStroke.hairline,
          ),
        ),
      ),
      child: Row(
        children: [
          if (!isWide)
            Builder(
              builder: (ctx) => IconButton(
                icon: const Icon(Icons.menu),
                onPressed: () => Scaffold.of(ctx).openDrawer(),
              ),
            ),
          Expanded(
            child: Text(
              'VEAYOS ClinicalOS · $titleSuffix',
              style: VeayosTypography.headingH4.copyWith(color: c.textPrimary),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          VeayosChip(
            label: role == ClinicRole.platformAdmin
                ? 'Platform Admin'
                : role.label,
            tone: VeayosChipTone.brand,
          ),
          const SizedBox(width: VeayosSpace.s2),
          Switch(value: isDark, onChanged: onToggleDark),
        ],
      ),
    );
  }
}
