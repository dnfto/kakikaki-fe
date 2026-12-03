import 'package:flutter/material.dart';
import 'package:kakikaki/app/constants/palette.dart';
import 'package:kakikaki/app/widget/view/common_appbar.dart';
import 'package:kakikaki/app/widget/view/progress_indicator.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/features/diary/domain/model/diary_feedback_result.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_repository.dart';
import 'package:kakikaki/features/diary/presentation/page/diary_feedback_page.dart';

class SharedDiaryFeedbackPage extends StatefulWidget {
  const SharedDiaryFeedbackPage({super.key, required this.diaryId});

  final String diaryId;

  @override
  State<SharedDiaryFeedbackPage> createState() =>
      _SharedDiaryFeedbackPageState();
}

class _SharedDiaryFeedbackPageState extends State<SharedDiaryFeedbackPage> {
  late final _feedback =
      getIt<DiaryRepository>().getSharedDiaryFeedback(widget.diaryId);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<DiaryFeedbackResult?>(
      future: _feedback,
      builder: (context, snapshot) {
        if (snapshot.data case final feedback?) {
          return DiaryFeedbackPage(result: feedback, readOnly: true);
        }
        return Scaffold(
          backgroundColor: Palette.gray10,
          appBar: DefaultCommonAppbar(title: context.l10n.feedback),
          body: Center(
            child: snapshot.connectionState != ConnectionState.done
                ? const DefaultCircularProgressIndicator()
                : Text(context.l10n.shared_diary_load_failed),
          ),
        );
      },
    );
  }
}
