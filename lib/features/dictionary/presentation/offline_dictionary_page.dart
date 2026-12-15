import 'dart:async';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:kakikaki/app/constants/palette.dart';
import 'package:kakikaki/app/widget/button/common_elevated_button.dart';
import 'package:kakikaki/app/widget/button/common_outlined_button.dart';
import 'package:kakikaki/app/widget/dialogue/common_dialogue.dart';
import 'package:kakikaki/app/widget/input/inline_search_field.dart';
import 'package:kakikaki/app/widget/view/common_appbar.dart';
import 'package:kakikaki/app/widget/view/common_bottom_nav_bar.dart';
import 'package:kakikaki/core/base/pagination/app_paging_controller.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/core/extension/context_extension.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_failure.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_lookup.dart';
import 'package:kakikaki/features/dictionary/data/hidden_dictionary_words.dart';
import 'package:kakikaki/features/dictionary/data/offline_dictionary.dart';
import 'package:kakikaki/features/dictionary/presentation/dictionary_failure_message.dart';
import 'package:kakikaki/features/dictionary/presentation/dictionary_examples.dart';
import 'package:kakikaki/features/dictionary/presentation/dictionary_detail_page.dart';
import 'package:kakikaki/features/vocabulary/domain/model/vocabulary_entry.dart';
import 'package:kakikaki/features/vocabulary/presentation/bloc/list/vocabulary_list_bloc.dart';
import 'package:kakikaki/features/vocabulary/presentation/widget/vocabulary_list_item_card.dart';

class OfflineDictionaryPage extends StatefulWidget {
  const OfflineDictionaryPage(
      {super.key, this.dictionary, this.onWordSelected});

  final DictionaryLookup? dictionary;
  final ValueChanged<String>? onWordSelected;

  @override
  State<OfflineDictionaryPage> createState() => _OfflineDictionaryPageState();
}

class _OfflineDictionaryPageState extends State<OfflineDictionaryPage> {
  late final _dictionary = widget.dictionary ?? DictionaryLookup();
  late final _visibility = HiddenDictionaryWords(_dictionary.memberId);
  late Future<void> _hiddenReady = _loadHiddenWords();
  final _searchController = TextEditingController();
  late Future<int?> _installed = _dictionary.offline.installedVersion();
  bool _downloading = false;
  bool _showingHidden = false;
  bool _savingVisibility = false;
  Map<DictionaryBookmarkKey, Map<String, dynamic>> _hiddenWords = const {};
  JLPTLevel? _level;
  DictionaryFailure? _downloadFailure;
  final _bookmarks = <DictionaryBookmarkKey, bool>{};
  final _pendingBookmarks = <DictionaryBookmarkKey>{};
  String _query = '';
  Future<List<Map<String, dynamic>>>? _semanticResults;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _findEntries(String query) {
    final term = query.trim();
    if (_query != term)
      setState(() {
        _query = term;
        _semanticResults = null;
      });
  }

  void _selectLevel(JLPTLevel? level, {bool hidden = false}) {
    _searchController.clear();
    setState(() {
      _level = level;
      _query = '';
      _semanticResults = null;
      _showingHidden = hidden;
    });
  }

  Future<void> _loadHiddenWords() async {
    _hiddenWords = await _visibility.load();
  }

  Future<void> _setVisibility(Map<String, dynamic> entry, bool hidden) async {
    if (_savingVisibility) return;
    final key = _entryKey(entry);
    final next = {..._hiddenWords};
    if (hidden) {
      next[key] = entry;
    } else {
      next.remove(key);
    }
    setState(() => _savingVisibility = true);
    try {
      await _visibility.save(next);
      if (!mounted) return;
      setState(() => _hiddenWords = next);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.dictionary_visibility_failed)),
      );
    } finally {
      if (mounted) setState(() => _savingVisibility = false);
    }
  }

  Future<void> _install() async {
    if (_downloading) return;
    setState(() {
      _downloading = true;
      _downloadFailure = null;
    });
    try {
      await _dictionary.offline.install();
      if (mounted) {
        setState(() {
          _installed = Future.value(OfflineDictionary.version);
        });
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
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<List<Map<String, dynamic>>> _search(
      String query, JLPTLevel level, int offset) async {
    final entries =
        await _dictionary.search(query, level: level, offset: offset);
    if (mounted) {
      unawaited(_loadBookmarkStates(entries
          .where((entry) => !_hiddenWords.containsKey(_entryKey(entry)))
          .toList()));
    }
    return entries;
  }

  Future<void> _loadBookmarkStates(List<Map<String, dynamic>> entries) async {
    final keys = entries.map(_entryKey).toSet();
    keys.removeWhere(_bookmarks.containsKey);
    if (keys.isEmpty) return;
    try {
      final states = await _dictionary.bookmarks(keys);
      if (!mounted) return;
      setState(() {
        for (final entry in states.entries) {
          if (!_pendingBookmarks.contains(entry.key)) {
            _bookmarks.putIfAbsent(entry.key, () => entry.value);
          }
        }
      });
    } catch (_) {
      // Local dictionary results remain available when bookmark sync is offline.
    }
  }

  Future<void> _toggleBookmark(DictionaryBookmarkKey key) async {
    if (_pendingBookmarks.contains(key)) return;
    setState(() => _pendingBookmarks.add(key));
    try {
      final wasBookmarked =
          _bookmarks[key] ?? (await _dictionary.bookmarks([key]))[key] ?? false;
      if (!mounted) return;
      if (wasBookmarked) {
        final l10n = context.l10n;
        final confirmed = await CommonDialogue.showTwoChoiceConfirmDialogue(
          context: context,
          title: l10n.vocabulary_delete_title,
          content: l10n.dictionary_bookmark_remove_confirm,
        );
        if (!mounted) return;
        if (confirmed != true) {
          setState(() => _bookmarks[key] = true);
          return;
        }
      }
      final saved = await _dictionary.setBookmark(key, !wasBookmarked);
      if (mounted) setState(() => _bookmarks[key] = saved);
      getIt<VocabularyListBloc>().add(const VocabularyListEvent.refresh());
    } catch (error) {
      if (!mounted) return;
      final failure = DictionaryFailure.fromRequest(error,
          fallback: DictionaryFailure.bookmarkFailed);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(dictionaryFailureMessage(context, failure))),
      );
    } finally {
      if (mounted) setState(() => _pendingBookmarks.remove(key));
    }
  }

  Widget _buildCard(BuildContext context, Map<String, dynamic> entry,
      {bool hidden = false}) {
    final key = _entryKey(entry);
    final item = VocabularyEntry.fromDictionaryJson(entry);
    final changeVisibility =
        _savingVisibility ? null : () => _setVisibility(entry, !hidden);
    return Column(
        key: ValueKey(key),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          VocabularyListItemCard(
            item: item,
            showLevel: item.level != JLPTLevel.etc,
            isSelected: false,
            isSelectionMode: false,
            isBookmarked: _bookmarks[key] ?? false,
            onTap: !hidden && widget.onWordSelected != null
                ? () => widget.onWordSelected!(item.word)
                : () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => DictionaryDetailPage(entry: entry))),
            showBookmarkAction: !hidden,
            showKanjiPopup: false,
            headerAction: IconButton(
              tooltip: hidden
                  ? context.l10n.dictionary_show_word
                  : context.l10n.dictionary_hide_word,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 40, minHeight: 32),
              visualDensity: VisualDensity.compact,
              color: context.palette.primary,
              iconSize: 20,
              icon: Icon(hidden
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined),
              onPressed: changeVisibility,
            ),
            onBookmarkTapped: hidden || _pendingBookmarks.contains(key)
                ? null
                : () => _toggleBookmark(key),
          ),
          if (widget.onWordSelected != null) DictionaryExamples(entry: entry)
        ]);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isShelf = _level == null && !_showingHidden;
    final title = _showingHidden
        ? l10n.dictionary_hidden_words
        : isShelf
            ? l10n.dictionary_title
            : _levelLabel(_level!);
    final backButton =
        isShelf ? null : BackButton(onPressed: () => _selectLevel(null));
    final body = FutureBuilder<void>(
      future: _hiddenReady,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return _RetryMessage(
            message: l10n.dictionary_visibility_failed,
            retry: () => setState(() {
              _hiddenReady = _loadHiddenWords();
            }),
          );
        }
        return _offlineBody();
      },
    );
    return PopScope(
      canPop: isShelf,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !isShelf) _selectLevel(null);
      },
      child: widget.onWordSelected != null
          ? Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(children: [
                    if (backButton != null) backButton,
                    Expanded(
                      child: Text(title, style: context.h5_700Style),
                    ),
                  ]),
                ),
                Expanded(child: body),
              ],
            )
          : Scaffold(
              backgroundColor: Palette.gray10,
              appBar: DefaultCommonAppbar(
                title: title,
                automaticallyImplyLeading: false,
                leading: backButton,
              ),
              bottomNavigationBar: const CommonBottomNavBar(),
              body: SafeArea(child: body),
            ),
    );
  }

  String _levelLabel(JLPTLevel level) => level == JLPTLevel.etc
      ? context.l10n.dictionary_level_unclassified
      : level.nameString;

  Widget _offlineBody() => FutureBuilder<int?>(
        future: _installed,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final l10n = context.l10n;
          if (snapshot.hasError) {
            return _RetryMessage(
              message: l10n.dictionary_offline_read_failed,
              retry: () => setState(() {
                _installed = _dictionary.offline.installedVersion();
              }),
            );
          }
          final version = snapshot.data;
          if (version == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: _dictionary.offline.isSupported
                    ? SizedBox(width: 280, child: _downloadControls())
                    : Text(l10n.dictionary_offline_unsupported),
              ),
            );
          }
          if (_showingHidden) return _buildHiddenWords();
          final level = _level;
          return level == null && version < OfflineDictionary.version
              ? Column(children: [
                  Padding(
                      padding: const EdgeInsets.all(16),
                      child: _downloadControls()),
                  Expanded(child: _buildShelf())
                ])
              : level == null
                  ? _buildShelf()
                  : _browse(level, version);
        },
      );

  Widget _downloadControls() => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CommonElevatedButton(
            text: context.l10n.dictionary_download,
            isLoading: _downloading,
            onPressed: _install,
          ),
          if (_downloadFailure case final failure?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(dictionaryFailureMessage(context, failure),
                  textAlign: TextAlign.center),
            ),
        ],
      );

  Widget _buildShelf() {
    const levels = [
      JLPTLevel.n5,
      JLPTLevel.n4,
      JLPTLevel.n3,
      JLPTLevel.n2,
      JLPTLevel.n1,
      JLPTLevel.etc,
    ];
    return GridView.builder(
      padding: const EdgeInsets.all(16),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 210,
        mainAxisExtent: 120,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
      ),
      itemCount: levels.length + 1,
      itemBuilder: (context, index) {
        final hidden = index == levels.length;
        final level = hidden ? null : levels[index];
        final color = hidden || level == JLPTLevel.etc
            ? Palette.gray70
            : context.palette.primary;
        return Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _selectLevel(level, hidden: hidden),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 9, color: color),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                            hidden
                                ? Icons.visibility_off_outlined
                                : Icons.book_rounded,
                            color: color),
                        const SizedBox(height: 8),
                        Text(
                          hidden
                              ? context.l10n.dictionary_hidden_words
                              : _levelLabel(level!),
                          style: context.h5_700Style,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildHiddenWords() {
    if (_hiddenWords.isEmpty) {
      return Center(child: Text(context.l10n.dictionary_hidden_words_empty));
    }
    final entries = _hiddenWords.values.toList(growable: false);
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: entries.length,
      itemBuilder: (context, index) =>
          _buildCard(context, entries[index], hidden: true),
    );
  }

  Widget _browse(JLPTLevel level, int version) {
    final query = _query;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: InlineSearchField(
          controller: _searchController,
          hintText: context.l10n.dictionary_search,
          onChanged: _findEntries,
        ),
      ),
      if (query.length >= 2 && widget.onWordSelected == null)
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Expanded(
                  child: TextButton.icon(
                      icon: const Icon(Icons.travel_explore),
                      label: Text(context.l10n.dictionary_semantic_search),
                      onPressed: _semanticResults != null
                          ? null
                          : () {
                              setState(() {
                                _semanticResults = _dictionary
                                    .semanticSearch(query, level)
                                    .then((rows) {
                                  if (mounted &&
                                      _query == query &&
                                      _level == level)
                                    unawaited(_loadBookmarkStates(rows));
                                  return rows;
                                });
                              });
                            })),
              if (_semanticResults != null)
                TextButton(
                    onPressed: () => setState(() => _semanticResults = null),
                    child: Text(context.l10n.dictionary_keyword_search)),
            ])),
      Expanded(
        child: _semanticResults != null
            ? FutureBuilder<List<Map<String, dynamic>>>(
                future: _semanticResults,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done)
                    return const Center(child: CircularProgressIndicator());
                  if (snapshot.hasError)
                    return Center(
                        child:
                            Text(context.l10n.dictionary_semantic_unavailable));
                  final rows = (snapshot.data ?? [])
                      .where((entry) =>
                          !_hiddenWords.containsKey(_entryKey(entry)))
                      .toList();
                  if (rows.isEmpty)
                    return Center(
                        child: Text(context.l10n.vocabulary_search_empty));
                  return ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: rows.length,
                      itemBuilder: (context, i) =>
                          _buildCard(context, rows[i]));
                })
            : _DictionaryEntries(
                key: ValueKey((query, level, version)),
                load: (offset) => _search(query, level, offset),
                hiddenKeys: _hiddenWords.keys.toSet(),
                buildCard: _buildCard,
                emptyMessage: query.isEmpty
                    ? context.l10n.dictionary_level_empty
                    : context.l10n.vocabulary_search_empty,
              ),
      ),
    ]);
  }
}

DictionaryBookmarkKey _entryKey(Map<String, dynamic> entry) =>
    dictionaryBookmarkKey(entry['jmdict'] as Map<String, dynamic>);

class _RetryMessage extends StatelessWidget {
  const _RetryMessage({required this.message, required this.retry});

  final String message;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            CommonOutlinedButton(
              isExpandedWidth: false,
              label: context.l10n.action_retry,
              onPressed: retry,
            ),
          ],
        ),
      ),
    );
  }
}

class _DictionaryEntries extends StatefulWidget {
  const _DictionaryEntries(
      {super.key,
      required this.load,
      required this.hiddenKeys,
      required this.buildCard,
      required this.emptyMessage});

  final Future<List<Map<String, dynamic>>> Function(int offset) load;
  final Set<DictionaryBookmarkKey> hiddenKeys;
  final Widget Function(BuildContext, Map<String, dynamic>) buildCard;
  final String emptyMessage;

  @override
  State<_DictionaryEntries> createState() => _DictionaryEntriesState();
}

class _DictionaryEntriesState extends State<_DictionaryEntries> {
  final _paging = AppPagingController<Map<String, dynamic>>();
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _paging.trigger(onLoadMore: _load);
  }

  @override
  void didUpdateWidget(covariant _DictionaryEntries oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (setEquals(widget.hiddenKeys, oldWidget.hiddenKeys)) return;
    final previous = _paging.itemList;
    if (previous == null) return;
    final visible = previous.where(_isVisible).toList();
    if (visible.length == previous.length) return;
    _paging.itemList =
        visible.isEmpty && _paging.nextPageKey != null ? null : visible;
  }

  bool _isVisible(Map<String, dynamic> entry) =>
      !widget.hiddenKeys.contains(_entryKey(entry));

  @override
  void dispose() {
    _paging.dispose();
    super.dispose();
  }

  Future<void> _load(int offset) async {
    if (_loading) return;
    _loading = true;
    try {
      var nextOffset = _paging.nextPageKey ?? offset;
      while (mounted) {
        final rows = await widget.load(nextOffset);
        if (!mounted) return;
        final visible = rows.where(_isVisible).toList();
        if (rows.length < OfflineDictionary.pageSize) {
          _paging.appendLastPage(visible);
          return;
        }
        nextOffset += OfflineDictionary.pageSize;
        if (visible.isNotEmpty) {
          _paging.appendPage(visible, nextOffset);
          return;
        }
      }
    } catch (error) {
      if (mounted) _paging.error = error;
    } finally {
      _loading = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return PagedListView<int, Map<String, dynamic>>(
      pagingController: _paging,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      builderDelegate: PagedChildBuilderDelegate(
        itemBuilder: (context, entry, index) =>
            widget.buildCard(context, entry),
        noItemsFoundIndicatorBuilder: (context) =>
            Center(child: Text(widget.emptyMessage)),
        firstPageErrorIndicatorBuilder: _retry,
        newPageErrorIndicatorBuilder: _retry,
      ),
    );
  }

  Widget _retry(BuildContext context) {
    final error = _paging.error;
    final message = error is DictionaryFailure
        ? dictionaryFailureMessage(context, error)
        : context.l10n.dictionary_offline_read_failed;
    return _RetryMessage(
        message: message, retry: _paging.retryLastFailedRequest);
  }
}
