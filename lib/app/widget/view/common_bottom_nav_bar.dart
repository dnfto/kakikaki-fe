import 'package:kakikaki/app/constants/constants.dart';
import 'package:kakikaki/app/router/router.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/features/study/presentation/bloc/study_bloc.dart';
import 'package:kakikaki/features/study/presentation/bloc/study_event.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class CommonBottomNavBar extends StatelessWidget {
  const CommonBottomNavBar({super.key});

  int _getCurrentIndex(BuildContext context) {
    final path = GoRouterState.of(context).uri.path;

    if (path == '/home' || path == '/') {
      return 0;
    }
    if (path == '/dictionary') {
      return 1;
    }
    if (path.startsWith('/vocabulary') || path.startsWith('/word')) {
      return 2;
    }
    if (path.startsWith('/study')) {
      return 3;
    }
    if (path.startsWith('/my')) {
      return 4;
    }

    return 0;
  }

  /// 바텀 탭 = 해당 섹션의 **첫 화면**. 동일 경로(`/study`, `/home`)는 BLoC 상태도 초기화합니다.
  void _onTap(BuildContext context, int index) {
    switch (index) {
      case 0:
        const HomeRoute().go(context);
        break;
      case 1:
        const DictionaryRoute().go(context);
        break;
      case 2:
        const VocabularyRoute().go(context);
        break;
      case 3:
        const StudyRoute().go(context);
        getIt<StudyBloc>().add(const StudyEvent.goToFolderSelection());
        break;
      case 4:
        const MyPageRoute().go(context);
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentIndex = _getCurrentIndex(context);

    return Container(
      padding: EdgeInsets.all(context.screenWidth * 0.05),
      color: context.palette.surface,
      child: Row(
        children: [
          for (final (index, icon, label) in [
            (0, Icons.home, context.l10n.home_nav_home),
            (1, Icons.book_rounded, context.l10n.dictionary_title),
            (2, Icons.bookmark, context.l10n.home_nav_vocabulary),
            (3, Icons.menu_book_rounded, context.l10n.home_nav_study),
            (4, Icons.person_4_rounded, context.l10n.home_nav_my),
          ])
            Expanded(
              child: _NavItem(
                icon: icon,
                label: label,
                selected: currentIndex == index,
                onTap: () => _onTap(context, index),
              ),
            ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    this.selected = false,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? context.palette.primary
        : context.isDarkMode
            ? context.palette.onSurface
            : Palette.gray50;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.h7_700Style.copyWith(color: color),
          ),
        ],
      ),
    );
  }
}
