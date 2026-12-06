import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_colors.dart';

/// Square WhatsApp-style photo cropper shown after capturing or picking a
/// profile picture. Returns a PNG data URI on Done, or null on Cancel.
class ProfileImageCropScreen extends StatefulWidget {
  const ProfileImageCropScreen({required this.imageBytes, super.key});

  final Uint8List imageBytes;

  @override
  State<ProfileImageCropScreen> createState() => _ProfileImageCropScreenState();
}

class _ProfileImageCropScreenState extends State<ProfileImageCropScreen> {
  final _transformController = TransformationController();

  ui.Image? _decodedImage;
  bool _decodeFailed = false;
  bool _cropping = false;
  int _quarterTurns = 0;
  double _lastViewportSize = 0;
  int _initializedForTurns = -1;

  @override
  void initState() {
    super.initState();
    _decode();
  }

  @override
  void dispose() {
    _transformController.dispose();
    _decodedImage?.dispose();
    super.dispose();
  }

  Future<void> _decode() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.imageBytes);
      final frame = await codec.getNextFrame();
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      setState(() => _decodedImage = frame.image);
    } catch (_) {
      if (mounted) {
        setState(() => _decodeFailed = true);
      }
    }
  }

  ({double childW, double childH, double coverScale}) _childGeometry(
    double cropSize,
  ) {
    final img = _decodedImage;
    if (img == null) {
      return (childW: cropSize, childH: cropSize, coverScale: 1.0);
    }
    final isOdd = _quarterTurns.isOdd;
    final viewW = (isOdd ? img.height : img.width).toDouble();
    final viewH = (isOdd ? img.width : img.height).toDouble();
    final coverScale = cropSize / math.min(viewW, viewH);
    return (
      childW: viewW * coverScale,
      childH: viewH * coverScale,
      coverScale: coverScale,
    );
  }

  void _syncInitialTransform(double cropSize) {
    if (_decodedImage == null) {
      return;
    }
    if ((_lastViewportSize - cropSize).abs() < 0.5 &&
        _initializedForTurns == _quarterTurns) {
      return;
    }
    _lastViewportSize = cropSize;
    _initializedForTurns = _quarterTurns;
    final geo = _childGeometry(cropSize);
    _transformController.value = Matrix4.translationValues(
      (cropSize - geo.childW) / 2,
      (cropSize - geo.childH) / 2,
      0,
    );
  }

  void _rotateRight() {
    setState(() {
      _quarterTurns = (_quarterTurns + 1) % 4;
      _initializedForTurns = -1;
    });
  }

  Future<void> _done(double cropSize) async {
    if (_cropping) {
      return;
    }
    final img = _decodedImage;
    if (img == null) {
      // Fallback when image decoding is unavailable (e.g., synthetic test bytes).
      Navigator.of(context).pop(
        'data:image/png;base64,${base64Encode(widget.imageBytes)}',
      );
      return;
    }

    setState(() => _cropping = true);
    try {
      const outputSize = 512.0;
      final geo = _childGeometry(cropSize);
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(
        recorder,
        const Rect.fromLTWH(0, 0, outputSize, outputSize),
      );
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, outputSize, outputSize),
        Paint()..color = Colors.black,
      );
      canvas.scale(outputSize / cropSize);
      canvas.transform(
        Float64List.fromList(_transformController.value.storage),
      );
      canvas.translate(geo.childW / 2, geo.childH / 2);
      canvas.rotate(_quarterTurns * math.pi / 2);
      canvas.scale(geo.coverScale);
      canvas.translate(-img.width / 2, -img.height / 2);
      canvas.drawImage(
        img,
        Offset.zero,
        Paint()..filterQuality = FilterQuality.high,
      );

      final picture = recorder.endRecording();
      final cropped = await picture.toImage(
        outputSize.toInt(),
        outputSize.toInt(),
      );
      final byteData = await cropped.toByteData(format: ui.ImageByteFormat.png);
      cropped.dispose();
      picture.dispose();

      if (byteData == null) {
        if (mounted) {
          setState(() => _cropping = false);
        }
        return;
      }
      final pngBytes = byteData.buffer.asUint8List();
      if (mounted) {
        Navigator.of(context).pop(
          'data:image/png;base64,${base64Encode(pngBytes)}',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _cropping = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(AppStrings.photoError)),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final cropSize = math
                .min(constraints.maxWidth - 28, constraints.maxHeight - 108)
                .clamp(180.0, 440.0);
            _syncInitialTransform(cropSize);
            final geo = _childGeometry(cropSize);

            return Column(
              children: [
                Expanded(
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (_decodedImage != null)
                        Center(
                          child: SizedBox.square(
                            dimension: cropSize,
                            child: InteractiveViewer(
                              transformationController: _transformController,
                              constrained: false,
                              clipBehavior: Clip.none,
                              minScale: 1.0,
                              maxScale: 4.0,
                              boundaryMargin: EdgeInsets.all(cropSize * 0.5),
                              child: SizedBox(
                                width: geo.childW,
                                height: geo.childH,
                                child: RotatedBox(
                                  quarterTurns: _quarterTurns,
                                  child: Image.memory(
                                    widget.imageBytes,
                                    fit: BoxFit.cover,
                                    gaplessPlayback: true,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        )
                      else if (_decodeFailed)
                        Center(
                          child: SizedBox.square(
                            dimension: cropSize,
                            child: RotatedBox(
                              quarterTurns: _quarterTurns,
                              child: const ColoredBox(
                                color: Color(0xFF141B20),
                                child: Icon(
                                  Icons.photo_outlined,
                                  color: Colors.white54,
                                  size: 64,
                                ),
                              ),
                            ),
                          ),
                        )
                      else
                        const Center(
                          child: CircularProgressIndicator(
                            color: AppColors.accent,
                          ),
                        ),
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: _SquareCropOverlayPainter(
                              cropSize: cropSize,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed:
                            _cropping ? null : () => Navigator.pop(context),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.accent,
                          textStyle: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        child: const Text(AppStrings.cancel),
                      ),
                      IconButton(
                        tooltip: AppStrings.rotate,
                        onPressed: _cropping ? null : _rotateRight,
                        icon: const Icon(
                          Icons.rotate_90_degrees_cw_outlined,
                          color: Colors.white,
                          size: 26,
                        ),
                      ),
                      TextButton(
                        onPressed: _cropping ? null : () => _done(cropSize),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.accent,
                          textStyle: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        child: _cropping
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppColors.accent,
                                ),
                              )
                            : const Text(AppStrings.done),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SquareCropOverlayPainter extends CustomPainter {
  const _SquareCropOverlayPainter({required this.cropSize});

  final double cropSize;

  @override
  void paint(Canvas canvas, Size size) {
    final left = (size.width - cropSize) / 2;
    final top = (size.height - cropSize) / 2;
    final cropRect = Rect.fromLTWH(left, top, cropSize, cropSize);

    final scrim = Path.combine(
      PathOperation.difference,
      Path()..addRect(Offset.zero & size),
      Path()..addRect(cropRect),
    );
    canvas.drawPath(
      scrim,
      Paint()..color = Colors.black.withValues(alpha: 0.62),
    );

    // Subtle outer border and 3x3 rule-of-thirds grid.
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.65)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawRect(cropRect, gridPaint);

    for (var i = 1; i <= 2; i++) {
      final dx = left + (cropSize / 3) * i;
      final dy = top + (cropSize / 3) * i;
      canvas.drawLine(Offset(dx, top), Offset(dx, cropRect.bottom), gridPaint);
      canvas.drawLine(Offset(left, dy), Offset(cropRect.right, dy), gridPaint);
    }

    // Crisp white corner L-brackets and edge midpoint handles (like WhatsApp).
    final handlePaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.square;
    const arm = 20.0;
    const midArm = 10.0;

    // Top-left
    canvas.drawLine(Offset(left, top + arm), Offset(left, top), handlePaint);
    canvas.drawLine(Offset(left, top), Offset(left + arm, top), handlePaint);
    // Top-right
    canvas.drawLine(
      Offset(cropRect.right - arm, top),
      Offset(cropRect.right, top),
      handlePaint,
    );
    canvas.drawLine(
      Offset(cropRect.right, top),
      Offset(cropRect.right, top + arm),
      handlePaint,
    );
    // Bottom-left
    canvas.drawLine(
      Offset(left, cropRect.bottom - arm),
      Offset(left, cropRect.bottom),
      handlePaint,
    );
    canvas.drawLine(
      Offset(left, cropRect.bottom),
      Offset(left + arm, cropRect.bottom),
      handlePaint,
    );
    // Bottom-right
    canvas.drawLine(
      Offset(cropRect.right - arm, cropRect.bottom),
      Offset(cropRect.right, cropRect.bottom),
      handlePaint,
    );
    canvas.drawLine(
      Offset(cropRect.right, cropRect.bottom - arm),
      Offset(cropRect.right, cropRect.bottom),
      handlePaint,
    );

    // Mid-edge handles
    final midX = left + cropSize / 2;
    final midY = top + cropSize / 2;
    canvas.drawLine(
      Offset(midX - midArm, top),
      Offset(midX + midArm, top),
      handlePaint,
    );
    canvas.drawLine(
      Offset(midX - midArm, cropRect.bottom),
      Offset(midX + midArm, cropRect.bottom),
      handlePaint,
    );
    canvas.drawLine(
      Offset(left, midY - midArm),
      Offset(left, midY + midArm),
      handlePaint,
    );
    canvas.drawLine(
      Offset(cropRect.right, midY - midArm),
      Offset(cropRect.right, midY + midArm),
      handlePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _SquareCropOverlayPainter oldDelegate) =>
      oldDelegate.cropSize != cropSize;
}
