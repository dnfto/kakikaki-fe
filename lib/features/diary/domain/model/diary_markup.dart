/// Older responses sometimes put bare brackets in both the plain and
/// annotated correction. Clean both before comparing or highlighting them.
final _bareJapanese = RegExp(
  r'(?:\[ *([\p{Script=Han}々〆ぁ-ゖァ-ヺー0-9０-９]+) *\]|［ *([\p{Script=Han}々〆ぁ-ゖァ-ヺー0-9０-９]+) *］)'
  r'(?:[ \t]*[（(][ \t]*[）)])?(?![ \t]*[(（])',
  unicode: true,
);

final _japaneseLetter = RegExp(r'[\p{Script=Han}ぁ-ゖァ-ヺ]', unicode: true);

String cleanDiaryMarkup(String value, String source) {
  if (!value.contains('[') && !value.contains('［')) return value;
  return value.replaceAllMapped(_bareJapanese, (match) {
    final token = match.group(0)!;
    final base = match.group(1) ?? match.group(2)!;
    return source.contains(token) || !_japaneseLetter.hasMatch(base)
        ? token
        : base;
  });
}
