abstract final class DiaryLengthLimit {
  static int maximum({required bool hasPremiumAccess}) =>
      hasPremiumAccess ? 1000 : 50;

  // Match the server's Unicode code point count, including supplementary kanji.
  static int count(String content) => content.runes.length;
}
