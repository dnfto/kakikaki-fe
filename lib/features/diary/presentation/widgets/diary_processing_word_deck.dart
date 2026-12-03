import 'dart:async';

import 'package:flutter/material.dart';
import 'package:kakikaki/app/widget/skeleton/skeleton_loader.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/features/diary/data/source/diary_processing_vocabulary.dart';
import 'package:kakikaki/features/vocabulary/domain/model/vocabulary_entry.dart';
import 'package:kakikaki/features/vocabulary/presentation/widget/vocabulary_list_item_card.dart';

class DiaryProcessingWordDeck extends StatefulWidget {
  const DiaryProcessingWordDeck({
    super.key,
    this.load = loadDiaryProcessingVocabulary,
    this.loadRandom = loadRandomDiaryProcessingVocabulary,
  });

  final Future<DiaryProcessingVocabulary> Function() load;
  final Future<DiaryProcessingVocabulary> Function() loadRandom;

  @override
  State<DiaryProcessingWordDeck> createState() =>
      _DiaryProcessingWordDeckState();
}

class _DiaryProcessingWordDeckState extends State<DiaryProcessingWordDeck> {
  static const _displayDuration = Duration(seconds: 3);

  DiaryProcessingVocabulary? _deck;
  Timer? _timer;
  var _index = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final deck = await _loadDeck(widget.load);
    if (mounted) _showDeck(deck);
  }

  Future<DiaryProcessingVocabulary> _loadDeck(
    Future<DiaryProcessingVocabulary> Function() loader,
  ) async {
    try {
      return await loader();
    } catch (_) {
      return (words: const <VocabularyEntry>[], bookmarked: false);
    }
  }

  void _showDeck(DiaryProcessingVocabulary deck) {
    setState(() {
      _deck = deck;
      _index = 0;
    });
    if (deck.words.isNotEmpty && (deck.bookmarked || deck.words.length > 1)) {
      _scheduleNext(deck);
    }
  }

  void _scheduleNext(DiaryProcessingVocabulary deck) {
    // Load the dictionary while the last bookmark is still on screen.
    final randomDeck = deck.bookmarked && _index == deck.words.length - 1
        ? _loadDeck(widget.loadRandom)
        : null;
    _timer = Timer(_displayDuration, () async {
      if (randomDeck != null) {
        final next = await randomDeck;
        if (mounted && next.words.isNotEmpty) _showDeck(next);
        return;
      }
      setState(() => _index = (_index + 1) % deck.words.length);
      _scheduleNext(deck);
    });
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
                      key: ValueKey((deck!.bookmarked, _index)),
                      item: item,
                      isSelected: false,
                      isSelectionMode: false,
                      isReadOnly: true,
                      isBookmarked: deck.bookmarked,
                      showLevel: item.level != JLPTLevel.etc,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
