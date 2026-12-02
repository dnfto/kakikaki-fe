import 'dart:async';

import 'package:flutter/material.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:kakikaki/app/widget/button/common_outlined_button.dart';
import 'package:kakikaki/core/base/pagination/app_paging_controller.dart';
import 'package:kakikaki/features/dictionary/data/offline_dictionary.dart';
import 'package:kakikaki/app/widget/input/inline_search_field.dart';
import 'package:kakikaki/core/extension/context_extension.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_lookup.dart';
import 'package:kakikaki/features/dictionary/presentation/dictionary_entry.dart';

class OfflineDictionaryPage extends StatefulWidget {
  const OfflineDictionaryPage({super.key});

  @override
  State<OfflineDictionaryPage> createState() => _OfflineDictionaryPageState();
}

class _OfflineDictionaryPageState extends State<OfflineDictionaryPage> {
  final _dictionary = DictionaryLookup();
  late Future<int?> _installed = _dictionary.offline.installedVersion();
  bool _downloading = false;
  bool _useInstalledPilot = true;
  Timer? _searchDelay;
  String _query = '';

  @override
  void dispose() {
    _searchDelay?.cancel();
    super.dispose();
  }

  void _findEntries(String query, {required bool useOfflinePack}) {
    _searchDelay?.cancel();
    if (_query == query.trim()) return;
    _searchDelay = Timer(Duration(milliseconds: useOfflinePack ? 0 : 250), () {
      setState(() => _query = query.trim());
    });
  }

  Future<void> _install() async {
    setState(() => _downloading = true);
    try {
      await _dictionary.offline.install();
      if (mounted) {
        setState(() {
          _installed = Future.value(OfflineDictionary.version);
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.dictionary_download_failed)),
        );
      }
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.dictionary_title)),
      body: FutureBuilder<int?>(
        future: _installed,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) return Center(child: Text(l10n.error_generic));
          final hasPilot = snapshot.data == 1;
          final installed = snapshot.data == OfflineDictionary.version ||
              (hasPilot && _useInstalledPilot);
          final query = _query;
          return SafeArea(
            child: Column(children: [
              if (hasPilot)
                TextButton(
                  onPressed: () => setState(() {
                    _useInstalledPilot = !_useInstalledPilot;
                  }),
                  child: Text(installed
                      ? l10n.dictionary_switch_online
                      : l10n.dictionary_offline),
                )
              else if (installed)
                Text(l10n.dictionary_offline),
              if (_dictionary.offline.isSupported &&
                  snapshot.data != OfflineDictionary.version)
                TextButton.icon(
                  onPressed: _downloading ? null : _install,
                  icon: const Icon(Icons.download),
                  label: Text(l10n.dictionary_download),
                ),
              if (_downloading) const LinearProgressIndicator(),
              Padding(
                padding: const EdgeInsets.all(16),
                child: InlineSearchField(
                  hintText: l10n.dictionary_search,
                  onChanged: (query) =>
                      _findEntries(query, useOfflinePack: installed),
                ),
              ),
              Expanded(
                child: _DictionaryEntries(
                  key: ValueKey((query, snapshot.data, installed)),
                  load: (offset) => _dictionary.search(query,
                      useOfflinePack: installed, offset: offset),
                ),
              ),
            ]),
          );
        },
      ),
    );
  }
}

class _DictionaryEntries extends StatefulWidget {
  const _DictionaryEntries({super.key, required this.load});

  final Future<List<Map<String, dynamic>>> Function(int offset) load;

  @override
  State<_DictionaryEntries> createState() => _DictionaryEntriesState();
}

class _DictionaryEntriesState extends State<_DictionaryEntries> {
  final _paging = AppPagingController<Map<String, dynamic>>();

  @override
  void initState() {
    super.initState();
    _paging.trigger(onLoadMore: _load);
  }

  @override
  void dispose() {
    _paging.dispose();
    super.dispose();
  }

  Future<void> _load(int offset) async {
    try {
      final rows = await widget.load(offset);
      if (!mounted) return;
      if (rows.length < OfflineDictionary.pageSize) {
        _paging.appendLastPage(rows);
      } else {
        _paging.appendPage(rows, offset + OfflineDictionary.pageSize);
      }
    } catch (error) {
      if (mounted) _paging.error = error;
    }
  }

  @override
  Widget build(BuildContext context) {
    return PagedListView<int, Map<String, dynamic>>(
      pagingController: _paging,
      builderDelegate: PagedChildBuilderDelegate(
        itemBuilder: (context, entry, index) => DictionaryEntry(entry: entry),
        noItemsFoundIndicatorBuilder: (context) =>
            Center(child: Text(context.l10n.admin_empty)),
        firstPageErrorIndicatorBuilder: _retry,
        newPageErrorIndicatorBuilder: _retry,
      ),
    );
  }

  Widget _retry(BuildContext context) => Center(
        child: CommonOutlinedButton(
          isExpandedWidth: false,
          label: context.l10n.action_retry,
          onPressed: _paging.retryLastFailedRequest,
        ),
      );
}
