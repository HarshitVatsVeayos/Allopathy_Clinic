// File: lib/core/router/app_shell.dart
// Purpose: 76px left nav rail and 64px top bar shell matching consultation HTML & variables.css.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/data/auth_repository.dart';
import '../../features/auth/domain/auth_models.dart';
import '../network/connectivity_provider.dart';
import '../theme/veayos_theme.dart';
import '../theme/veayos_tokens.dart';
import '../theme/veayos_typography.dart';
import '../widgets/veayos_widgets.dart';

/// Holds dark-mode preference across the app shell.
final isDarkModeProvider = StateProvider<bool>((ref) => false);

/// Persistent clinical shell with 76px brand nav rail and 64px top bar.
class AppShell extends ConsumerWidget {
  /// Creates an [AppShell].
  const AppShell({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.veayosColors;
    final session = ref.watch(authControllerProvider).valueOrNull;
    final role = session?.role ?? ClinicRole.receptionist;
    final isDark = ref.watch(isDarkModeProvider);
    final conn = ref.watch(connectivityProvider);
    final location = GoRouterState.of(context).matchedLocation;

    final navItems = _navItemsForRole(role);

    return Scaffold(
      body: Row(
        children: [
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
                for (final item in navItems)
                  _NavButton(
                    icon: item.icon,
                    label: item.label,
                    active: location.startsWith(item.route),
                    onTap: () => context.go(item.route),
                  ),
                const Spacer(),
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
                Container(
                  height: VeayosSize.topbar,
                  padding: const EdgeInsets.symmetric(
                    horizontal: VeayosSpace.s5,
                  ),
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
                      Expanded(
                        child: Text(
                          'VEAYOS Allopathy ClinicalOS · ${session?.clinicId ?? ''}',
                          style: VeayosTypography.headingH4.copyWith(
                            color: c.textPrimary,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      VeayosChip(
                        label: conn == VeayosConnectionState.offline
                            ? 'Offline'
                            : 'Synced',
                        tone: conn == VeayosConnectionState.offline
                            ? VeayosChipTone.warning
                            : VeayosChipTone.success,
                        showDot: true,
                      ),
                      const SizedBox(width: VeayosSpace.s2),
                      VeayosChip(label: role.label, tone: VeayosChipTone.brand),
                      const SizedBox(width: VeayosSpace.s2),
                      Switch(
                        value: isDark,
                        onChanged: (v) =>
                            ref.read(isDarkModeProvider.notifier).state = v,
                      ),
                    ],
                  ),
                ),
                if (conn == VeayosConnectionState.offline)
                  const Padding(
                    padding: EdgeInsets.all(VeayosSpace.s3),
                    child: VeayosConnectionBar(
                      state: VeayosConnectionState.offline,
                    ),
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
    if (role == ClinicRole.receptionist ||
        role == ClinicRole.doctor ||
        role == ClinicRole.nurse) {
      items.add((
        route: '/queue',
        label: 'Queue',
        icon: Icons.format_list_numbered,
      ));
    }
    items.add((
      route: '/patients',
      label: 'Patients',
      icon: Icons.people_outline,
    ));
    if (role == ClinicRole.doctor || role == ClinicRole.nurse) {
      items.add((
        route: '/vitals',
        label: 'Vitals',
        icon: Icons.monitor_heart_outlined,
      ));
    }
    if (role == ClinicRole.admin) {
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
