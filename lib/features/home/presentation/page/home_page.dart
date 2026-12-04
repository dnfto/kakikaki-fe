import 'dart:convert';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/app/constants/constants.dart';
import 'package:kakikaki/app/router/router.dart';
import 'package:kakikaki/app/widget/button/common_outlined_button.dart';
import 'package:kakikaki/app/widget/calendar/home_calendar_widget.dart';
import 'package:kakikaki/app/widget/card/diary_card.dart';
import 'package:kakikaki/core/base/base_page_state.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/core/utils/permission_request_handler.dart';
import 'package:kakikaki/core/utils/weekday_utils.dart';
import 'package:kakikaki/features/admin/presentation/admin_member_entry.dart';
import 'package:kakikaki/features/diary/domain/model/diary_length_limit.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/model/diary_write_payload.dart';
import 'package:kakikaki/features/diary/presentation/bloc/processing/diary_processing_bloc.dart';
import 'package:kakikaki/features/diary/presentation/bloc/processing/retained_diary_job.dart';
import 'package:kakikaki/features/diary/presentation/widgets/shared_diary_card.dart';
import 'package:kakikaki/features/home/presentation/widgets/home_drafts.dart';
import 'package:kakikaki/features/points/data/points_repository.dart';
import 'package:kakikaki/features/points/presentation/feedback_points_dialog.dart';
import 'package:kakikaki/l10n/app_localizations.dart';

import '../../../../app/widget/button/common_elevated_button.dart';
import '../bloc/home_bloc.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, this.pointsRepository = const PointsRepository()});

  final PointsRepository pointsRepository;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState
    extends BaseScaffoldPageState<HomePage, HomeBloc, HomeState>
    with WidgetsBindingObserver {
  _HomePageState()
      : super(
            backgroundColor: Palette.gray10,
            horizontalMargin: 0,
            verticalMargin: 0,
            automaticallyImplyLeading: false);

  PointsRepository get _points => widget.pointsRepository;
  StreamSubscription<int>? _walletChanges;
  String? _pointsAccount;
  int? _pointBalance;
  bool _hasUnlimitedPoints = false;
  int _pointsRead = 0;
  int _walletRevision = 0;
  HomeState? _handledProcessingNavigation;

  @override
  Widget build(BuildContext context) => BlocListener<GlobalBloc, GlobalState>(
        bloc: getIt<GlobalBloc>(),
        listenWhen: (previous, current) =>
            _signedInAccount(previous) != _signedInAccount(current),
        listener: (_, state) => _watchPoints(_signedInAccount(state)),
        child: BlocSelector<GlobalBloc, GlobalState, String?>(
          bloc: getIt<GlobalBloc>(),
          selector: (state) => state.user?.name,
          builder: (context, _) => super.build(context),
        ),
      );

  String? _signedInAccount(GlobalState state) =>
      state.isLoggedIn ? state.user?.id : null;

  void _watchPoints(String? userId) {
    if (userId == _pointsAccount) return;
    unawaited(_walletChanges?.cancel());
    _pointsRead++;
    setState(() {
      _pointsAccount = userId;
      _pointBalance = null;
      _hasUnlimitedPoints = false;
    });
    if (userId == null) return;
    _walletChanges = _points.watchBalance(userId).listen((balance) {
      if (!mounted || _pointsAccount != userId) return;
      _walletRevision++;
      setState(() => _pointBalance = balance);
    }, onError: (Object _) {
      // Pull-to-refresh and navigation can still check the current balance.
    });
    unawaited(_refreshPoints());
  }

  Future<void> _refreshPoints() async {
    final userId = _pointsAccount;
    if (userId == null) return;
    final read = ++_pointsRead;
    final walletRevision = _walletRevision;
    try {
      final points = await _points.getBalance(expectedUserId: userId);
      if (!mounted || read != _pointsRead) return;
      setState(() {
        _hasUnlimitedPoints = points.isUnlimited;
        if (_walletRevision == walletRevision) _pointBalance = points.balance;
      });
    } catch (_) {
      // Preserve the last confirmed balance while reconnecting.
    }
  }

  @override
  List<Widget> get rightAppBarActions {
    if (_pointsAccount == null) return const [];
    final balance = _pointBalance;
    final l10n = context.l10n;
    final (displayBalance, balanceLabel) =
        switch ((_hasUnlimitedPoints, balance)) {
      (true, _) => ('∞', l10n.points_unlimited_balance),
      (false, null) => ('–', l10n.points_balance),
      (false, final int value) => (
          NumberFormat.decimalPattern(l10n.localeName).format(value),
          l10n.points_balance_value(value),
        ),
    };
    return [
      Padding(
        padding: EdgeInsetsDirectional.only(end: context.screenWidth * 0.05),
        child: TextButton(
          style: TextButton.styleFrom(foregroundColor: Palette.white),
          onPressed: () async {
            await const PointsRoute().push<void>(context);
            if (mounted) await _refreshPoints();
          },
          child: Text(
            '🪙 $displayBalance',
            style: context.h6_700Style.copyWith(color: Palette.white),
            semanticsLabel: balanceLabel,
          ),
        ),
      ),
    ];
  }

  @override
  bool get centerAppBarTitle => false;

  @override
  String get appBarTitle {
    final globalState = getIt<GlobalBloc>().state;
    final l10n = lookupAppLocalizations(globalState.locale);
    final rawName = globalState.user?.name?.trim();
    final userName = (rawName != null && rawName.isNotEmpty)
        ? rawName
        : l10n.custom_default_nickname;
    return l10n.home_greeting(userName);
  }

  @override
  void handleBlocStateListener(BuildContext context, HomeState state) {
    super.handleBlocStateListener(context, state);
    if (state.processingDiaryId case final diaryId?) {
      if (!identical(bloc.state, state) ||
          identical(_handledProcessingNavigation, state)) {
        return;
      }
      _handledProcessingNavigation = state;
      bloc.add(const HomeEvent.resetSelectedDiaryFeedback());
      if (ModalRoute.of(context)?.isCurrent == false) return;
      DiaryProcessingRoute(diaryId: diaryId).push<bool>(context).then((_) {
        if (context.mounted) bloc.add(const HomeEvent.refreshDiary());
      });
      return;
    }
    if (identical(bloc.state, state)) _handledProcessingNavigation = null;
    if (state.selectedDiaryFeedback != null) {
      bloc.add(const HomeEvent.resetSelectedDiaryFeedback());
      context
          .push<bool>('/diary/feedback?fromHome=false',
              extra: state.selectedDiaryFeedback)
          .then((changed) {
        if (changed == true && context.mounted) {
          bloc.add(const HomeEvent.refreshDiary());
        }
      });
    }

    if (state.failedDiaryToRetry != null) {
      final targetDiary = state.failedDiaryToRetry!;
      bloc.add(const HomeEvent.clearFailedDiary());

      () async {
        final maxLength = DiaryLengthLimit.maximum(
          hasPremiumAccess: getIt<GlobalBloc>().state.isPremium,
        );
        if (DiaryLengthLimit.count(targetDiary.content) > maxLength) {
          await DiaryWriteRoute(
            dateMillis: targetDiary.createdAt.millisecondsSinceEpoch,
            initialContent: targetDiary.content,
            diaryId: targetDiary.id,
          ).push<bool>(context);
          return;
        }
        final feedbackCost = await confirmOnlineFeedbackRetry(context);

        if (feedbackCost != null && context.mounted) {
          final payload = DiaryWritePayload(
            date: targetDiary.createdAt.toLocal(),
            topic: '',
            content: targetDiary.content,
            diaryId: targetDiary.id,
            expectedOnlineFeedbackCost: feedbackCost,
          );

          context
              .push<bool>('/diary/processing',
                  extra: jsonEncode(payload.toJson()))
              .then((_) {
            if (context.mounted) {
              bloc.add(const HomeEvent.refreshDiary());
            }
          });
        }
      }();
    }
  }

  @override
  String? get appBarSubtitle {
    final state = bloc.state;
    final totalCount = state.writtenDates.length;
    int consecutiveDays = 0;
    if (state.writtenDates.isNotEmpty) {
      final todayOnly = DateTime(
          DateTime.now().year, DateTime.now().month, DateTime.now().day);
      if (state.writtenDates.any(
          (date) => DateTime(date.year, date.month, date.day) == todayOnly)) {
        DateTime checkDate = todayOnly;
        while (true) {
          if (state.writtenDates.any((date) =>
              DateTime(date.year, date.month, date.day) == checkDate)) {
            consecutiveDays++;
            checkDate = checkDate.subtract(const Duration(days: 1));
          } else {
            break;
          }
        }
      }
    }
    if (totalCount == 0) return context.l10n.home_first_diary_prompt;
    if (consecutiveDays > 0) {
      return context.l10n
          .home_total_entries_consecutive(totalCount, consecutiveDays);
    }
    return context.l10n.home_total_entries_count(totalCount);
  }

  @override
  bool get enablePullToRefresh => true;

  @override
  Future<void> onRefresh() async {
    bloc.add(const HomeEvent.refreshDiary());
    bloc.add(const HomeEvent.refreshSharedDiaries());
    await _refreshPoints();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _watchPoints(_signedInAccount(getIt<GlobalBloc>().state));
      bloc.add(const HomeEvent.started());
      bloc.add(HomeEvent.loadDiaryForDate(bloc.state.selectedDay, false));
      bloc.add(const HomeEvent.refreshSharedDiaries());
      unawaited(
          PermissionRequestHandler.requestNotificationPermission().whenComplete(
        PermissionRequestHandler.syncNotificationPermission,
      ));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_walletChanges?.cancel());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      getIt<GlobalBloc>().add(const GlobalEvent.checkPremiumStatus());
      bloc.add(const HomeEvent.refreshDiary());
      bloc.add(const HomeEvent.refreshSharedDiaries());
      unawaited(_refreshPoints());
    }
  }

  @override
  Widget buildFloatingActionButton(BuildContext context) =>
      BlocSelector<GlobalBloc, GlobalState, String?>(
        bloc: getIt<GlobalBloc>(),
        selector: _signedInAccount,
        builder: (context, userId) => userId == null
            ? const SizedBox.shrink()
            : AdminMemberEntry(key: ValueKey(userId)),
      );

  @override
  Widget buildPage(BuildContext context, HomeState state) {
    final isWithinWritableWeekWindow =
        _isDateWithinWritableWeekWindow(state.selectedDay);
    final selectedDiary = state.selectedDateDiary;

    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 80),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            decoration: const BoxDecoration(
                color: Palette.white,
                borderRadius:
                    BorderRadius.vertical(bottom: Radius.circular(20))),
            padding: const EdgeInsets.all(16),
            child: HomeCalendarWidget(
              focusedDay: state.selectedDay,
              selectedDay: state.selectedDay,
              today: DateTime.now(),
              writtenDates: state.writtenDates,
              onDaySelected: (date) {
                bloc.add(HomeEvent.dateChanged(date));
                bloc.add(HomeEvent.loadDiaryForDate(date, false));
              },
            ),
          ),
          if (state.isDateSelected) _buildSelectedDateRow(context, state),
          const SizedBox(height: 12),
          if (state.selectedDateDiary == null) ...[
            if (!isWithinWritableWeekWindow)
              _buildDateRangeNotice(context)
            else
              _buildDiaryWriteButton(context),
            const SizedBox(height: 8),
          ],
          if (selectedDiary != null) ...[
            const SizedBox(height: 12),
            _buildDiaryCard(context, selectedDiary),
          ],
          if (RetainedDiaryProcessing.isSupported)
            _buildLocalProcessingStatus(context),
          BlocSelector<GlobalBloc, GlobalState, String?>(
            bloc: getIt<GlobalBloc>(),
            selector: (state) => state.isLoggedIn ? state.user?.id : null,
            builder: (context, userId) => userId == null
                ? const SizedBox.shrink()
                : HomeDrafts(
                    key: ValueKey(userId),
                    userId: userId,
                    onDiarySaved: () =>
                        bloc.add(const HomeEvent.refreshDiary()),
                  ),
          ),
          BlocSelector<GlobalBloc, GlobalState, bool>(
            bloc: getIt<GlobalBloc>(),
            selector: (state) => state.isLoggedIn,
            builder: (context, isLoggedIn) => isLoggedIn
                ? _buildSharedDiaries(context, state)
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedDateRow(BuildContext context, HomeState state) {
    final date = state.selectedDay;
    final l10n = context.l10n;
    final weekday = WeekdayUtils.getFullWeekdayNameSync(date.weekday, l10n);
    final showDeadline = state.selectedDateDiary == null &&
        !_isFutureDate(date) &&
        !getIt<GlobalBloc>().state.isPremium;
    final hours = _remainingHoursForSelectedDate(date);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    l10n.home_selected_date_format(
                        date.month, date.day, weekday),
                    style: context.h6_700Style),
                if (showDeadline)
                  Row(
                    children: [
                      Icon(Icons.access_time,
                          size: 16, color: context.palette.error),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          hours > 1
                              ? l10n.home_hours_remaining_about(hours)
                              : hours > 0
                                  ? l10n.home_deadline_soon
                                  : l10n.home_deadline_passed,
                          style: context.h8_400Style
                              .copyWith(color: context.palette.error),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: () async {
              await const DiaryListRoute().push<void>(context);
              if (context.mounted) {
                bloc.add(const HomeEvent.refreshDiary());
              }
            },
            child: Text(l10n.home_written_diaries),
          ),
        ],
      ),
    );
  }

  Widget _buildSharedDiaries(BuildContext context, HomeState state) {
    final l10n = context.l10n;
    final entries = state.sharedDiaries;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.shared_diary_latest, style: context.h5_700Style),
          const SizedBox(height: 12),
          if (state.sharedDiariesLoadFailed)
            Row(
              children: [
                Expanded(child: Text(l10n.shared_diary_load_failed)),
                TextButton(
                  onPressed: () =>
                      bloc.add(const HomeEvent.refreshSharedDiaries()),
                  child: Text(l10n.action_retry),
                ),
              ],
            )
          else if (entries == null)
            const Center(child: CircularProgressIndicator())
          else if (entries.isEmpty)
            Text(l10n.shared_diary_empty, style: context.h7_400Style)
          else
            for (final diary in entries.take(5))
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: SharedDiaryCard(entry: diary, maxContentLines: 3),
              ),
          if ((entries?.length ?? 0) > 5) ...[
            const SizedBox(height: 8),
            CommonOutlinedButton(
              label: l10n.shared_diary_more,
              onPressed: () async {
                await const SharedDiaryRoute().push<void>(context);
                if (context.mounted) {
                  bloc.add(const HomeEvent.refreshSharedDiaries());
                }
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDiaryWriteButton(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: CommonElevatedButton(
        text: context.l10n.home_diary_write_button,
        backgroundColor: Palette.black,
        enabledTextColor: Colors.white,
        onPressed: () async {
          final userId = _signedInAccount(getIt<GlobalBloc>().state);
          final job = RetainedDiaryProcessing.instance.forUser(userId);
          if (job != null && job.isProcessing) {
            await context.push<bool>('/diary/processing', extra: job);
            return;
          }
          final saved = await DiaryWriteRoute(
            dateMillis: bloc.state.selectedDay.millisecondsSinceEpoch,
          ).push<bool>(context);
          if (saved == true && context.mounted) {
            bloc.add(const HomeEvent.refreshDiary());
          }
        },
        textStyle: context.h5_700Style.copyWith(color: Colors.white),
      ),
    );
  }

  Widget _buildLocalProcessingStatus(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: RetainedDiaryProcessing.instance.current,
      builder: (context, job, _) {
        final userId = _signedInAccount(getIt<GlobalBloc>().state);
        if (job == null ||
            job.owner != userId ||
            !RetainedDiaryProcessing.instance.canOpen(job)) {
          return const SizedBox.shrink();
        }
        return StreamBuilder<DiaryProcessingState>(
          stream: job.bloc.stream,
          initialData: job.bloc.state,
          builder: (context, snapshot) {
            if (snapshot.data?.isDone == true) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: CommonOutlinedButton(
                label: context.l10n.diary_processing_local_status,
                isExpandedWidth: true,
                onPressed: () {
                  if (RetainedDiaryProcessing.instance.canOpen(job)) {
                    context.push<bool>('/diary/processing', extra: job);
                  }
                },
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildDateRangeNotice(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: Palette.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Palette.gray20)),
        child: Center(
            child: Text(context.l10n.home_diary_week_window_notice,
                style: context.h7_400Style.copyWith(color: Palette.gray50),
                textAlign: TextAlign.center)),
      ),
    );
  }

  /// 오늘(로컬) 기준 ±7일(포함) 안에서만 일기 작성 가능
  static const int _writableDayRadius = 7;

  bool _isDateWithinWritableWeekWindow(DateTime date) {
    final today =
        DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
    final dayOnly = DateTime(date.year, date.month, date.day);
    return dayOnly.difference(today).inDays.abs() <= _writableDayRadius;
  }

  bool _isFutureDate(DateTime date) {
    final today =
        DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
    return DateTime(date.year, date.month, date.day).isAfter(today);
  }

  int _remainingHoursForSelectedDate(DateTime selectedDay) {
    final diff = DateTime(selectedDay.year, selectedDay.month, selectedDay.day)
        .add(const Duration(days: 1))
        .difference(DateTime.now());
    return diff.isNegative ? 0 : (diff.inMinutes / 60).round();
  }

  Widget _buildDiaryCard(BuildContext context, DiaryListItem diary) {
    final date = diary.createdAt.toLocal();
    final isProcessing = diary.feedbackStatus == 'pending' ||
        diary.feedbackStatus == 'processing' ||
        (diary.feedbackStatus == null &&
            diary.content.isNotEmpty &&
            (diary.correctedContent ?? '').isEmpty);
    final isFailed = diary.feedbackStatus == 'failed';

    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: DiaryCard(
          diary: diary,
          date: context.l10n
              .diary_list_date_format(date.year, date.month, date.day),
          onTap: () => bloc.add(HomeEvent.diaryClicked(diary: diary)),
          isProcessing: isProcessing,
          isFailed: isFailed,
        ));
  }
}
