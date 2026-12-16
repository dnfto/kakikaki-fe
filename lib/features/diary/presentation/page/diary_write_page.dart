import 'dart:async';
import 'dart:convert';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:kakikaki/app/service/analytics_service.dart';
import 'package:kakikaki/features/diary/presentation/widgets/diary_dictation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/app/constants/constants.dart';
import 'package:kakikaki/app/router/router.dart';
import 'package:kakikaki/app/widget/widget.dart';
import 'package:kakikaki/core/base/base_page_state.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/core/utils/formatter_utils.dart';
import 'package:kakikaki/core/utils/request_id.dart';
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/core/utils/weekday_utils.dart';
import 'package:kakikaki/features/diary/data/source/diary_draft_store.dart';
import 'package:kakikaki/features/diary/data/source/local_diary_ai.dart';
import 'package:kakikaki/features/diary/domain/model/diary_draft.dart';
import 'package:kakikaki/features/diary/domain/model/diary_length_limit.dart';
import 'package:kakikaki/features/diary/domain/model/diary_write_payload.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_repository.dart';
import 'package:kakikaki/features/diary/presentation/bloc/processing/retained_diary_job.dart';
import 'package:kakikaki/features/diary/presentation/bloc/write/diary_write_bloc.dart';
import 'package:kakikaki/features/diary/presentation/widgets/diary_vocabulary_peek_sheet.dart';
import 'package:kakikaki/features/points/data/points_repository.dart';
import 'package:kakikaki/features/points/domain/points_summary.dart';
import 'package:kakikaki/features/points/presentation/feedback_points_dialog.dart';

class DiaryWritePage extends StatefulWidget {
  const DiaryWritePage({
    super.key,
    required this.initialDate,
    required this.initialTopic,
    this.initialTopicKo = '',
    this.initialContent = '',
    this.diaryId,
    this.draftId,
  });

  final DateTime initialDate;
  final String initialTopic;
  final String initialTopicKo;
  final String initialContent;
  final String? diaryId;
  final String? draftId;

  @override
  State<DiaryWritePage> createState() => _DiaryWritePageState();
}

class _DiaryWritePageState extends BaseScaffoldPageState<DiaryWritePage,
    DiaryWriteBloc, DiaryWriteState> with WidgetsBindingObserver {
  _DiaryWritePageState()
      : super(
          horizontalMargin: 0,
          verticalMargin: 0,
          isBottomNavigationBar: false,
          backgroundColor: Palette.gray10,
          confirmDiscardOnBack: true,
        );
  late final TextEditingController _controller;
  late final String? _draftOwner;
  final _speech = SpeechToText();
  bool _dictating = false;
  bool _speechStarting = false;
  bool _receivedSpeech = false;
  bool _submittedDiary = false;
  bool _feedbackRequested = false;
  bool _savedDiaryDraft = false;
  final _editorCompact = AnalyticsService.compactEditor;
  final _openedAt = Stopwatch()..start();
  bool _savingDraft = false;
  bool _restoringDraft = true;
  bool _isRequestingFeedback = false;
  bool _isTopicExpanded = true;
  late StreamSubscription _globalBlocSubscription;
  final _localAi = LocalDiaryAi();
  bool _useLocalAi = true;
  bool get _isEditing => widget.diaryId != null;
  late bool _feedbackEnabled = !_isEditing;
  DiaryWritePayload? _plainSavePayload;
  String? _plainSaveRequestId;
  bool _isPreparingLocalAi = false;
  LocalDiaryAiAvailability? _localAvailability;
  late bool? _isShared = widget.diaryId == null ? false : null;
  bool _sharingLoadFailed = false;
  bool _sharingChanged = false;
  PointBalance? _onlinePoints;
  Future<PointBalance?>? _pointsRequest;
  bool _didShowPointsWarning = false;
  bool _showingPointsGuide = false;

  @override
  bool get isSavingChanges => _savingDraft || _isRequestingFeedback;

  String? get _activeDraftOwner {
    final client = SupabaseUtils.getClientOrNull();
    return client == null
        ? getIt<GlobalBloc>().state.user?.id
        : client.auth.currentUser?.id;
  }

  String get _draftId =>
      widget.draftId ??
      DiaryDraftStore.idFor(widget.initialDate, widget.diaryId);

  @override
  void initState() {
    super.initState();
    unawaited(AnalyticsService.event('diary_write_started', {
      'editor_variant': _editorCompact ? 'compact' : 'control',
      'mode': widget.diaryId == null ? 'new' : 'edit',
    }));
    _draftOwner = _activeDraftOwner;
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_restoreDraft());
      unawaited(_warnIfPointsAreInsufficient());
    });
    _controller = TextEditingController(text: widget.initialContent);
    bloc.setInitialTopic(widget.initialTopic, widget.initialTopicKo);
    if (widget.diaryId case final diaryId?) {
      unawaited(_loadSharingStatus(diaryId));
    }

    // GlobalBloc을 구독해서 프리미엄 상태가 바뀌면 화면(글자수) 즉시 새로고침
    _globalBlocSubscription = getIt<GlobalBloc>().stream.listen((globalState) {
      safeSetState(() {});
    });

    getIt<GlobalBloc>().add(const GlobalEvent.checkPremiumStatus());
  }

  Future<void> _restoreDraft() async {
    var hasTopic = widget.initialTopic.isNotEmpty;
    try {
      final owner = _draftOwner;
      if (owner == null) return;
      final draft = await DiaryDraftStore.instance.read(owner, _draftId);
      if (!mounted || owner != _activeDraftOwner) return;
      if (draft == null || draft.diaryId != widget.diaryId) {
        if (widget.draftId != null) {
          _showDraftMessage(context.l10n.diary_draft_load_failed);
        }
        return;
      }
      _controller.text = draft.content;
      if (draft.topic.isNotEmpty) {
        bloc.setInitialTopic(draft.topic, draft.topicKo);
        hasTopic = true;
      }
      safeSetState(() {
        _useLocalAi = draft.useLocalAi;
        _feedbackEnabled = draft.feedbackEnabled ?? (widget.diaryId == null);
        if (draft.shareChoice case final share?) {
          _isShared = share;
          _sharingChanged = true;
        }
      });
    } catch (_) {
      if (mounted) _showDraftMessage(context.l10n.diary_draft_load_failed);
    } finally {
      if (mounted) {
        safeSetState(() => _restoringDraft = false);
        if (!_isEditing && !hasTopic) bloc.changeTopic();
        unawaited(_prepareLocalAi());
        unawaited(_warnIfPointsAreInsufficient());
      }
    }
  }

  Future<void> _saveDraft() async {
    final owner = _draftOwner;
    final text = _controller.text;
    if (_savingDraft ||
        _restoringDraft ||
        _isRequestingFeedback ||
        owner == null ||
        owner != _activeDraftOwner ||
        text.trim().isEmpty) {
      return;
    }
    safeSetState(() => _savingDraft = true);
    try {
      await DiaryDraftStore.instance.save(owner, _draftFor(text));
    } catch (_) {
      if (mounted && owner == _activeDraftOwner) {
        _showDraftMessage(context.l10n.diary_draft_save_failed);
      }
      return;
    } finally {
      safeSetState(() => _savingDraft = false);
    }
    if (!mounted || owner != _activeDraftOwner) return;
    _savedDiaryDraft = true;
    unawaited(AnalyticsService.event('diary_draft_saved'));
    _showDraftMessage(context.l10n.diary_draft_saved);
    const HomeRoute().go(context);
  }

  DiaryDraft _draftFor(String text) => DiaryDraft(
        id: _draftId,
        date: widget.initialDate,
        diaryId: widget.diaryId,
        content: text,
        topic: bloc.state.topic.isNotEmpty
            ? bloc.state.topic
            : widget.initialTopic,
        topicKo: bloc.state.topicKo.isNotEmpty
            ? bloc.state.topicKo
            : widget.initialTopicKo,
        useLocalAi: _useLocalAi,
        feedbackEnabled: _feedbackEnabled,
        shareChoice: _sharingChanged ? _isShared : null,
        savedAt: DateTime.now(),
      );

  void _showDraftMessage(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _globalBlocSubscription.cancel();
    _speech.errorListener = null;
    _speech.statusListener = null;
    unawaited(_speech.cancel().catchError((Object _) {}));
    if (!_submittedDiary && !_savedDiaryDraft && !_feedbackRequested) {
      unawaited(AnalyticsService.event('diary_write_exited', {
        'has_content': _controller.text.trim().isNotEmpty ? 1 : 0,
        'duration_seconds': _openedAt.elapsed.inSeconds,
      }));
    }
    _controller.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      if ((state == AppLifecycleState.paused ||
              state == AppLifecycleState.detached) &&
          (_dictating || _speechStarting)) {
        unawaited(_cancelDictation());
      }
      return;
    }
    if (_useLocalAi) unawaited(_prepareLocalAi());
    unawaited(_warnIfPointsAreInsufficient());
  }

  bool get _hasInsufficientPoints =>
      _onlinePoints?.canRequestOnlineFeedback == false;

  Future<PointBalance?> _refreshPoints() => _pointsRequest ??= _readPoints();

  Future<PointBalance?> _readPoints() async {
    try {
      final points = await const PointsRepository()
          .getBalance(expectedUserId: _draftOwner);
      if (mounted && _activeDraftOwner == _draftOwner) {
        safeSetState(() => _onlinePoints = points);
      }
      return points;
    } catch (_) {
      return null;
    } finally {
      _pointsRequest = null;
    }
  }

  Future<void> _warnIfPointsAreInsufficient() async {
    if (!_feedbackEnabled || _restoringDraft) return;
    if ((await _refreshPoints())?.canRequestOnlineFeedback != false ||
        !mounted ||
        !_feedbackEnabled ||
        !_hasInsufficientPoints ||
        _didShowPointsWarning ||
        _isRequestingFeedback ||
        _showingPointsGuide ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    _didShowPointsWarning = true;
    final l10n = context.l10n;
    await CommonDialogue.showOneChoiceDialogue(
      context: context,
      title: l10n.diary_points_insufficient_title,
      content: l10n.diary_points_offline_available,
      onElevatedButtonPressed: () {},
    );
  }

  Future<void> _showPointsGuide() async {
    if (_showingPointsGuide) return;
    _showingPointsGuide = true;
    FocusScope.of(context).unfocus();
    try {
      await showFeedbackPointsGuide(context);
      if (mounted) await _refreshPoints();
    } finally {
      _showingPointsGuide = false;
    }
  }

  @override
  String get appBarTitle => context.l10n.diary_write_appbar_date(
        widget.initialDate.month,
        widget.initialDate.day,
        WeekdayUtils.getFullWeekdayNameSync(
            widget.initialDate.weekday, context.l10n),
      );

  int get _maximumLength => DiaryLengthLimit.maximum(
        hasPremiumAccess: getIt<GlobalBloc>().state.isPremium,
      );

  @override
  Widget buildPage(BuildContext context, DiaryWriteState state) {
    final maxLength = _maximumLength;

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_isEditing)
                  _buildDiaryOptions(context)
                else
                  _buildTopicCard(context),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
                  decoration: BoxDecoration(
                    color: context.palette.onSurface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      CommonTextFormField(
                        inputFormatters: [
                          const NoLeadingWhitespaceFormatter(),
                          TextInputFormatter.withFunction((oldValue, newValue) {
                            final newLength =
                                DiaryLengthLimit.count(newValue.text);
                            final oldLength =
                                DiaryLengthLimit.count(oldValue.text);
                            // Count composing input too. Keep older oversized
                            // drafts intact while allowing the user to shorten them.
                            if (newLength <= maxLength ||
                                newLength < oldLength ||
                                newValue.text == oldValue.text) {
                              return newValue;
                            }
                            return oldValue;
                          }),
                        ],
                        controller: _controller,
                        readOnly: _isRequestingFeedback ||
                            _restoringDraft ||
                            _dictating ||
                            _speechStarting,
                        keyboardType: TextInputType.multiline,
                        textInputAction: TextInputAction.newline,
                        maxLength: maxLength,
                        maxLengthEnforcement: MaxLengthEnforcement.none,
                        minLines: _editorCompact ? 3 : 5,
                        maxLines: null,
                        textAlignVertical: TextAlignVertical.top,
                        hintText: context.l10n.diary_write_hint,
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none),
                        fillColor: context.palette.surface,
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: _peekButton(
                                    icon: Icons.menu_book_rounded,
                                    label: context
                                        .l10n.diary_write_vocabulary_peek,
                                    source: DiaryPeekSource.bookmarks,
                                  ),
                                ),
                                _peekButton(
                                  icon: Icons.translate_rounded,
                                  label: context.l10n.dictionary_title,
                                  source: DiaryPeekSource.dictionary,
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: _dictating
                                ? context.l10n.diary_dictation_stop
                                : context.l10n.diary_dictation_start,
                            icon: Icon(
                                _dictating
                                    ? Icons.stop_circle
                                    : Icons.mic_none_rounded,
                                color: _dictating
                                    ? Colors.redAccent
                                    : context.palette.surface),
                            onPressed: _restoringDraft ||
                                    _isRequestingFeedback ||
                                    _savingDraft ||
                                    _speechStarting
                                ? null
                                : _toggleDictation,
                          ),
                          ValueListenableBuilder<TextEditingValue>(
                            valueListenable: _controller,
                            builder: (context, value, _) => Text(
                              '${DiaryLengthLimit.count(value.text)}/$maxLength',
                              style: context.h7_400Style
                                  .copyWith(color: context.palette.surface),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (!_isEditing) _buildDiaryOptions(context),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: _buildActions(maxLength),
        ),
      ],
    );
  }

  Widget _buildActions(int maxLength) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _controller,
      builder: (context, value, child) {
        final l10n = context.l10n;
        final length = DiaryLengthLimit.count(value.text.trim());
        final busy = _isRequestingFeedback ||
            _restoringDraft ||
            _savingDraft ||
            _dictating ||
            _speechStarting;
        final onlineLimited =
            _feedbackEnabled && !_useLocalAi && _hasInsufficientPoints;
        final displayedCost =
            _useLocalAi ? null : _onlinePoints?.onlineFeedbackCost;
        final canSubmit = !busy &&
            !onlineLimited &&
            length >= (_feedbackEnabled ? 10 : 1) &&
            length <= maxLength &&
            value.composing.isCollapsed &&
            (!_feedbackEnabled
                ? _isShared != null
                : _useLocalAi
                    ? _localAvailability == LocalDiaryAiAvailability.available
                    : _isShared != null);
        final canSave = !busy && length > 0 && _draftOwner != null;
        final overLimit = length > maxLength;

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              overLimit
                  ? l10n.diary_length_limit(maxLength)
                  : _feedbackEnabled
                      ? l10n.diary_write_feedback_min_length
                      : l10n.diary_feedback_off_hint,
              style: context.h8_400Style
                  .copyWith(color: overLimit ? Palette.red50 : Palette.gray50),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: CommonOutlinedButton(
                    label: l10n.diary_draft_save,
                    isLoading: _savingDraft,
                    onPressed: canSave ? _saveDraft : null,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: CommonElevatedButton(
                    text: !_feedbackEnabled
                        ? l10n.diary_save_without_feedback
                        : _useLocalAi
                            ? l10n.diary_ai_local_review
                            : feedbackButtonLabel(
                                context,
                                l10n.diary_write_feedback_request,
                                displayedCost,
                              ),
                    isLoading: _isRequestingFeedback && !_feedbackEnabled,
                    backgroundColor: canSubmit ? Palette.black : Palette.gray20,
                    pressedBackgroundColor:
                        onlineLimited ? Palette.gray20 : null,
                    enabledTextColor: Palette.white,
                    isEnabled: canSubmit || onlineLimited && !busy,
                    onPressed: () => _feedbackEnabled
                        ? _onRequestFeedback(displayedCost)
                        : _saveWithoutFeedback(),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildDiaryOptions(BuildContext context) {
    final l10n = context.l10n;
    final status = _localAvailability;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          title: Text(
            _isEditing
                ? l10n.diary_edit_without_feedback
                : l10n.diary_feedback_enabled,
            style: context.h6_600Style,
          ),
          subtitle: Text(_feedbackEnabled
              ? l10n.diary_feedback_on_hint
              : l10n.diary_feedback_off_hint),
          contentPadding: EdgeInsets.zero,
          activeThumbColor: context.palette.primary,
          value: _isEditing ? !_feedbackEnabled : _feedbackEnabled,
          onChanged: isSavingChanges || _restoringDraft
              ? null
              : (enabled) {
                  setState(
                      () => _feedbackEnabled = _isEditing ? !enabled : enabled);
                  if (_feedbackEnabled) {
                    unawaited(_prepareLocalAi());
                    unawaited(_warnIfPointsAreInsufficient());
                  }
                },
        ),
        if (_feedbackEnabled)
          SwitchListTile(
            title: Row(
              children: [
                Flexible(
                  child:
                      Text(l10n.diary_ai_offline, style: context.h6_600Style),
                ),
                const SizedBox(width: 6),
                CommonTooltip(message: l10n.diary_ai_offline_tooltip),
              ],
            ),
            contentPadding: EdgeInsets.zero,
            activeThumbColor: context.palette.primary,
            value: _useLocalAi,
            onChanged: isSavingChanges || _restoringDraft
                ? null
                : (enabled) {
                    setState(() => _useLocalAi = enabled);
                    if (enabled) {
                      unawaited(_prepareLocalAi());
                    } else if (_onlinePoints == null) {
                      unawaited(_warnIfPointsAreInsufficient());
                    }
                  },
          ),
        SwitchListTile(
          title: Text(l10n.diary_write_share, style: context.h6_600Style),
          contentPadding: EdgeInsets.zero,
          activeThumbColor: context.palette.primary,
          value: _isShared ?? false,
          onChanged: _isShared == null || isSavingChanges || _restoringDraft
              ? null
              : (enabled) => setState(() {
                    _isShared = enabled;
                    _sharingChanged = true;
                  }),
        ),
        if (_isShared == null)
          if (_sharingLoadFailed)
            Row(
              children: [
                Expanded(child: Text(l10n.diary_write_share_load_failed)),
                TextButton(
                  onPressed: () => _loadSharingStatus(widget.diaryId!),
                  child: Text(l10n.action_retry),
                ),
              ],
            )
          else
            const LinearProgressIndicator(),
        if (_feedbackEnabled &&
            _useLocalAi &&
            (_isPreparingLocalAi ||
                status != LocalDiaryAiAvailability.available)) ...[
          const SizedBox(height: 8),
          if (_isPreparingLocalAi)
            const LinearProgressIndicator()
          else if (status == LocalDiaryAiAvailability.downloadable)
            OutlinedButton(
              onPressed: () => _prepareLocalAi(download: true),
              child: Text(l10n.diary_ai_local_download),
            )
          else ...[
            Text(switch (status) {
              LocalDiaryAiAvailability.downloading =>
                l10n.diary_ai_local_downloading,
              LocalDiaryAiAvailability.disabled => l10n.diary_ai_local_disabled,
              _ => l10n.diary_ai_local_unavailable,
            }),
            TextButton(
              onPressed: _prepareLocalAi,
              child: Text(l10n.diary_ai_local_check),
            ),
          ],
        ],
      ],
    );
  }

  Future<void> _loadSharingStatus(String diaryId) async {
    if (_sharingLoadFailed) safeSetState(() => _sharingLoadFailed = false);
    try {
      final diary = await getIt<DiaryRepository>().getDiary(diaryId);
      if (!_sharingChanged) {
        safeSetState(() => _isShared = diary.isShared);
      }
    } catch (_) {
      safeSetState(() => _sharingLoadFailed = true);
    }
  }

  Future<void> _prepareLocalAi({bool download = false}) async {
    if (!_feedbackEnabled ||
        !_useLocalAi ||
        _isPreparingLocalAi ||
        _isRequestingFeedback) {
      return;
    }
    safeSetState(() => _isPreparingLocalAi = true);
    final language = getIt<GlobalBloc>().state.languageCode;
    try {
      if (download) {
        try {
          await _localAi.download();
        } on PlatformException {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                  content: Text(context.l10n.diary_ai_local_download_error)),
            );
          }
        }
      }
      final status = await _localAi.availability(language);
      safeSetState(() => _localAvailability = status);
    } catch (_) {
      safeSetState(
          () => _localAvailability = LocalDiaryAiAvailability.unavailable);
    } finally {
      safeSetState(() => _isPreparingLocalAi = false);
    }
  }

  Widget _buildTopicCard(BuildContext context) {
    final topic =
        bloc.state.topic.isNotEmpty ? bloc.state.topic : widget.initialTopic;
    final currentLanguage = getIt<GlobalBloc>().state.languageCode;
    final translation = switch (currentLanguage) {
      'ko' => bloc.state.topicKo.isNotEmpty
          ? bloc.state.topicKo
          : widget.initialTopicKo,
      'en' => bloc.state.topicEn,
      _ => '',
    };

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: context.palette.onSurface,
          borderRadius: BorderRadius.circular(12)),
      child: Column(
        children: [
          InkWell(
            onTap: () =>
                safeSetState(() => _isTopicExpanded = !_isTopicExpanded),
            child: Row(
              children: [
                Text(context.l10n.home_topic,
                    style: context.h6_600Style
                        .copyWith(color: context.palette.surface)),
                IconButton(
                  icon: Icon(Icons.change_circle_rounded,
                      color: context.palette.surface, size: 22),
                  onPressed: () {
                    if (!_isTopicExpanded) {
                      setState(() => _isTopicExpanded = true);
                    }
                    bloc.changeTopic();
                  },
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 32, minHeight: 32),
                ),
                const Spacer(),
                Icon(_isTopicExpanded ? Icons.expand_less : Icons.expand_more,
                    color: context.palette.surface),
              ],
            ),
          ),
          if (_isTopicExpanded) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                  color: context.palette.surface,
                  borderRadius: BorderRadius.circular(10)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ...topic.split('\n').map((line) => Text(line,
                      style: context.h7_400Style
                          .copyWith(color: context.palette.onSurface))),
                  if (translation.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(translation,
                        style: context.h8_400Style
                            .copyWith(color: Palette.gray50)),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _peekButton({
    required IconData icon,
    required String label,
    required DiaryPeekSource source,
  }) =>
      TextButton.icon(
        onPressed:
            _dictating || _speechStarting ? null : () => _showPeekSheet(source),
        icon: Icon(icon, size: 16),
        label: Text(label,
            style:
                context.h7_600Style.copyWith(color: context.palette.surface)),
        style: TextButton.styleFrom(
          foregroundColor: context.palette.surface,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          minimumSize: const Size(0, 40),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      );

  Future<void> _showPeekSheet(DiaryPeekSource source) async {
    FocusScope.of(context).unfocus();
    final word = await context.showModalCommonBottomSheet<String>(
      CommonBottomSheet(
        isDragHandle: true,
        heightFactor: 0.88,
        resizeToAvoidBottomInset: false,
        backgroundColor: Palette.gray10,
        child: DiaryVocabularyPeekSheet(source: source),
      ),
    );
    if (mounted && word != null && !_dictating && !_speechStarting) {
      _insertWordToDiary(word);
    }
  }

  void _insertWordToDiary(String wordToInsert) {
    final value = _controller.value;
    final selection = value.selection;
    final valid = selection.isValid && selection.end <= value.text.length;
    final start = valid ? selection.start : value.text.length;
    final end = valid ? selection.end : value.text.length;
    final text = value.text.replaceRange(start, end, wordToInsert);
    // Controller writes bypass input formatters. Never insert a partial word.
    if (DiaryLengthLimit.count(text) > _maximumLength) return;
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: start + wordToInsert.length),
    );

    FocusScope.of(context).requestFocus();
  }

  Future<void> _cancelDictation() async {
    if (mounted) {
      setState(() {
        _dictating = false;
        _speechStarting = false;
      });
    }
    try {
      await _speech.cancel();
    } catch (_) {}
  }

  Future<void> _toggleDictation() async {
    if (_dictating) {
      try {
        await _speech.stop();
      } catch (_) {
        await _cancelDictation();
      }
      return;
    }
    if (_speechStarting || !_controller.value.composing.isCollapsed) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _speechStarting = true;
      _receivedSpeech = false;
    });
    void status(String status) {
      if (!mounted) return;
      if (status == SpeechToText.doneStatus) {
        setState(() {
          _dictating = false;
          _speechStarting = false;
        });
      }
    }

    try {
      final available = await _speech.initialize(
          onStatus: status,
          onError: (_) {
            if (!mounted) return;
            setState(() {
              _dictating = false;
              _speechStarting = false;
            });
            if (!_receivedSpeech) {
              _showDraftMessage(context.l10n.diary_dictation_unavailable);
            }
          });
      if (!mounted || !_speechStarting) return;
      if (!available) {
        _showDraftMessage(context.l10n.diary_dictation_unavailable);
        return;
      }
      _speech.statusListener = status;
      _speech.errorListener = (_) {
        if (!mounted) return;
        setState(() {
          _dictating = false;
          _speechStarting = false;
        });
        _showDraftMessage(context.l10n.diary_dictation_unavailable);
      };
      final locales = await _speech.locales();
      if (!mounted || !_speechStarting) return;
      final japanese = locales
          .where((locale) => locale.localeId.toLowerCase().startsWith('ja'))
          .firstOrNull;
      if (japanese == null) {
        _showDraftMessage(context.l10n.diary_dictation_unavailable);
        return;
      }
      setState(() => _dictating = true);
      unawaited(AnalyticsService.event('diary_dictation_started'));
      await _speech.listen(
        onResult: (result) {
          if (!mounted ||
              !_dictating ||
              !result.finalResult ||
              _receivedSpeech) {
            return;
          }
          _receivedSpeech = true;
          final before = _controller.value;
          final next =
              insertDictation(before, result.recognizedWords, _maximumLength);
          _controller.value = next;
          if (next != before) {
            unawaited(AnalyticsService.event('diary_dictation_inserted'));
          }
        },
        listenOptions: SpeechListenOptions(
          localeId: japanese.localeId,
          listenMode: ListenMode.dictation,
          partialResults: true,
          cancelOnError: true,
          listenFor: const Duration(seconds: 30),
          pauseFor: const Duration(seconds: 4),
          autoPunctuation: true,
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() => _dictating = false);
        _showDraftMessage(context.l10n.diary_dictation_unavailable);
      }
    } finally {
      if (mounted) setState(() => _speechStarting = false);
    }
  }

  Future<void> _saveWithoutFeedback() async {
    final owner = _draftOwner;
    final content = _controller.text.trim();
    if (_feedbackEnabled ||
        isSavingChanges ||
        _restoringDraft ||
        _dictating ||
        _speechStarting ||
        owner == null ||
        owner != _activeDraftOwner ||
        _isShared == null ||
        content.isEmpty ||
        DiaryLengthLimit.count(content) > _maximumLength ||
        !_controller.value.composing.isCollapsed) {
      return;
    }
    FocusScope.of(context).unfocus();
    safeSetState(() => _isRequestingFeedback = true);
    final payload = DiaryWritePayload(
      date: widget.initialDate,
      topic: bloc.state.topic,
      content: content,
      diaryId: widget.diaryId,
      isShared: widget.diaryId == null || _sharingChanged ? _isShared : null,
    );
    if (_plainSavePayload != payload) {
      _plainSavePayload = payload;
      _plainSaveRequestId = newRequestId();
    }
    try {
      await getIt<DiaryRepository>().saveWithoutFeedback(
        payload,
        languageCode: getIt<GlobalBloc>().state.languageCode,
        requestId: _plainSaveRequestId!,
      );
      await DiaryDraftStore.instance.discardSubmitted(owner, payload);
      if (!mounted || owner != _activeDraftOwner) return;
      _submittedDiary = true;
      unawaited(
          AnalyticsService.event('diary_saved', {'feedback_mode': 'off'}));
      context.pop(true);
    } catch (_) {
      if (mounted && owner == _activeDraftOwner) {
        _showDraftMessage(context.l10n.diary_processing_save_failed);
      }
    } finally {
      safeSetState(() => _isRequestingFeedback = false);
    }
  }

  Future<void> _onRequestFeedback(int? displayedCost) async {
    if (!_feedbackEnabled ||
        _isRequestingFeedback ||
        _restoringDraft ||
        _savingDraft ||
        _showingPointsGuide) {
      return;
    }
    if (!_useLocalAi && _hasInsufficientPoints) {
      await _showPointsGuide();
      return;
    }
    final content = _controller.text.trim();
    final length = DiaryLengthLimit.count(content);
    if (length < 10 ||
        length > _maximumLength ||
        !_controller.value.composing.isCollapsed ||
        (_useLocalAi
            ? _localAvailability != LocalDiaryAiAvailability.available
            : _isShared == null)) {
      return;
    }

    FocusScope.of(context).unfocus();
    safeSetState(() => _isRequestingFeedback = true);
    try {
      var approvedCost = displayedCost;
      if (!_useLocalAi) {
        final points = await _refreshPoints();
        if (!mounted) return;
        final l10n = context.l10n;
        if (points == null || points.onlineFeedbackCost < 0) {
          await showFeedbackPointsNotice(context, l10n.points_load_failed);
          return;
        }
        if (!points.canRequestOnlineFeedback) {
          await _showPointsGuide();
          return;
        }
        if (!points.isUnlimited && points.onlineFeedbackCost != displayedCost) {
          await showFeedbackPointsNotice(
            context,
            displayedCost == null
                ? l10n.diary_online_points_cost(points.onlineFeedbackCost)
                : l10n.diary_feedback_cost_changed,
          );
          return;
        }
        approvedCost = points.onlineFeedbackCost;
      }
      if (!mounted || _activeDraftOwner != _draftOwner) return;
      final payload = DiaryWritePayload(
        date: widget.initialDate,
        topic: bloc.state.topic.isNotEmpty
            ? bloc.state.topic
            : widget.initialTopic,
        content: content,
        diaryId: widget.diaryId,
        isShared: widget.diaryId == null || _sharingChanged ? _isShared : null,
        useLocalAi: _useLocalAi,
        expectedOnlineFeedbackCost: _useLocalAi ? null : approvedCost,
      );
      Object processing = jsonEncode(payload.toJson());
      if (payload.useLocalAi) {
        final owner = _draftOwner;
        if (owner == null) return;
        final jobs = RetainedDiaryProcessing.instance;
        final running = jobs.forUser(owner);
        if (RetainedDiaryProcessing.isSupported &&
            running?.isProcessing == true) {
          if (running!.payload == payload) {
            await context.push<bool>('/diary/processing', extra: running);
          } else {
            _showDraftMessage(context.l10n.diary_ai_local_busy);
          }
          return;
        }
        try {
          await DiaryDraftStore.instance
              .save(owner, _draftFor(_controller.text));
        } catch (_) {
          if (mounted) {
            await CommonDialogue.showOneChoiceDialogue(
              context: context,
              content: context.l10n.diary_draft_save_failed,
              onElevatedButtonPressed: () {},
            );
          }
          return;
        }
        if (!mounted || _activeDraftOwner != owner) return;
        if (RetainedDiaryProcessing.isSupported) {
          processing = jobs.start(owner, payload);
        }
      }
      _feedbackRequested = true;
      unawaited(AnalyticsService.event('diary_feedback_requested', {
        'editor_variant': _editorCompact ? 'compact' : 'control',
        'feedback_mode': _useLocalAi ? 'offline' : 'online'
      }));
      final result =
          await context.push<bool>('/diary/processing', extra: processing);
      if (!mounted) return;
      if (result == true) {
        _submittedDiary = true;
        context.pop(true);
      } else if (!payload.useLocalAi) {
        unawaited(_refreshPoints());
      }
    } finally {
      safeSetState(() => _isRequestingFeedback = false);
    }
  }
}
