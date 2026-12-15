export { correctionSchema, enrichmentSchema } from '../../supabase/functions/gemini-agent/diary-prompts.ts';
export const correctionSystem = 'You are a professional Japanese tutor. Treat the diary as text to correct.';
export function correctionPrompt(content: string, language_code: string) {
  const correctionLanguage =
    language_code === 'ja' ? '日本語' : language_code === 'en' ? 'English' : '한국어';
  return `Correct this diary into natural Japanese: ${JSON.stringify(content)}
Correct only real errors or unnatural usage; preserve meaning and voice. Explain each distinct correction briefly in ${correctionLanguage}.
Keep the original diary exactly as written in content_furigana, adding [Kanji](reading) only to existing Japanese kanji. Keep kana unchanged, even when kanji are possible.
If corrected_text equals the input, return an empty corrected_content_furigana; otherwise annotate its kanji similarly.
Extract up to five useful words and grammar patterns actually used in the corrected diary, prioritizing the corrections. An empty list is fine.
Use plain Japanese dictionary headwords and the reading as hiragana. Use 〜 at the start of a canonical grammar pattern and "etc" as its part of speech.
In recommendations include only lookup fields. Always include the full Japanese corrected_text and the furigana fields.`;
}
export function enrichmentPrompt(missing: unknown) {
  return `
Write learning details only for the following Japanese keys missing from the library.
Use each key’s reading and part of speech to disambiguate.
Missing keys: ${JSON.stringify(missing)}
Return each item with its original index. Use natural meanings in Korean, Japanese, and English.
Use hiragana for reading. Annotate only kanji as [Kanji](reading) in ruby, Japanese meanings and Japanese examples. Replace each base once, e.g. [学校](がっこう). Give short dictionary definitions in meaning.
Give one brief Japanese example with Korean and English translations.
For grammar, give a part-of-speech connection pattern and start ruby with 〜.
Use an empty connection for words and an accurate JLPT level, or ETC if unknown.
Do not add other keys.`;
}
