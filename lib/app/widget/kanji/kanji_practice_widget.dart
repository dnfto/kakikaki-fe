import 'package:flutter/material.dart';
import 'package:path_parsing/path_parsing.dart';
import 'package:xml/xml.dart';
import 'package:kakikaki/app/constants/constants.dart';
import 'package:kakikaki/app/widget/image/common_icon.dart';
import 'package:kakikaki/core/error/error_reporter.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/core/utils/kanji_db_helper.dart';

class KanjiPracticeWidget extends StatefulWidget {
  const KanjiPracticeWidget({
    super.key,
    required this.kanji,
  });

  final String kanji;

  @override
  State<KanjiPracticeWidget> createState() => _KanjiPracticeWidgetState();
}

class _KanjiPracticeWidgetState extends State<KanjiPracticeWidget>
    with TickerProviderStateMixin {
  List<Path> _kanjiPaths = [];
  List<_StrokeNumberMarker> _strokeMarkers = [];
  bool _isLoadingKanji = false;
  String? _kanjiError;
  AnimationController? _animationController;
  final List<List<Offset>> _strokes = [];
  List<Offset> _current = [];
  String _currentKanji = ''; // 실제로 로드 중인 한자 (첫 글자만)
  static final Map<String, List<Path>> _pathCache = {};
  static final Map<String, List<_StrokeNumberMarker>> _markerCache = {};

  @override
  void initState() {
    super.initState();
    // 여러 글자가 전달될 경우 첫 번째 한자만 추출
    _currentKanji = _extractFirstKanji(widget.kanji);
    _loadKanjiPaths(_currentKanji);
  }

  /// 여러 글자 중 첫 번째 한자만 추출
  String _extractFirstKanji(String input) =>
      KanjiDbHelper.ideographPattern.firstMatch(input)?.group(0) ?? input;

  @override
  void didUpdateWidget(covariant KanjiPracticeWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextKanji = _extractFirstKanji(widget.kanji);
    if (_currentKanji == nextKanji) return;
    _currentKanji = nextKanji;
    _strokes.clear();
    _current = [];
    _loadKanjiPaths(nextKanji);
  }

  @override
  void dispose() {
    _animationController?.dispose();
    super.dispose();
  }

  Future<void> _loadKanjiPaths(String kanji) async {
    _animationController?.dispose();
    _animationController = null;
    if (_pathCache[kanji] case final paths?) {
      _showStrokeData(paths, _markerCache[kanji] ?? const []);
      return;
    }

    setState(() {
      _isLoadingKanji = true;
      _kanjiError = null;
    });

    try {
      final svgData = await KanjiDbHelper.getSvgData(kanji);
      if (!mounted || kanji != _currentKanji) return;
      if (svgData == null || svgData.isEmpty) {
        setState(() {
          _isLoadingKanji = false;
          _kanjiError = context.l10n.kanji_error_no_data(kanji);
        });
        return;
      }
      final document = XmlDocument.parse(svgData);
      final paths = <MapEntry<int, Path>>[];
      final markers = <_StrokeNumberMarker>[];

      final strokeIdRegex = RegExp(r'-s(\d+)$');
      for (final pathElement in document.findAllElements('path')) {
        final idAttr = pathElement.getAttribute('id');
        final dAttr = pathElement.getAttribute('d');
        if (idAttr == null || dAttr == null) continue;

        final match = strokeIdRegex.firstMatch(idAttr);
        if (match == null) continue;

        final strokeNum = int.tryParse(match.group(1)!);
        if (strokeNum == null) continue;

        try {
          final stroke = _StrokePath();
          writeSvgPathDataToPath(dAttr, stroke);
          if (stroke.path.computeMetrics().isNotEmpty) {
            paths.add(MapEntry(strokeNum, stroke.path));
          }
        } catch (e, stackTrace) {
          ErrorReporter.ignoreExpected(e,
              stackTrace: stackTrace, context: 'Kanji path parse failure');
        }
      }

      final matrixRegex = RegExp(
          r'matrix\(\s*[-\d.]+\s+[-\d.]+\s+[-\d.]+\s+[-\d.]+\s+([-\d.]+)\s+([-\d.]+)\s*\)');
      for (final textElement in document.findAllElements('text')) {
        final number = int.tryParse(textElement.innerText.trim());
        if (number == null) continue;

        double? x, y;
        final transform = textElement.getAttribute('transform') ?? '';
        final m = matrixRegex.firstMatch(transform);
        if (m != null) {
          x = double.tryParse(m.group(1)!);
          y = double.tryParse(m.group(2)!);
        } else {
          x = double.tryParse(textElement.getAttribute('x') ?? '');
          y = double.tryParse(textElement.getAttribute('y') ?? '');
        }

        if (x != null && y != null) {
          markers
              .add(_StrokeNumberMarker(number: number, position: Offset(x, y)));
        }
      }

      paths.sort((a, b) => a.key.compareTo(b.key));
      markers.sort((a, b) => a.number.compareTo(b.number));
      final sortedPaths = paths.map((e) => e.value).toList();
      if (sortedPaths.isEmpty) {
        throw const FormatException('Missing SVG strokes');
      }

      _pathCache[kanji] = sortedPaths;
      _markerCache[kanji] = markers;

      _showStrokeData(sortedPaths, markers);
    } catch (e, stackTrace) {
      await ErrorReporter.report(e,
          stackTrace: stackTrace, context: 'KanjiVG stroke loading failure');
      if (!mounted || kanji != _currentKanji) return;
      setState(() {
        _isLoadingKanji = false;
        _kanjiError = context.l10n.kanji_error_load_failed(kanji);
      });
    }
  }

  void _showStrokeData(
    List<Path> paths,
    List<_StrokeNumberMarker> markers,
  ) {
    final controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: paths.length * 400),
    );
    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) setState(() {});
    });
    setState(() {
      _kanjiError = null;
      _kanjiPaths = paths;
      _strokeMarkers = markers;
      _isLoadingKanji = false;
      _animationController = controller;
    });
  }

  void _togglePlayback(AnimationController controller) {
    setState(() {
      if (controller.isAnimating) {
        controller.stop();
      } else {
        controller.forward(from: controller.isCompleted ? 0 : null);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = _animationController;
    final isPlaying = controller?.isAnimating ?? false;
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: double.infinity,
          height: context.screenHeight * 0.33,
          decoration: BoxDecoration(
            color: Palette.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Palette.gray30),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              return GestureDetector(
                onVerticalDragStart: (_) {},
                onHorizontalDragStart: (_) {},
                onTapDown: (_) {},
                onTap: () {},
                behavior: HitTestBehavior.opaque,
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (event) {
                    if (event.localPosition.dx < 0 ||
                        event.localPosition.dx > constraints.maxWidth ||
                        event.localPosition.dy < 0 ||
                        event.localPosition.dy > constraints.maxHeight) {
                      return;
                    }
                    setState(() => _current = [event.localPosition]);
                  },
                  onPointerMove: (event) {
                    final clampedX =
                        event.localPosition.dx.clamp(0.0, constraints.maxWidth);
                    final clampedY = event.localPosition.dy
                        .clamp(0.0, constraints.maxHeight);
                    setState(() => _current.add(Offset(clampedX, clampedY)));
                  },
                  onPointerUp: (_) {
                    if (_current.isEmpty) return;
                    setState(() {
                      _strokes.add(_current);
                      _current = [];
                    });
                  },
                  onPointerCancel: (_) => setState(() => _current = []),
                  child: Stack(
                    children: [
                      Positioned.fill(child: _buildKanjiLayer(context)),
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _PracticePainter(
                            strokes: _strokes,
                            current: _current,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: isPlaying
                    ? l10n.kanji_practice_pause
                    : l10n.kanji_practice_play,
                icon: Icon(isPlaying ? Icons.pause : Icons.play_arrow),
                onPressed: controller == null
                    ? null
                    : () => _togglePlayback(controller),
                iconSize: 28,
                color: context.palette.primary,
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: l10n.kanji_practice_clear,
                icon: CommonIcon(IconPath.eraser,
                    colorFilter: CommonIcon.fillColor(Palette.gray60)),
                onPressed: () => setState(() {
                  _strokes.clear();
                  _current = [];
                }),
                iconSize: 24,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildKanjiLayer(BuildContext context) {
    if (_isLoadingKanji) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }

    if (_kanjiError != null ||
        _kanjiPaths.isEmpty ||
        _animationController == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                _currentKanji,
                style: context.h2_700Style.copyWith(color: Palette.gray20),
                textAlign: TextAlign.center,
              ),
              if (widget.kanji != _currentKanji) ...[
                const SizedBox(height: 4),
                Text(
                  '(전체: ${widget.kanji})',
                  style: context.h8_400Style.copyWith(color: Palette.gray40),
                  textAlign: TextAlign.center,
                ),
              ],
              if (_kanjiError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _kanjiError!,
                  style: context.h7_400Style.copyWith(color: Palette.gray50),
                  textAlign: TextAlign.center,
                ),
              ]
            ],
          ),
        ),
      );
    }

    return AnimatedBuilder(
      animation: _animationController!,
      builder: (context, child) {
        return CustomPaint(
          painter: _KanjiAnimationPainter(
            paths: _kanjiPaths,
            strokeMarkers: _strokeMarkers,
            progress: _animationController!.value,
            totalStrokes: _kanjiPaths.length,
            primaryColor: context.palette.primary,
          ),
          size: Size.infinite,
        );
      },
    );
  }
}

class _KanjiAnimationPainter extends CustomPainter {
  _KanjiAnimationPainter({
    required this.paths,
    required this.strokeMarkers,
    required this.progress,
    required this.totalStrokes,
    required this.primaryColor,
  });

  final List<Path> paths;
  final List<_StrokeNumberMarker> strokeMarkers;
  final double progress;
  final int totalStrokes;
  final Color primaryColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (paths.isEmpty) return;

    final bounds = _getBounds(paths);
    final scale = _calculateScale(bounds, size);
    final offset = _calculateOffset(bounds, size, scale);

    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    canvas.scale(scale);

    final currentStrokeIndex = (progress * totalStrokes).floor();
    final currentStrokeProgress =
        (progress * totalStrokes) - currentStrokeIndex;

    final completedPaint = Paint()
      ..color = primaryColor.withExactOpacity(0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    for (int i = 0; i < currentStrokeIndex && i < paths.length; i++) {
      canvas.drawPath(paths[i], completedPaint);
    }

    if (currentStrokeIndex < paths.length && currentStrokeProgress > 0) {
      final currentPath = paths[currentStrokeIndex];
      final metrics = currentPath.computeMetrics().firstOrNull;
      if (metrics != null) {
        final currentPaint = Paint()
          ..color = primaryColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;

        final pathToDraw = Path();
        pathToDraw.addPath(currentPath, Offset.zero);
        final pathMetrics = pathToDraw.computeMetrics().firstOrNull;
        if (pathMetrics != null) {
          final length = pathMetrics.length;
          final extractedPath =
              pathMetrics.extractPath(0, length * currentStrokeProgress);
          canvas.drawPath(extractedPath, currentPaint);
        }
      }
    }

    final hintPaint = Paint()
      ..color = primaryColor.withExactOpacity(0.3)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    for (int i = currentStrokeIndex; i < paths.length; i++) {
      canvas.drawPath(paths[i], hintPaint);
    }

    final numberStyle =
        Fonts.h9_500.copyWith(color: primaryColor.withExactOpacity(0.85));
    for (final marker in strokeMarkers) {
      final tp = TextPainter(
        text: TextSpan(text: marker.number.toString(), style: numberStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, marker.position);
    }

    canvas.restore();
  }

  Rect _getBounds(List<Path> paths) {
    if (paths.isEmpty) return Rect.zero;
    Rect? bounds;
    for (final path in paths) {
      final pathBounds = path.getBounds();
      bounds = bounds == null ? pathBounds : bounds.expandToInclude(pathBounds);
    }
    return bounds ?? Rect.zero;
  }

  double _calculateScale(Rect bounds, Size canvasSize) {
    if (bounds.isEmpty) return 1.0;
    final padding = 20.0;
    final availableWidth = canvasSize.width - padding * 2;
    final availableHeight = canvasSize.height - padding * 2;
    final scaleX = availableWidth / bounds.width;
    final scaleY = availableHeight / bounds.height;
    return (scaleX < scaleY ? scaleX : scaleY).clamp(0.1, 2.0);
  }

  Offset _calculateOffset(Rect bounds, Size canvasSize, double scale) {
    if (bounds.isEmpty) return Offset.zero;
    final scaledWidth = bounds.width * scale;
    final scaledHeight = bounds.height * scale;
    final offsetX = (canvasSize.width - scaledWidth) / 2 - bounds.left * scale;
    final offsetY = (canvasSize.height - scaledHeight) / 2 - bounds.top * scale;
    return Offset(offsetX, offsetY);
  }

  @override
  bool shouldRepaint(covariant _KanjiAnimationPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.paths != paths ||
        oldDelegate.strokeMarkers != strokeMarkers ||
        oldDelegate.primaryColor != primaryColor ||
        oldDelegate.totalStrokes != totalStrokes;
  }
}

class _PracticePainter extends CustomPainter {
  _PracticePainter({
    required this.strokes,
    required this.current,
  });

  final List<List<Offset>> strokes;
  final List<Offset> current;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Palette.black
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    for (final stroke in strokes) {
      _drawStroke(canvas, stroke, paint);
    }
    _drawStroke(canvas, current, paint);
  }

  void _drawStroke(Canvas canvas, List<Offset> points, Paint paint) {
    if (points.length < 2) return;
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (int i = 1; i < points.length; i++) {
      path.lineTo(points[i].dx, points[i].dy);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _PracticePainter oldDelegate) => true;
}

class _StrokePath implements PathProxy {
  final path = Path();

  @override
  void moveTo(double x, double y) => path.moveTo(x, y);

  @override
  void lineTo(double x, double y) => path.lineTo(x, y);

  @override
  void cubicTo(
          double x1, double y1, double x2, double y2, double x, double y) =>
      path.cubicTo(x1, y1, x2, y2, x, y);

  @override
  void close() => path.close();
}

class _StrokeNumberMarker {
  const _StrokeNumberMarker({required this.number, required this.position});
  final int number;
  final Offset position;
}
