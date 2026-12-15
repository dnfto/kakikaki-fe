import 'package:flutter/widgets.dart';
import 'package:kakikaki/core/extension/context_extension.dart';
import 'package:kakikaki/features/mock_exam/domain/mock_exam.dart';

/// Keep legacy score records distinct from the revised question sets.
String mockExamRoundLabel(BuildContext context, int round) => round >
        MockExam.revisedRoundOffset
    ? context.l10n.mock_exam_revised_round(round - MockExam.revisedRoundOffset)
    : context.l10n.mock_exam_round(round);
