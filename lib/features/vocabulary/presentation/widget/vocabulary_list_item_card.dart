import 'package:flutter/material.dart';
import 'package:kakikaki/app/constants/palette.dart';
import 'package:kakikaki/app/widget/view/common_chip.dart';
import 'package:kakikaki/app/widget/text/ruby_text.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/features/vocabulary/domain/model/vocabulary_entry.dart';

import 'package:kakikaki/features/vocabulary/domain/enum/vocabulary_type.dart';

class VocabularyListItemCard extends StatelessWidget {
  const VocabularyListItemCard({
    super.key,
    required this.item,
    required this.isSelected,
    required this.isSelectionMode,
    this.folderName,
    this.isBookmarked = true,
    this.showLevel = true,
    this.isReadOnly = false,
    this.headerAction,
    this.showBookmarkAction = true,
    this.showKanjiPopup = true,
    this.onTap,
    this.onLongPress,
    this.onBookmarkTapped,
    this.onCheckTapped,
  });

  final VocabularyEntry item;
  final bool isSelected;
  final bool isSelectionMode;
  final String? folderName;
  final bool isBookmarked;
  final bool showLevel;
  final bool isReadOnly;
  final Widget? headerAction;
  final bool showBookmarkAction;
  final bool showKanjiPopup;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onBookmarkTapped;
  final VoidCallback? onCheckTapped;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: isReadOnly ? null : onTap,
        onLongPress: isReadOnly ? null : onLongPress,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isSelected
                ? context.palette.primary.withExactOpacity(0.1)
                : Colors.white,
            borderRadius: BorderRadius.circular(12),
          ),
          foregroundDecoration: isSelected
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: context.palette.primary, width: 2),
                )
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (folderName case final name?) ...[
                    CommonChip(label: name, icon: Icons.folder_rounded),
                    const SizedBox(width: 6),
                  ],
                  CommonChip(label: item.type.label(context)),
                  if (showLevel) ...[
                    const SizedBox(width: 6),
                    CommonChip(label: item.level.nameString),
                  ],
                  const Spacer(),
                  if (!isReadOnly && !isSelectionMode && headerAction != null)
                    headerAction!,
                  if (isReadOnly) ...[
                    if (isBookmarked)
                      Icon(
                        Icons.bookmark,
                        color: context.palette.primary,
                        size: 20,
                        semanticLabel: context.l10n.dictionary_bookmarked,
                      ),
                  ] else if (isSelectionMode)
                    _cardAction(
                      icon: Icons.check_rounded,
                      color: isSelected
                          ? context.palette.primary
                          : Colors.grey.shade400,
                      onPressed: onCheckTapped,
                    )
                  else if (showBookmarkAction)
                    _cardAction(
                      tooltip: isBookmarked
                          ? context.l10n.vocabulary_delete_title
                          : context.l10n.dictionary_bookmark_add,
                      onPressed: onBookmarkTapped,
                      icon:
                          isBookmarked ? Icons.bookmark : Icons.bookmark_border,
                      color: context.palette.primary,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              RubyText(
                text: item.ruby ?? item.word,
                baseStyle: context.h3_700Style,
                usePopup: !isReadOnly && showKanjiPopup,
              ),
              if (item.meaningTranslated.isNotEmpty) ...[
                const SizedBox(height: 8),
                RubyText(
                  text: item.meaningTranslated,
                  baseStyle:
                      context.h6_400Style.copyWith(color: Palette.gray70),
                  usePopup: !isReadOnly && showKanjiPopup,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _cardAction({
    required IconData icon,
    required Color color,
    required VoidCallback? onPressed,
    String? tooltip,
  }) {
    return IconButton(
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 40, minHeight: 32),
      visualDensity: VisualDensity.compact,
      iconSize: 20,
      onPressed: onPressed,
      tooltip: tooltip,
      icon: Icon(icon),
      color: color,
    );
  }
}
