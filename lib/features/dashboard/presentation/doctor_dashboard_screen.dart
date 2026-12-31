// File: lib/features/dashboard/presentation/doctor_dashboard_screen.dart
// Purpose: Doctor-only 6-layout Practice Dashboard matching dash-00..06 (single server metrics source, integer paise, light/dark, phone/desktop).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/connectivity_provider.dart';
import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../../core/widgets/veayos_state_view.dart';
import '../../../core/widgets/veayos_widgets.dart';
import '../../admin/data/onboarding_repository.dart';
import '../../admin/domain/onboarding_models.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/auth_models.dart';
import 'dashboard_charts.dart';

/// Opens the friendly radio-list layout picker matching `dash-00` (zero internal IDs displayed).
Future<String?> showDashboardLayoutPicker(
  BuildContext context, {
  required String currentLayout,
}) {
  return showDialog<String>(
    context: context,
    builder: (ctx) {
      final c = ctx.veayosColors;
      return AlertDialog(
        title: Text(
          'Choose Dashboard Layout',
          style: VeayosTypography.headingH3.copyWith(color: c.textPrimary),
        ),
        content: SizedBox(
          width: 380,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final opt in kDashboardLayoutOptions)
                  Container(
                    margin: const EdgeInsets.only(bottom: VeayosSpace.s1),
                    decoration: BoxDecoration(
                      color: opt.id == currentLayout
                          ? c.surfaceBrandSubtle
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(VeayosRadius.md),
                    ),
                    child: RadioListTile<String>(
                      value: opt.id,
                      groupValue: currentLayout,
                      activeColor: c.textAccent,
                      title: Text(
                        opt.title,
                        style: VeayosTypography.bodyDefault.copyWith(
                          color: c.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onChanged: (val) => Navigator.of(ctx).pop(val),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('Cancel', style: TextStyle(color: c.textAccent)),
          ),
        ],
      );
    },
  );
}

/// Doctor-only Dashboard (`/#/dashboard`) supporting 6 remembered layouts and Weekly/Monthly/Quarterly metrics.
class DoctorDashboardScreen extends ConsumerStatefulWidget {
  /// Creates a [DoctorDashboardScreen].
  const DoctorDashboardScreen({super.key});

  @override
  ConsumerState<DoctorDashboardScreen> createState() =>
      _DoctorDashboardScreenState();
}

class _DoctorDashboardScreenState extends ConsumerState<DoctorDashboardScreen> {
  bool _loading = true;
  String? _error;
  DoctorDashboardMetricsModel? _metrics;
  String? _activePeriod;
  String? _activeLayout;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({String? overridePeriod, String? overrideLayout}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = ref.read(onboardingRepositoryProvider);
      var data = await repo.getDoctorDashboardMetrics(
        period: overridePeriod ?? _activePeriod,
      );
      final effectiveLayout = overrideLayout ?? data.dashboardLayout;
      // Quarterly Review layout opens on Quarterly by default when first opening.
      if (!_initialized &&
          overridePeriod == null &&
          effectiveLayout == 'quarterly_review' &&
          data.period != 'Quarterly') {
        data = await repo.getDoctorDashboardMetrics(period: 'Quarterly');
      }
      _initialized = true;
      if (!mounted) return;
      setState(() {
        _metrics = data;
        _activeLayout = overrideLayout ?? data.dashboardLayout;
        _activePeriod = overridePeriod ?? data.period;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _changePeriod(String period) async {
    if (_activePeriod == period) return;
    setState(() => _activePeriod = period);
    try {
      await ref
          .read(onboardingRepositoryProvider)
          .setDoctorDashboardPreferences(dashboardPeriod: period);
    } catch (_) {
      // Metrics reload still reflects selected period
    }
    await _load(overridePeriod: period, overrideLayout: _activeLayout);
  }

  Future<void> _pickLayout() async {
    final cur =
        _activeLayout ?? _metrics?.dashboardLayout ?? 'practice_overview';
    final picked = await showDashboardLayoutPicker(context, currentLayout: cur);
    if (picked == null || picked == cur || !mounted) return;
    final nextPeriod = picked == 'quarterly_review'
        ? 'Quarterly'
        : _activePeriod;
    setState(() {
      _activeLayout = picked;
      _activePeriod = nextPeriod;
    });
    try {
      await ref
          .read(onboardingRepositoryProvider)
          .setDoctorDashboardPreferences(
            dashboardLayout: picked,
            dashboardPeriod: nextPeriod,
          );
      ref.invalidate(doctorOnboardingStateProvider);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
    await _load(overridePeriod: nextPeriod, overrideLayout: picked);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final role = ref.watch(authControllerProvider).valueOrNull?.role;
    if (role != ClinicRole.doctor) {
      return const Padding(
        padding: EdgeInsets.all(VeayosSpace.s6),
        child: VeayosAlertBanner(
          severity: VeayosAlertSeverity.critical,
          title: 'Doctor Dashboard restricted',
          message: 'Only Doctors can access the practice Dashboard.',
        ),
      );
    }

    final conn = ref.watch(connectivityProvider);
    final isOffline = conn == VeayosConnectionState.offline;
    final m = _metrics;
    final layoutId = _activeLayout ?? m?.dashboardLayout ?? 'practice_overview';
    final period = _activePeriod ?? m?.period ?? 'Weekly';
    final friendlyName = friendlyDashboardLayoutTitle(layoutId);
    final isWide = MediaQuery.sizeOf(context).width >= 760;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(VeayosSpace.s5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: VeayosSpace.s3,
            runSpacing: VeayosSpace.s3,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Doctor Dashboard',
                    style: VeayosTypography.headingH2.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    m == null
                        ? friendlyName
                        : '$friendlyName · ${m.clinicName}',
                    style: VeayosTypography.caption.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: VeayosSpace.s2,
                runSpacing: VeayosSpace.s2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final p in const ['Weekly', 'Monthly', 'Quarterly'])
                    VeayosButton(
                      label: period == p ? '✓ $p' : p,
                      size: VeayosButtonSize.sm,
                      variant: period == p
                          ? VeayosButtonVariant.primary
                          : VeayosButtonVariant.secondary,
                      onPressed: isOffline ? null : () => _changePeriod(p),
                    ),
                  VeayosButton(
                    label: 'Layout',
                    icon: Icons.grid_view_outlined,
                    size: VeayosButtonSize.sm,
                    variant: VeayosButtonVariant.secondary,
                    onPressed: isOffline ? null : _pickLayout,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: VeayosSpace.s4),
          VeayosStateView(
            isLoading: _loading && m == null,
            isEmpty: m == null && !_loading,
            connectionState: conn,
            errorMessage: _error,
            emptyTitle: 'No dashboard metrics yet',
            emptyMessage: 'Retry to load clinic practice metrics.',
            onRetry: () => _load(),
            child: m == null
                ? const SizedBox.shrink()
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _KpiCardsRow(
                        metrics: m,
                        layoutId: layoutId,
                        period: period,
                        isWide: isWide,
                      ),
                      const SizedBox(height: VeayosSpace.s4),
                      ..._buildLayoutBody(context, m, layoutId, period, isWide),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildLayoutBody(
    BuildContext context,
    DoctorDashboardMetricsModel m,
    String layoutId,
    String period,
    bool isWide,
  ) {
    final c = context.veayosColors;
    switch (layoutId) {
      case 'front_desk_handoff':
        final waiting = m.todayQueue
            .where((q) => q.status == 'Waiting')
            .toList();
        final inConsult = m.todayQueue
            .where((q) => q.status == 'InConsult')
            .toList();
        final done = m.todayQueue.where((q) => q.status == 'Done').toList();
        final cols = [
          _HandoffColumnCard(
            title: 'Waiting (${waiting.length})',
            items: waiting,
          ),
          _HandoffColumnCard(
            title: 'In consultation (${inConsult.length})',
            items: inConsult,
            onOpenConsult: (pid) =>
                GoRouter.maybeOf(context)?.go('/consult/$pid'),
          ),
          _HandoffColumnCard(title: 'Done (${done.length})', items: done),
        ];
        return [
          if (isWide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (int i = 0; i < cols.length; i++) ...[
                  Expanded(child: cols[i]),
                  if (i < cols.length - 1)
                    const SizedBox(width: VeayosSpace.s3),
                ],
              ],
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final col in cols) ...[
                  col,
                  const SizedBox(height: VeayosSpace.s2),
                ],
              ],
            ),
          const SizedBox(height: VeayosSpace.s4),
          VisitsTrendChart(
            title: 'Patient visits ($period)',
            buckets: m.buckets,
          ),
          const SizedBox(height: VeayosSpace.s3),
          Text(
            'Queue ownership: ${m.queueOwnershipMode == 'DoctorLed' ? 'Doctor-led' : 'Reception-led'} · ${m.clinicName}',
            style: VeayosTypography.caption.copyWith(color: c.textSecondary),
          ),
        ];

      case 'consult_focus':
        final activeConsults = m.todayQueue
            .where((q) => q.status == 'InConsult')
            .toList();
        return [
          VeayosSectionCard(
            title: 'In consultation',
            child: activeConsults.isEmpty
                ? Text(
                    'No patient currently in consultation.',
                    style: VeayosTypography.bodySmall.copyWith(
                      color: c.textSecondary,
                    ),
                  )
                : Column(
                    children: [
                      for (final q in activeConsults)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            '${q.tokenNumber} · ${q.patientName}',
                            style: VeayosTypography.bodyDefault.copyWith(
                              color: c.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            q.patientUhid.isEmpty ? 'Today IST' : q.patientUhid,
                            style: VeayosTypography.caption.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                          trailing: VeayosButton(
                            label: 'Open Consult',
                            size: VeayosButtonSize.sm,
                            onPressed: () => GoRouter.maybeOf(
                              context,
                            )?.go('/consult/${q.patientId}'),
                          ),
                        ),
                    ],
                  ),
          ),
          const SizedBox(height: VeayosSpace.s4),
          VisitsTrendChart(
            title: 'Patient visits ($period)',
            buckets: m.buckets,
          ),
        ];

      case 'collections_desk':
        return [
          CollectionsBarChart(
            title: 'Net collections ($period)',
            buckets: m.buckets,
          ),
          const SizedBox(height: VeayosSpace.s4),
          VeayosSectionCard(
            title: 'Latest receipts',
            child: m.latestReceipts.isEmpty
                ? Text(
                    'No receipts or refunds recorded yet.',
                    style: VeayosTypography.bodySmall.copyWith(
                      color: c.textSecondary,
                    ),
                  )
                : Column(
                    children: [
                      for (final r in m.latestReceipts)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            '${r.receiptNumber} · ${r.patientName}',
                            style: VeayosTypography.bodySmall.copyWith(
                              color: c.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            '${r.mode} · ${r.isRefund ? 'Refund' : 'Paid'}',
                            style: VeayosTypography.caption.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                          trailing: Text(
                            formatNetRupees(r.signedAmountPaise),
                            style: VeayosTypography.dataDefault.copyWith(
                              color: r.isRefund
                                  ? c.textCritical
                                  : c.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ];

      case 'quarterly_review':
        return [
          CollectionsBarChart(
            title: 'Collections by period',
            buckets: m.buckets,
          ),
          const SizedBox(height: VeayosSpace.s4),
          VisitsTrendChart(title: 'Visits trend', buckets: m.buckets),
        ];

      case 'compact_day_list':
        return [
          _TodayQueueCard(
            title: "Today's queue",
            emptyText: 'No patients queued today.',
            queue: m.todayQueue,
            onTapQueue: () => GoRouter.maybeOf(context)?.go('/queue'),
          ),
        ];

      case 'practice_overview':
      default:
        return [
          VisitsTrendChart(
            title: 'Patient visits ($period)',
            buckets: m.buckets,
          ),
          const SizedBox(height: VeayosSpace.s4),
          _TodayQueueCard(
            title: "Today's queue (${m.todayQueue.length})",
            emptyText: 'No patients in queue today.',
            queue: m.todayQueue,
            onTapQueue: () => GoRouter.maybeOf(context)?.go('/queue'),
          ),
        ];
    }
  }
}

class _KpiCardsRow extends StatelessWidget {
  const _KpiCardsRow({
    required this.metrics,
    required this.layoutId,
    required this.period,
    required this.isWide,
  });

  final DoctorDashboardMetricsModel metrics;
  final String layoutId;
  final String period;
  final bool isWide;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final isCompactLeftBar = layoutId == 'compact_day_list';
    final highlightToday = layoutId == 'consult_focus';
    final highlightRevenue = layoutId == 'collections_desk';

    final cards = [
      _KpiCard(
        title: "Today's patients",
        value: '${metrics.todayDistinctPatients}',
        subtitle: 'Distinct IST (${metrics.todayIst})',
        valueColor: c.actionPrimary,
        highlighted: highlightToday,
        highlightColor: c.borderFocus,
        leftBarColor: isCompactLeftBar ? c.actionPrimary : null,
      ),
      _KpiCard(
        title: 'Total patients',
        value: '${metrics.totalPatients}',
        subtitle: metrics.clinicName,
        valueColor: c.textAccent,
        leftBarColor: isCompactLeftBar ? c.textAccent : null,
      ),
      _KpiCard(
        title: 'Total revenue',
        value: formatNetRupees(metrics.netRevenuePaise),
        subtitle: 'Net ($period)',
        valueColor: metrics.netRevenuePaise < 0
            ? c.textCritical
            : c.textSuccess,
        highlighted: highlightRevenue,
        highlightColor: c.textSuccess,
        leftBarColor: isCompactLeftBar ? c.textSuccess : null,
      ),
    ];

    if (isWide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (int i = 0; i < cards.length; i++) ...[
            Expanded(child: cards[i]),
            if (i < cards.length - 1) const SizedBox(width: VeayosSpace.s3),
          ],
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final card in cards) ...[
          card,
          const SizedBox(height: VeayosSpace.s2),
        ],
      ],
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.valueColor,
    this.highlighted = false,
    this.highlightColor,
    this.leftBarColor,
  });

  final String title;
  final String value;
  final String subtitle;
  final Color valueColor;
  final bool highlighted;
  final Color? highlightColor;
  final Color? leftBarColor;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    return Container(
      decoration: BoxDecoration(
        color: c.surfaceDefault,
        borderRadius: BorderRadius.circular(VeayosRadius.lg),
        border: Border.all(
          color: highlighted
              ? (highlightColor ?? c.borderFocus)
              : c.borderDefault,
          width: highlighted ? VeayosStroke.focus : VeayosStroke.hairline,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(VeayosRadius.lg),
        child: Container(
          decoration: leftBarColor == null
              ? null
              : BoxDecoration(
                  border: Border(
                    left: BorderSide(color: leftBarColor!, width: 4),
                  ),
                ),
          padding: const EdgeInsets.all(VeayosSpace.s4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: VeayosTypography.caption.copyWith(
                  color: c.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: VeayosSpace.s1),
              Text(
                value,
                style: VeayosTypography.headingH2.copyWith(color: valueColor),
              ),
              const SizedBox(height: VeayosSpace.s1),
              Text(
                subtitle,
                style: VeayosTypography.caption.copyWith(
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HandoffColumnCard extends StatelessWidget {
  const _HandoffColumnCard({
    required this.title,
    required this.items,
    this.onOpenConsult,
  });

  final String title;
  final List<DashboardQueueRowModel> items;
  final ValueChanged<String>? onOpenConsult;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    return Container(
      padding: const EdgeInsets.all(VeayosSpace.s4),
      decoration: BoxDecoration(
        color: c.surfaceDefault,
        borderRadius: BorderRadius.circular(VeayosRadius.lg),
        border: Border.all(color: c.borderDefault),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: VeayosTypography.bodySmall.copyWith(
              color: c.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: VeayosSpace.s2),
          if (items.isEmpty)
            Text(
              'None',
              style: VeayosTypography.caption.copyWith(color: c.textSecondary),
            )
          else
            for (final q in items)
              Padding(
                padding: const EdgeInsets.only(bottom: VeayosSpace.s1),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${q.tokenNumber} · ${q.patientName}',
                        style: VeayosTypography.caption.copyWith(
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    if (onOpenConsult != null)
                      TextButton(
                        onPressed: () => onOpenConsult!(q.patientId),
                        child: const Text('Open'),
                      ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class _TodayQueueCard extends StatelessWidget {
  const _TodayQueueCard({
    required this.title,
    required this.emptyText,
    required this.queue,
    required this.onTapQueue,
  });

  final String title;
  final String emptyText;
  final List<DashboardQueueRowModel> queue;
  final VoidCallback onTapQueue;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    return Container(
      padding: const EdgeInsets.all(VeayosSpace.s4),
      decoration: BoxDecoration(
        color: c.surfaceDefault,
        borderRadius: BorderRadius.circular(VeayosRadius.lg),
        border: Border.all(color: c.borderDefault),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: VeayosTypography.headingH4.copyWith(
                    color: c.textPrimary,
                  ),
                ),
              ),
              TextButton(
                onPressed: onTapQueue,
                child: const Text('Open Queue'),
              ),
            ],
          ),
          const SizedBox(height: VeayosSpace.s2),
          if (queue.isEmpty)
            Text(
              emptyText,
              style: VeayosTypography.bodySmall.copyWith(
                color: c.textSecondary,
              ),
            )
          else
            for (final q in queue)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '${q.tokenNumber} · ${q.patientName}',
                  style: VeayosTypography.bodySmall.copyWith(
                    color: c.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  '${q.patientUhid} · ${q.status}',
                  style: VeayosTypography.caption.copyWith(
                    color: c.textSecondary,
                  ),
                ),
                trailing: VeayosChip(
                  label: q.status,
                  tone: q.status == 'InConsult'
                      ? VeayosChipTone.accent
                      : q.status == 'Done'
                      ? VeayosChipTone.success
                      : VeayosChipTone.neutral,
                ),
              ),
        ],
      ),
    );
  }
}
