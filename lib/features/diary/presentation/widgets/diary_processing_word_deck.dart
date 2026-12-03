import 'dart:async';

import 'package:flutter/material.dart';
import 'package:kakikaki/app/widget/skeleton/skeleton_loader.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/features/diary/data/source/diary_processing_vocabulary.dart';
import 'package:kakikaki/features/vocabulary/presentation/widget/vocabulary_list_item_card.dart';

class DiaryProcessingWordDeck extends StatefulWidget {
  const DiaryProcessingWordDeck({
    super.key,
    this.load = loadDiaryProcessingVocabulary,
  });

  final Future<DiaryProcessingVocabulary> Function() load;

  @override
  State<DiaryProcessingWordDeck> createState() =>
      _DiaryProcessingWordDeckState();
}

class _DiaryProcessingWordDeckState extends State<DiaryProcessingWordDeck> {
  DiaryProcessingVocabulary? _deck;
  Timer? _timer;
  var _index = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    DiaryProcessingVocabulary deck;
    try {
      deck = await widget.load();
    } catch (_) {
      deck = (words: const [], bookmarked: false);
    }
    if (!mounted) return;
    setState(() => _deck = deck);
    if (deck.words.length > 1) {
      _timer = Timer.periodic(const Duration(seconds: 3), (_) {
        setState(() => _index = (_index + 1) % deck.words.length);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final deck = _deck;
    if (deck?.words.isEmpty ?? false) return const SizedBox.shrink();
    final item = deck?.words[_index];
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 340),
      child: Stack(
        children: [
          Positioned(
            left: 16,
            right: 16,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: context.palette.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const SizedBox(height: 84),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.12),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
              child: item == null
                  ? const SkeletonImage(
                      width: double.infinity,
                      height: 112,
                    )
                  : VocabularyListItemCard(
                      key: ValueKey(_index),
                      item: item,
                      isSelected: false,
                      isSelectionMode: false,
                      isReadOnly: true,
                      isBookmarked: deck!.bookmarked,
                      showLevel: item.level != JLPTLevel.etc,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
