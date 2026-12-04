import 'package:flutter/material.dart';
import 'package:kakikaki/app/widget/button/common_elevated_button.dart';
import 'package:kakikaki/app/widget/button/common_outlined_button.dart';
import 'package:kakikaki/app/widget/dialogue/common_dialogue.dart';
import 'package:kakikaki/app/widget/view/common_appbar.dart';
import 'package:kakikaki/app/widget/view/common_divider.dart';
import 'package:kakikaki/app/widget/view/common_scaffold.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/features/points/data/points_repository.dart';
import 'package:kakikaki/features/points/domain/points_summary.dart';
import 'package:kakikaki/features/points/presentation/widget/points_history_receipt.dart';

class PointsPage extends StatefulWidget {
  const PointsPage({super.key, this.loadSummary, this.loadHistory});

  final Future<PointsSummary> Function()? loadSummary;
  final Future<List<PointEntry>> Function(int offset)? loadHistory;

  @override
  State<PointsPage> createState() => _PointsPageState();
}

class _PointsPageState extends State<PointsPage> {
  late Future<PointsSummary> _summary;
  final _olderEntries = <PointEntry>[];
  var _loadingMore = false;
  var _historyLoadFailed = false;
  var _hasLastPage = false;

  @override
  void initState() {
    super.initState();
    _summary = _fetchSummary();
  }

  Future<PointsSummary> _fetchSummary() =>
      Future.sync(widget.loadSummary ?? const PointsRepository().getSummary);

  Future<void> _refresh() async {
    final request = _fetchSummary();
    setState(() {
      _summary = request;
      _olderEntries.clear();
      _loadingMore = false;
      _historyLoadFailed = false;
      _hasLastPage = false;
    });
    try {
      await request;
    } catch (_) {
      // The page renders the error through its FutureBuilder.
    }
  }

  Future<void> _loadMore(PointsSummary summary) async {
    final request = _summary;
    final offset = summary.entries.length + _olderEntries.length;
    setState(() {
      _loadingMore = true;
      _historyLoadFailed = false;
    });
    try {
      final entries = await (widget.loadHistory?.call(offset) ??
          const PointsRepository().listHistory(
            offset: offset,
            expectedUserId: summary.userId,
          ));
      if (!mounted || request != _summary) return;
      setState(() {
        _loadingMore = false;
        _olderEntries.addAll(entries);
        _hasLastPage = entries.length < PointsRepository.historyPageSize;
      });
    } catch (_) {
      if (!mounted || request != _summary) return;
      setState(() {
        _loadingMore = false;
        _historyLoadFailed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return CommonScaffold(
      appBar: DefaultCommonAppbar(title: l10n.points_title),
      backgroundColor: context.palette.surfaceContainer,
      body: SafeArea(
        child: FutureBuilder<PointsSummary>(
          future: _summary,
          builder: (context, snapshot) => Stack(
            fit: StackFit.expand,
            children: [
              _buildSummary(snapshot),
              if (snapshot.data?.isUnlimited != true)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 16,
                  child: CommonElevatedButton(
                    text: l10n.points_charge,
                    height: 48,
                    enabledTextColor: context.palette.surface,
                    onPressed: () => CommonDialogue.showOneChoiceDialogue(
                      context: context,
                      title: l10n.points_charge,
                      content: l10n.points_charge_pending,
                      onElevatedButtonPressed: () {},
                    ),
                  ),
                ),
              const Positioned(
                  top: 0, left: 0, right: 0, child: CommonDivider()),
              const Positioned(
                  bottom: 0, left: 0, right: 0, child: CommonDivider()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSummary(AsyncSnapshot<PointsSummary> snapshot) {
    final summary = snapshot.data;
    if (summary != null) {
      return _buildHistory(
        summary,
        refreshing: snapshot.connectionState == ConnectionState.waiting,
      );
    }
    if (!snapshot.hasError) {
      return const Center(child: CircularProgressIndicator());
    }
    final l10n = context.l10n;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10n.points_load_failed),
            const SizedBox(height: 12),
            CommonOutlinedButton(
              label: l10n.action_retry,
              onPressed: _refresh,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistory(PointsSummary summary, {required bool refreshing}) {
    final l10n = context.l10n;
    final uniqueEntries = {
      for (final entry in summary.entries) entry.id: entry,
      for (final entry in _olderEntries) entry.id: entry,
    };
    final hasMore = !_hasLastPage &&
        summary.entries.length >= PointsRepository.historyPageSize;

    return RefreshIndicator(
      onRefresh: _refresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            sliver: SliverToBoxAdapter(
              child: _BalanceCard(points: summary),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            sliver: SliverToBoxAdapter(
              child: Text(l10n.points_history, style: context.h5_700Style),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver:
                PointsHistoryReceipt(entries: uniqueEntries.values.toList()),
          ),
          if (hasMore)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              sliver: SliverToBoxAdapter(
                child: CommonOutlinedButton(
                  label: _historyLoadFailed
                      ? l10n.action_retry
                      : l10n.points_history_more,
                  isLoading: _loadingMore,
                  onPressed: refreshing || _loadingMore
                      ? null
                      : () => _loadMore(summary),
                ),
              ),
            ),
          SliverToBoxAdapter(
            child: SizedBox(height: summary.isUnlimited ? 24 : 96),
          ),
        ],
      ),
    );
  }
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({required this.points});

  final PointBalance points;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.palette.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.points_balance, style: context.h6_600Style),
            const SizedBox(height: 8),
            Row(
              children: [
                ExcludeSemantics(child: Text('🪙', style: context.h3_700Style)),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    points.isUnlimited
                        ? '∞'
                        : l10n.points_balance_value(points.balance),
                    semanticsLabel: points.isUnlimited
                        ? l10n.points_unlimited_balance
                        : null,
                    style: context.h3_700Style,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
