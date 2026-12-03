import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/app/constants/constants.dart';
import 'package:kakikaki/app/router/router.dart';
import 'package:kakikaki/app/widget/text/ruby_text.dart';
import 'package:kakikaki/app/widget/widget.dart';
import 'package:kakikaki/core/base/base_page_state.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/core/utils/formatter_utils.dart';
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/core/utils/weekday_utils.dart';
import 'package:kakikaki/features/diary/data/source/diary_draft_store.dart';
import 'package:kakikaki/features/diary/data/source/local_diary_ai.dart';
import 'package:kakikaki/features/diary/domain/model/diary_draft.dart';
import 'package:kakikaki/features/diary/domain/model/diary_length_limit.dart';
import 'package:kakikaki/features/diary/domain/model/diary_write_payload.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_repository.dart';
import 'package:kakikaki/features/diary/presentation/bloc/write/diary_write_bloc.dart';
import 'package:kakikaki/features/dictionary/presentation/offline_dictionary_page.dart';
import 'package:kakikaki/features/points/data/points_repository.dart';
import 'package:kakikaki/features/points/domain/points_summary.dart';
import 'package:kakikaki/features/points/presentation/feedback_points_dialog.dart';
import 'package:kakikaki/features/vocabulary/presentation/bloc/list/vocabulary_list_bloc.dart';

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
        );
  late final TextEditingController _controller;
  late final String? _draftOwner;
  bool _savingDraft = false;
  bool _restoringDraft = true;
  bool _isRequestingFeedback = false;
  bool _isTopicExpanded = true;
  late StreamSubscription _globalBlocSubscription;
  final _localAi = LocalDiaryAi();
  bool _useLocalAi = true;
  bool _isPreparingLocalAi = false;
  LocalDiaryAiAvailability? _localAvailability;
  late bool? _isShared = widget.diaryId == null ? false : null;
  bool _sharingLoadFailed = false;
  bool _sharingChanged = false;
  PointBalance? _onlinePoints;
  Future<PointBalance?>? _pointsRequest;
  bool _didShowPointsWarning = false;
  bool _showingPointsGuide = false;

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
        if (!hasTopic) bloc.changeTopic();
        unawaited(_prepareLocalAi());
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
      await DiaryDraftStore.instance.save(
          owner,
          DiaryDraft(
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
            shareChoice: _sharingChanged ? _isShared : null,
            savedAt: DateTime.now(),
          ));
    } catch (_) {
      if (mounted && owner == _activeDraftOwner) {
        _showDraftMessage(context.l10n.diary_draft_save_failed);
      }
      return;
    } finally {
      safeSetState(() => _savingDraft = false);
    }
    if (!mounted || owner != _activeDraftOwner) return;
    _showDraftMessage(context.l10n.diary_draft_saved);
    const HomeRoute().go(context);
  }

  void _showDraftMessage(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _globalBlocSubscription.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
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
    if ((await _refreshPoints())?.canRequestOnlineFeedback != false ||
        !mounted ||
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
                      SizedBox(
                        height: context.screenHeight * 0.43,
                        child: CommonTextFormField(
                          inputFormatters: [
                            const NoLeadingWhitespaceFormatter(),
                            TextInputFormatter.withFunction(
                                (oldValue, newValue) {
                              final newLength =
                                  DiaryLengthLimit.count(newValue.text);
                              final oldLength =
                                  DiaryLengthLimit.count(oldValue.text);
                              if (!newValue.composing.isCollapsed ||
                                  newLength <= maxLength ||
                                  newLength <= oldLength) {
                                return newValue;
                              }
                              return oldValue;
                            }),
                          ],
                          controller: _controller,
                          readOnly: _isRequestingFeedback || _restoringDraft,
                          keyboardType: TextInputType.multiline,
                          textInputAction: TextInputAction.newline,
                          maxLength: maxLength,
                          maxLengthEnforcement: MaxLengthEnforcement.none,
                          expands: true,
                          maxLines: null,
                          textAlignVertical: TextAlignVertical.top,
                          hintText: context.l10n.diary_write_hint,
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide.none),
                          fillColor: context.palette.surface,
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                    child: TextButton.icon(
                                  onPressed: _showVocabularyPeekSheet,
                                  icon: const Icon(Icons.menu_book_rounded,
                                      size: 18),
                                  label: Text(
                                      context.l10n.diary_write_vocabulary_peek,
                                      style: context.h7_600Style.copyWith(
                                          color: context.palette.surface)),
                                  style: TextButton.styleFrom(
                                    foregroundColor: context.palette.surface,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 4),
                                    minimumSize: const Size(0, 40),
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                )),
                                TextButton(
                                  onPressed: _showDictionarySheet,
                                  style: TextButton.styleFrom(
                                    foregroundColor: context.palette.surface,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6),
                                    minimumSize: const Size(0, 40),
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: Text(context.l10n.dictionary_title,
                                      style: context.h7_600Style),
                                ),
                              ],
                            ),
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
                _buildDiaryOptions(context),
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
        final busy = _isRequestingFeedback || _restoringDraft || _savingDraft;
        final onlineLimited = !_useLocalAi && _hasInsufficientPoints;
        final canSubmit = !busy &&
            !onlineLimited &&
            length >= 10 &&
            length <= maxLength &&
            value.composing.isCollapsed &&
            (_useLocalAi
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
                  : l10n.diary_write_feedback_min_length,
              style: context.h8_400Style
                  .copyWith(color: overLimit ? Palette.red50 : Palette.gray50),
            ),
            const SizedBox(height: 10),
            if (!_useLocalAi && _onlinePoints != null) ...[
              Text(
                  l10n.diary_online_points_cost(
                      _onlinePoints!.onlineFeedbackCost),
                  style: context.h8_400Style.copyWith(color: Palette.gray50)),
              const SizedBox(height: 10),
            ],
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
                    text: _useLocalAi
                        ? l10n.diary_ai_local_review
                        : l10n.diary_write_feedback_request,
                    backgroundColor: canSubmit ? Palette.black : Palette.gray20,
                    pressedBackgroundColor:
                        onlineLimited ? Palette.gray20 : null,
                    enabledTextColor: Palette.white,
                    isEnabled: canSubmit || onlineLimited && !busy,
                    onPressed: _onRequestFeedback,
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
          title: Row(
            children: [
              Flexible(
                child: Text(l10n.diary_ai_offline, style: context.h6_600Style),
              ),
              const SizedBox(width: 6),
              CommonTooltip(message: l10n.diary_ai_offline_tooltip),
            ],
          ),
          contentPadding: EdgeInsets.zero,
          activeThumbColor: context.palette.primary,
          value: _useLocalAi,
          onChanged: _isRequestingFeedback || _restoringDraft
              ? null
              : (enabled) {
                  setState(() => _useLocalAi = enabled);
                  if (enabled) unawaited(_prepareLocalAi());
                },
        ),
        SwitchListTile(
          title: Text(l10n.diary_write_share, style: context.h6_600Style),
          contentPadding: EdgeInsets.zero,
          activeThumbColor: context.palette.primary,
          value: _isShared ?? false,
          onChanged:
              _isShared == null || _isRequestingFeedback || _restoringDraft
                  ? null
                  : (enabled) => setState(() {
                        _isShared = enabled;
                        _sharingChanged = true;
                      }),
        ),
        if (_isShared == true && _sharingChanged)
          Text(l10n.diary_write_share_enabled, style: context.h7_400Style),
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
        if (_useLocalAi &&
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
      if (!_sharingChanged) safeSetState(() => _isShared = diary.isShared);
    } catch (_) {
      safeSetState(() => _sharingLoadFailed = true);
    }
  }

  Future<void> _prepareLocalAi({bool download = false}) async {
    if (!_useLocalAi || _isPreparingLocalAi || _isRequestingFeedback) return;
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

  Future<void> _showDictionarySheet() async {
    FocusScope.of(context).unfocus();
    final word = await context.showModalCommonBottomSheet<String>(
      CommonBottomSheet(
        isDragHandle: true,
        heightFactor: 0.65,
        child: SizedBox(
          height: context.screenHeight * 0.65,
          child: OfflineDictionaryPage(
            onWordSelected: (word) =>
                Navigator.of(context, rootNavigator: true).pop(word),
          ),
        ),
      ),
    );
    if (mounted && word != null) _insertWordToDiary(word);
  }

  Future<void> _showVocabularyPeekSheet() async {
    FocusScope.of(context).unfocus();

    final vocabBloc = getIt<VocabularyListBloc>();
    if (vocabBloc.state.allItems.isEmpty) {
      vocabBloc.add(const VocabularyListEvent.initialized());
    }

    final word = await context.showModalCommonBottomSheet<String>(
      CommonBottomSheet(
        isDragHandle: true,
        heightFactor: 0.65, // 화면의 65% 높이 차지
        child: SizedBox(
          // ConstrainedBox 내부에서 Expanded가 무한정 커지는 걸 방지하기 위해 높이 고정
          height: context.screenHeight * 0.65,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: BubbleContainer(
                  text: context.l10n.diary_write_tap_to_insert,
                  arrowDirection: ArrowDirection.bottomCenter,
                  width: double.infinity,
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: BlocBuilder<VocabularyListBloc, VocabularyListState>(
                  bloc: vocabBloc,
                  builder: (context, vocabState) {
                    if (vocabState.allItems.isEmpty) {
                      return Center(
                        child: Text(
                          context.l10n.diary_write_no_words,
                          style: context.h6_400Style
                              .copyWith(color: Palette.gray50),
                        ),
                      );
                    }

                    final items = vocabState.allItems;

                    return ListView.separated(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                      itemCount: items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final item = items[index];
                        return InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => Navigator.pop(context, item.word),
                          child: Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Palette.gray10,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Palette.gray20),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                RubyText(
                                  text: (item.ruby != null &&
                                          item.ruby!.isNotEmpty)
                                      ? item.ruby!
                                      : item.word,
                                  baseStyle: context.h4_700Style,
                                  usePopup: false,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  item.meaningTranslated,
                                  style: context.h6_400Style
                                      .copyWith(color: Palette.gray70),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted && word != null) _insertWordToDiary(word);
  }

  void _insertWordToDiary(String wordToInsert) {
    final text = _controller.text;
    final selection = _controller.selection;

    final newText = text.replaceRange(
      selection.start > -1 ? selection.start : text.length,
      selection.end > -1 ? selection.end : text.length,
      wordToInsert,
    );

    _controller.text = newText;

    _controller.selection = TextSelection.collapsed(
      offset: (selection.start > -1 ? selection.start : text.length) +
          wordToInsert.length,
    );

    FocusScope.of(context).requestFocus();
  }

  Future<void> _onRequestFeedback() async {
    if (_isRequestingFeedback ||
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
      final payload = DiaryWritePayload(
        date: widget.initialDate,
        topic: bloc.state.topic.isNotEmpty
            ? bloc.state.topic
            : widget.initialTopic,
        content: content,
        diaryId: widget.diaryId,
        isShared: widget.diaryId == null || _sharingChanged ? _isShared : null,
        useLocalAi: _useLocalAi,
      );
      if (!payload.useLocalAi &&
          (await _refreshPoints())?.canRequestOnlineFeedback == false) {
        if (mounted) await _showPointsGuide();
        return;
      }
      if (!mounted) return;
      final result = await context.push<bool>('/diary/processing',
          extra: jsonEncode(payload.toJson()));
      if (!mounted) return;
      if (result == true) {
        context.pop(true);
      } else if (!payload.useLocalAi) {
        unawaited(_refreshPoints());
      }
    } finally {
      safeSetState(() => _isRequestingFeedback = false);
    }
  }
}
