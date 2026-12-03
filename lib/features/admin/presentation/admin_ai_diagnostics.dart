part of 'admin_member_page.dart';

class _AdminAiDiagnosticCard extends StatelessWidget {
  const _AdminAiDiagnosticCard({required this.row});

  final Map<String, dynamic> row;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final platform = switch (row['platform']) {
      'ios' => 'iOS',
      'ios_simulator' => 'iOS Simulator',
      'android' => 'Android',
      'macos' => 'macOS',
      _ => l10n.admin_unknown,
    };
    final phase = switch (row['phase']) {
      'availability' => l10n.admin_ai_diagnostics_availability,
      'download' => l10n.admin_ai_diagnostics_download,
      'correction' => l10n.admin_ai_diagnostics_correction,
      'save' => l10n.admin_ai_diagnostics_save,
      _ => l10n.admin_unknown,
    };
    final code = row['code'] as String?;
    final status = switch (code) {
      'model_not_ready' => l10n.admin_ai_diagnostics_model_not_ready,
      'simulator_unavailable' =>
        l10n.admin_ai_diagnostics_simulator_unavailable,
      _ => null,
    };
    final sdkCode = row['sdk_code'] as int?;
    final underlyingCode = row['underlying_code'] as int?;
    final osMajor = row['os_major'] as int?;
    final osMinor = row['os_minor'] as int?;
    final appBuild = row['app_build'] as int?;
    final elapsedMs = row['elapsed_ms'] as int?;
    final recordedAt =
        DateTime.tryParse(row['recorded_at'] as String? ?? '')?.toLocal();
    final locale = l10n.localeName;
    final formattedDate = recordedAt == null
        ? l10n.admin_unknown
        : DateFormat.yMd(locale).add_Hms().format(recordedAt);
    final codes = [
      if (sdkCode != null) 'SDK $sdkCode',
      if (underlyingCode != null)
        '${l10n.admin_ai_diagnostics_underlying_code} $underlyingCode',
    ];
    final versions = [
      if (osMajor != null) 'OS $osMajor${osMinor == null ? '' : '.$osMinor'}',
      if (appBuild != null) '${l10n.admin_ai_diagnostics_app_build} $appBuild',
      if (elapsedMs != null)
        '${NumberFormat.decimalPattern(locale).format(elapsedMs)} ms',
    ];

    return _AdminCard(
      child: CommonListItem(
        title: '$platform · $phase',
        icon: Icons.receipt_long_outlined,
        subtitle: [
          if (code != null) [status, code].whereType<String>().join(' · '),
          if (codes.isNotEmpty) codes.join(' · '),
          if (versions.isNotEmpty) versions.join(' · '),
          '${l10n.admin_ai_diagnostics_received_at} $formattedDate',
        ].join('\n'),
        showDivider: false,
      ),
    );
  }
}
