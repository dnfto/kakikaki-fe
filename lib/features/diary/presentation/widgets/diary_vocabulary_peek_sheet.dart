import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:kakikaki/app/widget/input/inline_search_field.dart';
import 'package:kakikaki/app/widget/widget.dart';
import 'package:kakikaki/core/base/pagination/app_paging_controller.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_failure.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_lookup.dart';
import 'package:kakikaki/features/dictionary/data/hidden_dictionary_words.dart';
import 'package:kakikaki/features/dictionary/data/offline_dictionary.dart';
import 'package:kakikaki/features/dictionary/presentation/dictionary_failure_message.dart';
import 'package:kakikaki/features/vocabulary/data/source/vocabulary_list_remote_data_source.dart';
import 'package:kakikaki/features/vocabulary/domain/enum/vocabulary_type.dart';
import 'package:kakikaki/features/vocabulary/domain/model/vocabulary_entry.dart';
import 'package:kakikaki/features/vocabulary/presentation/widget/vocabulary_list_item_card.dart';

enum DiaryPeekSource { bookmarks, dictionary }

class DiaryVocabularyPeekSheet extends StatefulWidget {
  const DiaryVocabularyPeekSheet({
    super.key,
    required this.source,
    this.dictionary,
    this.loadBookmarks,
  });

  final DiaryPeekSource source;
  final DictionaryLookup? dictionary;
  final Future<List<VocabularyEntry>> Function()? loadBookmarks;

  @override
  State<DiaryVocabularyPeekSheet> createState() =>
      _DiaryVocabularyPeekSheetState();
}

class _DiaryVocabularyPeekSheetState extends State<DiaryVocabularyPeekSheet> {
  static const _vocabulary = VocabularyListRemoteDataSource();
  final _paging = AppPagingController<VocabularyEntry>(firstPageKey: 0);
  late final _dictionary = widget.dictionary ?? DictionaryLookup();
  late final String? _memberId;
  Future<int?>? _installed;
  Future<List<VocabularyEntry>>? _bookmarkRequest;
  Future<Set<DictionaryBookmarkKey>>? _hiddenRequest;
  Timer? _searchDelay;
  bool _installing = false;
  DictionaryFailure? _downloadFailure;
  String _query = '';
  int _queryVersion = 0;

  bool get _isDictionary => widget.source == DiaryPeekSource.dictionary;

  @override
  void initState() {
    super.initState();
    _memberId = _dictionary.memberId;
    if (_isDictionary) _installed = _dictionary.offline.installedVersion();
    _paging.trigger(onLoadMore: _load);
  }

  @override
  void dispose() {
    _searchDelay?.cancel();
    _paging.dispose();
    super.dispose();
  }

  void _search(String input) {
    _searchDelay?.cancel();
    final query = input.trim();
    if (_query == query) return;
    _searchDelay = Timer(const Duration(milliseconds: 180), () {
      _query = query;
      _queryVersion++;
      _paging.refresh();
    });
  }

  Future<void> _load(int offset) async {
    final version = _queryVersion;
    final query = _query;
    try {
      _verifyMember();
      final page = _isDictionary
          ? await _dictionaryPage(query, offset)
          : await _bookmarkPage(query, offset);
      if (!mounted || version != _queryVersion) return;
      _verifyMember();
      final next = page.nextOffset;
      if (next == null) {
        _paging.appendLastPage(page.entries);
      } else {
        _paging.appendPage(page.entries, next);
      }
    } catch (error) {
      if (mounted && version == _queryVersion) _paging.error = error;
    }
  }

  Future<({List<VocabularyEntry> entries, int? nextOffset})> _bookmarkPage(
      String query, int offset) async {
    final request = _bookmarkRequest ??=
        (widget.loadBookmarks ?? _vocabulary.fetchBookmarkedEntries)();
    final List<VocabularyEntry> all;
    try {
      all = await request;
    } catch (_) {
      if (identical(_bookmarkRequest, request)) _bookmarkRequest = null;
      rethrow;
    }
    final matches =
        all.where((entry) => entry.matchesSearchQuery(query)).toList();
    final end = min(offset + OfflineDictionary.pageSize, matches.length);
    return (
      entries: matches.sublist(offset, end),
      nextOffset: end < matches.length ? end : null,
    );
  }

  Future<({List<VocabularyEntry> entries, int? nextOffset})> _dictionaryPage(
      String query, int offset) async {
    final owner = _memberId;
    final hiddenRequest = _hiddenRequest ??= HiddenDictionaryWords(owner)
        .load()
        .then((entries) => entries.keys.toSet());
    final Set<DictionaryBookmarkKey> hidden;
    try {
      hidden = await hiddenRequest;
    } catch (_) {
      if (identical(_hiddenRequest, hiddenRequest)) _hiddenRequest = null;
      rethrow;
    }
    _verifyMember();
    final bookmarked = owner == null
        ? null
        : VocabularyListRemoteDataSource.cachedBookmarksFor(owner);
    final page = await _dictionary.diaryPeekEntries(
      query,
      offset: offset,
      hiddenKeys: hidden,
      cachedBookmarkedWords: bookmarked == null
          ? null
          : {
              for (final entry in bookmarked)
                if (entry.type == VocabularyType.word) entry.word,
            },
    );
    return (
      entries: page.entries.map(VocabularyEntry.fromDictionaryJson).toList(),
      nextOffset: page.nextOffset,
    );
  }

  void _verifyMember() {
    if (_dictionary.memberId != _memberId) {
      throw DictionaryFailure.signInRequired;
    }
  }

  Future<void> _install() async {
    if (_installing) return;
    setState(() {
      _installing = true;
      _downloadFailure = null;
    });
    try {
      await _dictionary.offline.install();
      if (mounted) {
        final installed = _dictionary.offline.installedVersion();
        setState(() => _installed = installed);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _downloadFailure = error is DictionaryFailure
              ? error
              : DictionaryFailure.downloadFailed;
        });
      }
    } finally {
      if (mounted) setState(() => _installing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final l10n = context.l10n;
    return SizedBox(
      height: context.screenHeight * 0.65 + keyboard,
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  BubbleContainer(
                    text: l10n.diary_write_tap_to_insert,
                    arrowDirection: ArrowDirection.bottomCenter,
                    width: double.infinity,
                  ),
                  const SizedBox(height: 12),
                  InlineSearchField(
                    hintText: _isDictionary
                        ? l10n.dictionary_search
                        : l10n.vocabulary_search_hint,
                    onChanged: _search,
                  ),
                ],
              ),
            ),
            Expanded(
              child: CustomScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  if (_isDictionary) _buildDictionary() else _buildResults(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDictionary() {
    return FutureBuilder<int?>(
      future: _installed,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const SliverFillRemaining(
            child: Center(child: CircularProgressIndicator()),
          );
        }
        if (snapshot.hasError) {
          return SliverFillRemaining(
            hasScrollBody: false,
            child: _retry(context, context.l10n.dictionary_offline_read_failed,
                () {
              final installed = _dictionary.offline.installedVersion();
              setState(() => _installed = installed);
            }),
          );
        }
        if (snapshot.data != null) return _buildResults();
        return SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: _dictionary.offline.isSupported
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CommonElevatedButton(
                          text: context.l10n.dictionary_download,
                          isLoading: _installing,
                          onPressed: _install,
                        ),
                        if (_downloadFailure case final failure?) ...[
                          const SizedBox(height: 8),
                          Text(dictionaryFailureMessage(context, failure),
                              textAlign: TextAlign.center),
                        ],
                      ],
                    )
                  : Text(context.l10n.dictionary_offline_unsupported,
                      textAlign: TextAlign.center),
            ),
          ),
        );
      },
    );
  }

  Widget _buildResults() {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      sliver: PagedSliverList<int, VocabularyEntry>(
        pagingController: _paging,
        builderDelegate: PagedChildBuilderDelegate(
          itemBuilder: (context, item, _) => VocabularyListItemCard(
            item: item,
            isSelected: false,
            isSelectionMode: false,
            showBookmarkAction: false,
            showKanjiPopup: false,
            onTap: () => Navigator.of(context)
                .pop(_dictionary.memberId == _memberId ? item.word : null),
          ),
          noItemsFoundIndicatorBuilder: (context) => Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(!_isDictionary && _query.isEmpty
                  ? context.l10n.diary_write_no_words
                  : context.l10n.vocabulary_search_empty),
            ),
          ),
          firstPageErrorIndicatorBuilder: _retryResults,
          newPageErrorIndicatorBuilder: _retryResults,
        ),
      ),
    );
  }

  Widget _retryResults(BuildContext context) {
    final error = _paging.error;
    final message = error is DictionaryFailure
        ? dictionaryFailureMessage(context, error)
        : _isDictionary
            ? context.l10n.dictionary_offline_read_failed
            : context.l10n.error_generic;
    return _retry(context, message, _paging.retryLastFailedRequest);
  }

  Widget _retry(BuildContext context, String message, VoidCallback retry) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            TextButton(
              onPressed: retry,
              child: Text(context.l10n.action_retry),
            ),
          ],
        ),
      ),
    );
  }
}
