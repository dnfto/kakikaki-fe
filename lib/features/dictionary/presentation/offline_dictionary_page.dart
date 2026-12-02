import 'package:flutter/material.dart';
import 'package:kakikaki/core/extension/context_extension.dart';
import 'package:kakikaki/features/dictionary/data/offline_dictionary.dart';
import 'package:url_launcher/url_launcher.dart';

class OfflineDictionaryPage extends StatefulWidget {
  const OfflineDictionaryPage({super.key});

  @override
  State<OfflineDictionaryPage> createState() => _OfflineDictionaryPageState();
}

class _OfflineDictionaryPageState extends State<OfflineDictionaryPage> {
  final _dictionary = OfflineDictionary();
  late Future<bool> _installed = _dictionary.isInstalled();
  Future<List<Map<String, dynamic>>>? _entries;
  bool _downloading = false;

  Future<void> _install() async {
    setState(() => _downloading = true);
    try {
      await _dictionary.install();
      if (mounted) {
        setState(() {
          _installed = Future.value(true);
          _entries = _dictionary.search('');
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
      appBar: AppBar(title: Text(l10n.dictionary_offline)),
      body: FutureBuilder<bool>(
        future: _installed,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) return Center(child: Text(l10n.error_generic));
          if (snapshot.data != true) {
            return Center(
              child: _downloading
                  ? const CircularProgressIndicator()
                  : FilledButton.icon(
                      onPressed: _install,
                      icon: const Icon(Icons.download),
                      label: Text(l10n.dictionary_download),
                    ),
            );
          }
          return SafeArea(
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: TextField(
                  decoration: InputDecoration(
                    labelText: l10n.dictionary_search,
                    prefixIcon: const Icon(Icons.search),
                  ),
                  onChanged: (query) {
                    setState(() => _entries = _dictionary.search(query));
                  },
                ),
              ),
              Expanded(
                child: FutureBuilder(
                  future: _entries ??= _dictionary.search(''),
                  builder: (context, data) {
                    if (data.hasError) {
                      return Center(child: Text(l10n.error_generic));
                    }
                    if (data.connectionState != ConnectionState.done) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final entries = data.data!;
                    if (entries.isEmpty) {
                      return Center(child: Text(l10n.admin_empty));
                    }

                    return ListView.builder(
                      itemCount: entries.length,
                      itemBuilder: (context, index) =>
                          _DictionaryEntry(entry: entries[index]),
                    );
                  },
                ),
              ),
            ]),
          );
        },
      ),
    );
  }
}

class _DictionaryEntry extends StatelessWidget {
  const _DictionaryEntry({required this.entry});
  final Map<String, dynamic> entry;

  @override
  Widget build(BuildContext context) {
    final jmdict = entry['jmdict'] as Map<String, dynamic>;
    final wiktionary = entry['wiktionary'] as Map<String, dynamic>;
    final pair = entry['tatoeba'] as Map<String, dynamic>;
    final japanese = pair['ja'] as Map<String, dynamic>;
    final korean = pair['ko'] as Map<String, dynamic>;
    return ExpansionTile(
      title: Text(jmdict['word'] as String),
      subtitle: Text("${jmdict['reading']} · ${wiktionary['gloss']}"),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(japanese['text'] as String),
        Text(korean['text'] as String),
        Wrap(
          children: [
            _sourceLink('JMdict · EDRDG',
                Uri.https('www.edrdg.org', '/edrdg/licence.html')),
            _sourceLink('한국어 위키낱말사전 · CC BY-SA 4.0',
                Uri.https('ko.wiktionary.org', "/wiki/${wiktionary['page']}")),
            for (final sentence in [japanese, korean])
              _sourceLink(
                  "Tatoeba · ${sentence['author']}",
                  Uri.https(
                      'tatoeba.org', "/en/sentences/show/${sentence['id']}")),
          ],
        ),
      ],
    );
  }

  Widget _sourceLink(String label, Uri uri) => TextButton(
        onPressed: () async {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        },
        child: Text(label),
      );
}
