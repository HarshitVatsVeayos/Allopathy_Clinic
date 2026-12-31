// File: lib/core/router/app_shell.dart
// Purpose: Responsive clinical shell with 76px nav rail on wide screens and bottom bar/drawer on phones.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/admin/data/admin_repository.dart';
import '../../features/admin/data/branch_state.dart';
import '../../features/admin/domain/branch_models.dart';
import '../../features/auth/data/auth_repository.dart';
import '../../features/auth/domain/auth_models.dart';
import '../network/connectivity_provider.dart';
import '../theme/veayos_theme.dart';
import '../theme/veayos_tokens.dart';
import '../theme/veayos_typography.dart';
import '../widgets/veayos_widgets.dart';

/// Holds dark-mode preference across the app shell.
final isDarkModeProvider = StateProvider<bool>((ref) => false);

/// Responsive clinical shell: 76px left nav rail on wide screens, bottom bar + drawer on phones.
class AppShell extends ConsumerWidget {
  /// Creates an [AppShell].
  const AppShell({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.veayosColors;
    // Reset active branch cleanly when the signed-in user changes or signs out.
    ref.listen<AsyncValue<AuthSession?>>(authControllerProvider, (prev, next) {
      if (prev?.valueOrNull?.userId != next.valueOrNull?.userId) {
        ref.read(activeBranchIdProvider.notifier).state = null;
      }
    });
    final session = ref.watch(authControllerProvider).valueOrNull;
    final role = session?.role ?? ClinicRole.receptionist;
    final isDark = ref.watch(isDarkModeProvider);
    final conn = ref.watch(connectivityProvider);
    final branches =
        ref.watch(myBranchesProvider).valueOrNull ?? const <BranchModel>[];
    final activeBranchId = ref.watch(activeBranchIdProvider);
    final effectiveBranchId =
        (activeBranchId != null && branches.any((b) => b.id == activeBranchId))
        ? activeBranchId
        : (branches.isNotEmpty ? branches.first.id : null);
    final location = GoRouterState.of(context).matchedLocation;
    final isWide = MediaQuery.sizeOf(context).width >= 720;

    final navItems = _navItemsForRole(role);
    final activeIndex = navItems.indexWhere(
      (i) => location.startsWith(i.route),
    );

    return Scaffold(
      drawer: isWide
          ? null
          : Drawer(
              backgroundColor: c.surfaceBrand,
              child: SafeArea(
                child: Column(
                  children: [
                    ListTile(
                      title: Text(
                        'VEAYOS ClinicalOS',
                        style: VeayosTypography.headingH4.copyWith(
                          color: c.textOnBrand,
                        ),
                      ),
                      subtitle: Text(
                        '${session?.clinicId ?? ''} · ${role.label}',
                        style: VeayosTypography.caption.copyWith(
                          color: c.textOnBrand,
                        ),
                      ),
                    ),
                    for (final item in navItems)
                      ListTile(
                        leading: Icon(item.icon, color: c.textOnBrand),
                        title: Text(
                          item.label,
                          style: VeayosTypography.bodySmall.copyWith(
                            color: c.textOnBrand,
                          ),
                        ),
                        selected: location.startsWith(item.route),
                        onTap: () {
                          Navigator.of(context).pop();
                          context.go(item.route);
                        },
                      ),
                    const Spacer(),
                    ListTile(
                      leading: Icon(Icons.logout, color: c.textOnBrand),
                      title: Text(
                        'Sign out',
                        style: VeayosTypography.bodySmall.copyWith(
                          color: c.textOnBrand,
                        ),
                      ),
                      onTap: () =>
                          ref.read(authControllerProvider.notifier).signOut(),
                    ),
                  ],
                ),
              ),
            ),
      bottomNavigationBar: isWide
          ? null
          : NavigationBar(
              backgroundColor: c.surfaceDefault,
              selectedIndex: activeIndex < 0 ? 0 : activeIndex,
              onDestinationSelected: (idx) => context.go(navItems[idx].route),
              destinations: [
                for (final item in navItems)
                  NavigationDestination(
                    icon: Icon(item.icon),
                    label: item.label,
                  ),
              ],
            ),
      body: Row(
        children: [
          if (isWide)
            Container(
              width: VeayosSize.nav,
              color: c.surfaceBrand,
              padding: const EdgeInsets.symmetric(vertical: VeayosSpace.s4),
              child: Column(
                children: [
                  Container(
                    width: VeayosSize.controlLg,
                    height: VeayosSize.controlLg,
                    decoration: BoxDecoration(
                      color: c.actionPrimary,
                      borderRadius: BorderRadius.circular(VeayosRadius.lg),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'V',
                      style: VeayosTypography.headingH3.copyWith(
                        color: c.textOnBrand,
                      ),
                    ),
                  ),
                  const SizedBox(height: VeayosSpace.s5),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          for (final item in navItems)
                            _NavButton(
                              icon: item.icon,
                              label: item.label,
                              active: location.startsWith(item.route),
                              onTap: () => context.go(item.route),
                            ),
                        ],
                      ),
                    ),
                  ),
                  _NavButton(
                    icon: Icons.logout,
                    label: 'Sign out',
                    active: false,
                    onTap: () =>
                        ref.read(authControllerProvider.notifier).signOut(),
                  ),
                ],
              ),
            ),
          Expanded(
            child: Column(
              children: [
                _TopBar(
                  isWide: isWide,
                  clinicId: session?.clinicId ?? '',
                  role: role,
                  branches: branches,
                  selectedBranchId: effectiveBranchId,
                  onSelectBranch: (id) =>
                      ref.read(activeBranchIdProvider.notifier).state = id,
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

  List<({String route, String label, IconData icon})> _navItemsForRole(
    ClinicRole role,
  ) {
    final items = <({String route, String label, IconData icon})>[];
    if (role == ClinicRole.receptionist || role == ClinicRole.doctor) {
      items.add((
        route: '/queue',
        label: 'Queue',
        icon: Icons.format_list_numbered,
      ));
    }
    if (role != ClinicRole.platformAdmin) {
      items.add((
        route: '/patients',
        label: 'Patients',
        icon: Icons.people_outline,
      ));
    }
    if (role == ClinicRole.doctor || role == ClinicRole.receptionist) {
      items.add((
        route: '/vitals',
        label: 'Vitals',
        icon: Icons.monitor_heart_outlined,
      ));
    }
    if (role == ClinicRole.doctor) {
      items.add((
        route: '/care',
        label: 'Care',
        icon: Icons.event_repeat_outlined,
      ));
    }
    if (role == ClinicRole.doctor || role == ClinicRole.receptionist) {
      items.add((route: '/lab', label: 'Lab', icon: Icons.biotech_outlined));
    }
    if (role == ClinicRole.pharmacist || role == ClinicRole.doctor) {
      items.add((
        route: '/pharmacy',
        label: 'Pharmacy',
        icon: Icons.local_pharmacy_outlined,
      ));
    }
    if (role != ClinicRole.platformAdmin) {
      items.add((
        route: '/billing',
        label: 'Billing',
        icon: Icons.receipt_long_outlined,
      ));
    }
    if (role == ClinicRole.doctor) {
      items.add((
        route: '/documents',
        label: 'Docs',
        icon: Icons.description_outlined,
      ));
      items.add((
        route: '/analytics',
        label: 'Analytics',
        icon: Icons.analytics_outlined,
      ));
      items.add((
        route: '/admin',
        label: 'Clinic Admin',
        icon: Icons.admin_panel_settings_outlined,
      ));
    }
    if (role == ClinicRole.platformAdmin) {
      items.add((
        route: '/admin',
        label: 'Admin',
        icon: Icons.admin_panel_settings_outlined,
      ));
    }
    items.add((
      route: '/preview',
      label: 'UI Kit',
      icon: Icons.palette_outlined,
    ));
    return items;
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.isWide,
    required this.clinicId,
    required this.role,
    required this.branches,
    required this.selectedBranchId,
    required this.onSelectBranch,
    required this.isDark,
    required this.onToggleDark,
  });

  final bool isWide;
  final String clinicId;
  final ClinicRole role;
  final List<BranchModel> branches;
  final String? selectedBranchId;
  final ValueChanged<String?> onSelectBranch;
  final bool isDark;
  final ValueChanged<bool> onToggleDark;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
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
              'VEAYOS ClinicalOS · $clinicId',
              style: VeayosTypography.headingH4.copyWith(color: c.textPrimary),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (branches.length > 1) ...[
            DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: selectedBranchId,
                isDense: true,
                items: [
                  for (final b in branches)
                    DropdownMenuItem(
                      value: b.id,
                      child: Text(b.name, style: VeayosTypography.bodySmall),
                    ),
                ],
                onChanged: onSelectBranch,
              ),
            ),
            const SizedBox(width: VeayosSpace.s2),
          ] else if (branches.length == 1) ...[
            VeayosChip(
              label: branches.first.name,
              tone: VeayosChipTone.neutral,
            ),
            const SizedBox(width: VeayosSpace.s2),
          ],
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

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    return InkWell(
      onTap: onTap,
      child: Container(
        width: VeayosSize.nav,
        padding: const EdgeInsets.symmetric(vertical: VeayosSpace.s3),
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              color: active ? c.actionAccent : Colors.transparent,
              width: VeayosStroke.aiRule,
            ),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: VeayosSize.iconMd, color: c.textOnBrand),
            const SizedBox(height: VeayosSpace.s1),
            Text(
              label,
              style: VeayosTypography.caption.copyWith(color: c.textOnBrand),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
