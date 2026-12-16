import 'dart:io';

import 'merge_l10n.dart' as l10n;

/// Bootstrap with the SDK alone. Flutter generates localization code
/// during pub get and needs the merged template to exist at that point.
Future<void> main(List<String> args) async {
  l10n.mergeLocales(Directory('lib/l10n'));
  await _run('flutter', ['pub', 'get', ...args]);
  await _run('flutter', ['gen-l10n']);
  await _run(
      'dart', ['run', 'build_runner', 'build', '--delete-conflicting-outputs']);
}

Future<void> _run(String command, List<String> arguments) async {
  final process = await Process.start(command, arguments,
      mode: ProcessStartMode.inheritStdio, runInShell: Platform.isWindows);
  final code = await process.exitCode;
  if (code != 0) exit(code);
}
