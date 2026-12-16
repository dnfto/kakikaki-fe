import 'dart:collection';
import 'dart:convert';
import 'dart:io';

/// Runs before dependency resolution on a fresh checkout. Never rewrites
/// feature files or silently overwrites a key from a different feature.
void mergeLocales(Directory root) {
  for (final locale in ['en', 'ko', 'ja']) {
    final sources = Directory('${root.path}/$locale')
        .listSync()
        .whereType<File>()
        .where((file) => file.path.endsWith('.arb'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    if (sources.isEmpty) throw StateError('No ARB sources for $locale');
    final merged = SplayTreeMap<String, dynamic>();
    for (final source in sources) {
      final entries =
          jsonDecode(source.readAsStringSync()) as Map<String, dynamic>;
      if (entries.remove('@@locale') != locale) {
        throw FormatException('Unexpected locale in ${source.path}');
      }
      for (final entry in entries.entries) {
        if (merged.containsKey(entry.key)) {
          throw FormatException('Duplicate key ${entry.key} in ${source.path}');
        }
        merged[entry.key] = entry.value;
      }
    }
    final output = File('${root.path}/$locale.arb');
    final contents = const JsonEncoder.withIndent('  ')
        .convert({'@@locale': locale, ...merged});
    if (!output.existsSync() || output.readAsStringSync() != contents) {
      output.writeAsStringSync(contents);
    }
  }
}

void main() => mergeLocales(Directory('lib/l10n'));
