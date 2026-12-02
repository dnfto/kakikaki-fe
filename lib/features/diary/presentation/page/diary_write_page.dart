import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/app/constants/constants.dart';
import 'package:kakikaki/app/widget/dialogue/diary_usage_helper.dart';
import 'package:kakikaki/app/widget/text/ruby_text.dart';
import 'package:kakikaki/app/widget/widget.dart';
import 'package:kakikaki/core/base/base_page_state.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/core/utils/formatter_utils.dart';
import 'package:kakikaki/core/utils/weekday_utils.dart';
import 'package:kakikaki/features/diary/data/source/local_diary_ai.dart';
import 'package:kakikaki/features/dictionary/data/offline_dictionary.dart';
import 'package:kakikaki/features/dictionary/presentation/dictionary_entry.dart';
import 'package:kakikaki/features/diary/domain/model/diary_length_limit.dart';
import 'package:kakikaki/features/diary/domain/model/diary_write_payload.dart';
import 'package:kakikaki/features/diary/presentation/bloc/write/diary_write_bloc.dart';
import 'package:kakikaki/features/vocabulary/presentation/bloc/list/vocabulary_list_bloc.dart';

class DiaryWritePage extends StatefulWidget {
  const DiaryWritePage({
    super.key,
    required this.initialDate,
    required this.initialTopic,
    this.initialTopicKo = '',
    this.initialContent = '',
    this.diaryId,
  });

  final DateTime initialDate;
  final String initialTopic;
  final String initialTopicKo;
  final String initialContent;
  final String? diaryId;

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
  bool _isRequestingFeedback = false;
  bool _isTopicExpanded = false;
  late StreamSubscription _globalBlocSubscription;
  final _localAi = LocalDiaryAi();
  bool _useLocalAi = false;
  bool _isPreparingLocalAi = false;
  LocalDiaryAiAvailability? _localAvailability;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = TextEditingController();
    bloc.setInitialTopic(widget.initialTopic, widget.initialTopicKo);

    // GlobalBloc을 구독해서 프리미엄 상태가 바뀌면 화면(글자수) 즉시 새로고침
    _globalBlocSubscription = getIt<GlobalBloc>().stream.listen((globalState) {
      safeSetState(() {});
    });

    getIt<GlobalBloc>().add(const GlobalEvent.checkPremiumStatus());

    if (widget.initialContent.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _controller.text = widget.initialContent;
      });
    }
    if (widget.initialTopic.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) bloc.changeTopic();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _globalBlocSubscription.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _useLocalAi) {
      unawaited(_prepareLocalAi());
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

    return Stack(
      children: [
        SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildTopicCard(context),
              Align(
                alignment: Alignment.center,
                child: TextButton.icon(
                  onPressed: _showVocabularyPeekSheet,
                  icon: Icon(Icons.menu_book_rounded,
                      size: 18, color: context.palette.primary),
                  label: Text(context.l10n.diary_write_vocabulary_peek,
                      style: context.h7_600Style
                          .copyWith(color: context.palette.primary)),
                  style: TextButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Container(
                height: context.screenHeight * 0.43,
                decoration: BoxDecoration(
                    color: context.palette.onSurface,
                    borderRadius: BorderRadius.circular(14)),
                padding: const EdgeInsets.all(16),
                child: CommonTextFormField(
                  inputFormatters: [
                    const NoLeadingWhitespaceFormatter(),
                    TextInputFormatter.withFunction((oldValue, newValue) {
                      final newLength = DiaryLengthLimit.count(newValue.text);
                      final oldLength = DiaryLengthLimit.count(oldValue.text);
                      if (!newValue.composing.isCollapsed ||
                          newLength <= maxLength ||
                          newLength <= oldLength) {
                        return newValue;
                      }
                      return oldValue;
                    }),
                  ],
                  controller: _controller,
                  readOnly: _isRequestingFeedback,
                  keyboardType: TextInputType.multiline,
                  textInputAction: TextInputAction.newline,
                  maxLength: maxLength,
                  maxLengthEnforcement: MaxLengthEnforcement.none,
                  characterCount: DiaryLengthLimit.count,
                  minLines: 10,
                  maxLines: 100,
                  hintText: context.l10n.diary_write_hint,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none),
                  showCharacterCount: true,
                  fillColor: context.palette.surface,
                  characterCountStyle: context.h6_400Style
                      .copyWith(color: context.palette.surface),
                ),
              ),
              const SizedBox(height: 12),
              _buildAiMode(context),
            ],
          ),
        ),
        Positioned(
          bottom: 16,
          left: 16,
          right: 16,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_isRequestingFeedback && _useLocalAi)
                const LinearProgressIndicator()
              else
                Text(context.l10n.diary_write_feedback_min_length,
                    style: context.h8_400Style.copyWith(color: Palette.gray50)),
              const SizedBox(height: 10),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _controller,
                builder: (context, value, child) {
                  final length = DiaryLengthLimit.count(value.text.trim());
                  final isEnabled = length >= 10 &&
                      length <= maxLength &&
                      value.composing.isCollapsed &&
                      !_isRequestingFeedback &&
                      (!_useLocalAi ||
                          _localAvailability ==
                              LocalDiaryAiAvailability.available);
                  if (length > maxLength) {
                    return Text(
                      context.l10n.diary_length_limit(maxLength),
                      style: context.h8_400Style.copyWith(color: Palette.red50),
                    );
                  }
                  return CommonElevatedButton(
                    text: _useLocalAi
                        ? context.l10n.diary_ai_local_review
                        : context.l10n.diary_write_feedback_request,
                    backgroundColor: isEnabled ? Palette.black : Palette.gray20,
                    enabledTextColor: Palette.white,
                    isEnabled: isEnabled,
                    onPressed: _onRequestFeedback,
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAiMode(BuildContext context) {
    final l10n = context.l10n;
    final status = _localAvailability;
    final busy = _isPreparingLocalAi || _isRequestingFeedback;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<bool>(
          segments: [
            ButtonSegment(value: false, label: Text(l10n.diary_ai_online)),
            ButtonSegment(value: true, label: Text(l10n.diary_ai_offline)),
          ],
          selected: {_useLocalAi},
          onSelectionChanged: busy
              ? null
              : (selection) {
                  setState(() => _useLocalAi = selection.single);
                  if (_useLocalAi) unawaited(_prepareLocalAi());
                },
        ),
        if (_useLocalAi) ...[
          const SizedBox(height: 8),
          if (_isPreparingLocalAi)
            const LinearProgressIndicator()
          else if (status == LocalDiaryAiAvailability.available)
            Text(l10n.diary_ai_local_available)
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

  Future<bool> _reviewLocally(String content) async {
    final language = getIt<GlobalBloc>().state.languageCode;
    try {
      final feedback = await _localAi.correct(content, language);
      final dictionary = OfflineDictionary();
      final matched = <Map<String, dynamic>>[];
      for (final term in feedback.terms) {
        try {
          final results = await dictionary.search(term);
          matched.addAll(results.where((entry) {
            final word = entry['jmdict'];
            return (word['word'] == term || word['reading'] == term) &&
                !matched.any((previous) =>
                    previous['jmdict']['word'] == word['word'] &&
                    previous['jmdict']['reading'] == word['reading']);
          }));
        } catch (_) {
          break;
        }
      }

      if (!mounted) return false;
      final l10n = context.l10n;
      final useOnline = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(l10n.diary_ai_local_review),
          scrollable: true,
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.diary_feedback_corrected),
              SelectableText(feedback.corrected),
              const SizedBox(height: 12),
              Text(l10n.diary_ai_local_reason),
              SelectableText(feedback.reason),
              for (final entry in matched)
                DictionaryEntry(entry: entry, initiallyExpanded: true),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(l10n.action_confirm),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(l10n.diary_ai_online_review),
            ),
          ],
        ),
      );
      return useOnline == true;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.diary_ai_local_error)),
        );
      }
      return false;
    }
  }

  Widget _buildTopicCard(BuildContext context) {
    final topic =
        bloc.state.topic.isNotEmpty ? bloc.state.topic : widget.initialTopic;
    final topicKo = bloc.state.topicKo.isNotEmpty
        ? bloc.state.topicKo
        : widget.initialTopicKo;

    // 1. 현재 앱의 언어 코드를 확인합니다.
    final currentLanguage = getIt<GlobalBloc>().state.languageCode;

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
                  onPressed: () => bloc.changeTopic(),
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

                  // 2. topicKo가 비어있지 않고, 현재 언어가 'ja'(일본어)가 아닐 때만 번역을 렌더링합니다.
                  if (topicKo.isNotEmpty && currentLanguage != 'ja') ...[
                    const SizedBox(height: 4),
                    Text(topicKo,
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

  void _showVocabularyPeekSheet() {
    FocusScope.of(context).unfocus();

    final vocabBloc = getIt<VocabularyListBloc>();
    if (vocabBloc.state.allItems.isEmpty) {
      vocabBloc.add(const VocabularyListEvent.initialized());
    }

    context.showModalCommonBottomSheet(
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
                          onTap: () => _insertWordToDiary(item.word),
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

    Navigator.pop(context);
    FocusScope.of(context).requestFocus();
  }

  Future<void> _onRequestFeedback() async {
    final content = _controller.text.trim();
    final length = DiaryLengthLimit.count(content);
    if (length < 10 ||
        length > _maximumLength ||
        !_controller.value.composing.isCollapsed ||
        _isRequestingFeedback) {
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
      );
      if (_useLocalAi) {
        if (!await _reviewLocally(content) || !mounted) return;
        setState(() => _useLocalAi = false);
      }
      if (widget.diaryId == null &&
          !await DiaryUsageHelper.checkCanWriteToday(context)) {
        return;
      }
      if (!mounted) return;
      final result = await context.push<bool>('/diary/processing',
          extra: jsonEncode(payload.toJson()));
      if (mounted && result == true) context.pop(true);
    } finally {
      safeSetState(() => _isRequestingFeedback = false);
    }
  }
}
