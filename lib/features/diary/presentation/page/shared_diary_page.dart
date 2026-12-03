import 'package:flutter/material.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:kakikaki/app/constants/palette.dart';
import 'package:kakikaki/app/widget/button/common_outlined_button.dart';
import 'package:kakikaki/app/widget/view/common_appbar.dart';
import 'package:kakikaki/app/widget/view/empty_state_widget.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/features/diary/domain/model/shared_diary.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_repository.dart';
import 'package:kakikaki/features/diary/presentation/widgets/shared_diary_card.dart';

class SharedDiaryPage extends StatefulWidget {
  const SharedDiaryPage({super.key});

  @override
  State<SharedDiaryPage> createState() => _SharedDiaryPageState();
}

class _SharedDiaryPageState extends State<SharedDiaryPage> {
  final _paging = PagingController<int, SharedDiary>(firstPageKey: 0);
  var _generation = 0;

  @override
  void initState() {
    super.initState();
    _paging.addPageRequestListener(_load);
  }

  Future<void> _load(int offset) async {
    final generation = _generation;
    try {
      final previous = _paging.itemList;
      final entries = await getIt<DiaryRepository>().getSharedDiaries(
        before: offset == 0 ? null : previous!.last,
      );
      if (!mounted || generation != _generation) return;
      if (entries.length < 20) {
        _paging.appendLastPage(entries);
      } else {
        _paging.appendPage(entries, offset + entries.length);
      }
    } catch (error) {
      if (mounted && generation == _generation) _paging.error = error;
    }
  }

  @override
  void dispose() {
    _paging.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      backgroundColor: Palette.gray10,
      appBar: DefaultCommonAppbar(title: l10n.shared_diary_title),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            _generation++;
            _paging.refresh();
          },
          child: PagedListView<int, SharedDiary>(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            pagingController: _paging,
            builderDelegate: PagedChildBuilderDelegate(
              itemBuilder: (context, entry, _) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: SharedDiaryCard(entry: entry),
              ),
              noItemsFoundIndicatorBuilder: (_) => EmptyStateWidget(
                icon: Icons.book_outlined,
                text: l10n.shared_diary_empty,
                shrinkWrap: true,
              ),
              firstPageErrorIndicatorBuilder: _retry,
              newPageErrorIndicatorBuilder: _retry,
            ),
          ),
        ),
      ),
    );
  }

  Widget _retry(BuildContext context) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(context.l10n.shared_diary_load_failed),
          const SizedBox(height: 8),
          CommonOutlinedButton(
            label: context.l10n.action_retry,
            onPressed: _paging.retryLastFailedRequest,
          ),
        ]),
      );
}
