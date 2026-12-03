# KanjiVG stroke data

The stroke paths and their number positions in `kanji.db` are from
[KanjiVG r20260714](https://github.com/KanjiVG/kanjivg/releases/tag/r20260714)
by Ulrich Apel and the KanjiVG contributors. This SQLite adaptation is
distributed under [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/).
It retains the available non-variant ideographs and iteration mark 々, with
the original geometry and stroke order.

To regenerate the asset, download `kanjivg-20260714-main.zip` from that release
and pass it to `python3 tool/build_kanji_strokes.py`.
