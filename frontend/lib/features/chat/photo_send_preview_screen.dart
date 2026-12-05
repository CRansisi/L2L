import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/constants/app_limits.dart';
import '../../core/constants/app_strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/file_download_service.dart';

/// A single freehand pencil stroke stored in normalized display coordinates [0..1].
class PhotoStroke {
  PhotoStroke({
    required this.points,
    required this.color,
    required this.normalizedWidth,
  });

  List<Offset> points;
  final Color color;
  final double normalizedWidth;
}

/// A sticker placed over the photo in normalized display coordinates [0..1].
class PhotoSticker {
  PhotoSticker({
    required this.id,
    required this.label,
    required this.isBadge,
    this.x = 0.5,
    this.y = 0.5,
    this.scale = 1.0,
  });

  final String id;
  final String label;
  final bool isBadge;
  double x;
  double y;
  double scale;
}

enum PhotoEditActionType { stroke, sticker }

class PhotoEditAction {
  const PhotoEditAction(this.type, this.id);

  final PhotoEditActionType type;
  final String id;
}

class PendingPhotoItem {
  PendingPhotoItem({
    required this.bytes,
    required this.fileName,
    required this.mimeType,
    this.caption = '',
    this.quarterTurns = 0,
  });

  Uint8List bytes;
  String fileName;
  String mimeType;
  String caption;
  int quarterTurns;
  Size? naturalSize;
  final List<PhotoStroke> strokes = <PhotoStroke>[];
  final List<PhotoSticker> stickers = <PhotoSticker>[];
  final List<PhotoEditAction> undoHistory = <PhotoEditAction>[];

  bool get hasVisualEdits =>
      quarterTurns % 4 != 0 || strokes.isNotEmpty || stickers.isNotEmpty;
}

enum _PreviewTool { none, sticker, pencil }

/// Confirmation & photo-editor screen before sending 1..5 photos.
class PhotoSendPreviewScreen extends StatefulWidget {
  const PhotoSendPreviewScreen({
    required this.initialPhotos,
    required this.recipientName,
    this.maxPhotos = 5,
    super.key,
  });

  final List<PendingPhotoItem> initialPhotos;
  final String recipientName;
  final int maxPhotos;

  @override
  State<PhotoSendPreviewScreen> createState() => _PhotoSendPreviewScreenState();
}

class _PhotoSendPreviewScreenState extends State<PhotoSendPreviewScreen> {
  final _picker = ImagePicker();
  final _captionController = TextEditingController();
  late final List<PendingPhotoItem> _photos;

  int _currentIndex = 0;
  _PreviewTool _activeTool = _PreviewTool.none;
  Color _penColor = const Color(0xFF2979FF);
  double _penWidth = 7.0;
  PhotoStroke? _activeStroke;
  String? _selectedStickerId;
  bool _saving = false;
  int _stickerSeq = 0;

  static const _penColors = <Color>[
    Color(0xFF2979FF), // vivid blue (matches reference drawing)
    Color(0xFFFF3B30),
    Color(0xFFFFD60A),
    Color(0xFF34C759),
    Colors.white,
    Color(0xFF111111),
  ];

  static const _penWidths = <double>[4.0, 7.0, 12.0];

  static const _emojiStickers = <String>[
    '😊',
    '😂',
    '❤️',
    '🙏',
    '👍',
    '🎉',
    '🔥',
    '😍',
    '⭐',
    '✅',
    '❗',
    '💯',
  ];

  static const _badgeStickers = <String>[
    '🙏 Ayubowan!',
    '👋 Vanakkam!',
    '❤️ Thanks!',
    '😂 Haha!',
    '👍 Okay',
    '🎉 Congrats!',
    '☕ Tea time?',
    '🔥 Awesome!',
  ];

  @override
  void initState() {
    super.initState();
    _photos = widget.initialPhotos.take(widget.maxPhotos).toList();
    if (_photos.isNotEmpty) {
      _captionController.text = _photos[0].caption;
      for (final item in _photos) {
        _resolveNaturalSize(item);
      }
    }
  }

  @override
  void dispose() {
    _captionController.dispose();
    super.dispose();
  }

  PendingPhotoItem get _current => _photos[_currentIndex];

  Future<void> _resolveNaturalSize(PendingPhotoItem item) async {
    if (item.naturalSize != null) {
      return;
    }
    try {
      final codec = await ui.instantiateImageCodec(item.bytes);
      final frame = await codec.getNextFrame();
      final size = Size(
        frame.image.width.toDouble(),
        frame.image.height.toDouble(),
      );
      frame.image.dispose();
      codec.dispose();
      if (mounted) {
        setState(() => item.naturalSize = size);
      }
    } catch (_) {
      // Keep default fallback aspect ratio until rendered.
    }
  }

  void _selectIndex(int index) {
    if (index == _currentIndex || index < 0 || index >= _photos.length) {
      return;
    }
    _current.caption = _captionController.text;
    setState(() {
      _currentIndex = index;
      _captionController.text = _photos[index].caption;
      _activeStroke = null;
      _selectedStickerId = null;
    });
  }

  void _rotateCurrent() {
    setState(() {
      _current.quarterTurns = (_current.quarterTurns + 1) % 4;
      for (final stroke in _current.strokes) {
        stroke.points = stroke.points
            .map((p) => Offset((1.0 - p.dy).clamp(0.0, 1.0), p.dx.clamp(0.0, 1.0)))
            .toList();
      }
      for (final sticker in _current.stickers) {
        final nextX = (1.0 - sticker.y).clamp(0.06, 0.94);
        final nextY = sticker.x.clamp(0.06, 0.94);
        sticker.x = nextX;
        sticker.y = nextY;
      }
    });
  }

  void _undoLastEdit() {
    if (_current.undoHistory.isEmpty) {
      return;
    }
    setState(() {
      final last = _current.undoHistory.removeLast();
      if (last.type == PhotoEditActionType.stroke) {
        if (_current.strokes.isNotEmpty) {
          _current.strokes.removeLast();
        }
      } else {
        _current.stickers.removeWhere((s) => s.id == last.id);
        if (_selectedStickerId == last.id) {
          _selectedStickerId = null;
        }
      }
    });
  }

  void _addSticker(String label, {required bool isBadge}) {
    final offsetStep = (_current.stickers.length % 4) * 0.05;
    final id = 'stk_${_stickerSeq++}';
    setState(() {
      _current.stickers.add(
        PhotoSticker(
          id: id,
          label: label,
          isBadge: isBadge,
          x: (0.5 + offsetStep - 0.05).clamp(0.15, 0.85),
          y: (0.48 + offsetStep - 0.05).clamp(0.15, 0.85),
        ),
      );
      _current.undoHistory.add(PhotoEditAction(PhotoEditActionType.sticker, id));
      _selectedStickerId = id;
      _activeTool = _PreviewTool.none;
    });
  }

  void _removeSticker(String id) {
    setState(() {
      _current.stickers.removeWhere((s) => s.id == id);
      _current.undoHistory.removeWhere(
        (a) => a.type == PhotoEditActionType.sticker && a.id == id,
      );
      if (_selectedStickerId == id) {
        _selectedStickerId = null;
      }
    });
  }

  void _removeAt(int index) {
    if (_photos.length <= 1) {
      _cancelPreview();
      return;
    }
    _current.caption = _captionController.text;
    setState(() {
      _photos.removeAt(index);
      if (_currentIndex >= _photos.length) {
        _currentIndex = _photos.length - 1;
      }
      _captionController.text = _current.caption;
      _activeStroke = null;
      _selectedStickerId = null;
    });
  }

  Future<void> _addMorePhotos() async {
    final remaining = widget.maxPhotos - _photos.length;
    if (remaining <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'You can share up to ${widget.maxPhotos} images at a time.',
          ),
        ),
      );
      return;
    }

    try {
      final picked = await _picker.pickMultiImage(
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 84,
        limit: remaining > 1 ? remaining : null,
      );
      if (picked.isEmpty || !mounted) {
        return;
      }

      final toAdd = picked.take(remaining).toList();
      final skipped = picked.length - toAdd.length;
      final added = <PendingPhotoItem>[];
      for (final file in toAdd) {
        final bytes = await file.readAsBytes();
        final lower = file.name.toLowerCase();
        final mime = lower.endsWith('.png') ? 'image/png' : 'image/jpeg';
        final item = PendingPhotoItem(
          bytes: bytes,
          fileName: file.name.isEmpty ? 'photo.jpg' : file.name,
          mimeType: mime,
        );
        added.add(item);
        _resolveNaturalSize(item);
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _photos.addAll(added);
        _currentIndex = _photos.length - added.length;
        _captionController.text = _current.caption;
      });
      if (skipped > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'You can share up to ${widget.maxPhotos} images at a time.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(AppStrings.photoError)),
        );
      }
    }
  }

  Future<void> _cancelPreview() async {
    final hasAnyEdits = _photos.any(
      (p) => p.strokes.isNotEmpty || p.stickers.isNotEmpty,
    );
    if (!hasAnyEdits) {
      Navigator.pop(context);
      return;
    }

    final discard = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Discard edits?'),
            content: const Text(
              'Your drawings and stickers on this photo will be discarded.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text(AppStrings.cancel),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                style: TextButton.styleFrom(foregroundColor: AppColors.error),
                child: const Text('Discard'),
              ),
            ],
          ),
        ) ??
        false;

    if (discard && mounted) {
      Navigator.pop(context);
    }
  }

  Future<Uint8List> _bakeEditedBytes(PendingPhotoItem item) async {
    if (!item.hasVisualEdits) {
      return item.bytes;
    }

    try {
      final codec = await ui.instantiateImageCodec(item.bytes);
      final frame = await codec.getNextFrame();
      final src = frame.image;
      final srcW = src.width.toDouble();
      final srcH = src.height.toDouble();
      final maxSide = math.max(srcW, srcH);
      final scale = maxSide > 1440.0 ? 1440.0 / maxSide : 1.0;
      final baseW = math.max(1, (srcW * scale).round());
      final baseH = math.max(1, (srcH * scale).round());
      final turns = item.quarterTurns % 4;
      final outW = turns.isOdd ? baseH : baseW;
      final outH = turns.isOdd ? baseW : baseH;

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(
        recorder,
        Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
      );

      canvas.save();
      switch (turns) {
        case 1:
          canvas.translate(outW.toDouble(), 0);
          canvas.rotate(math.pi / 2);
        case 2:
          canvas.translate(outW.toDouble(), outH.toDouble());
          canvas.rotate(math.pi);
        case 3:
          canvas.translate(0, outH.toDouble());
          canvas.rotate(-math.pi / 2);
      }
      canvas.drawImageRect(
        src,
        Rect.fromLTWH(0, 0, srcW, srcH),
        Rect.fromLTWH(0, 0, baseW.toDouble(), baseH.toDouble()),
        Paint()..filterQuality = FilterQuality.high,
      );
      canvas.restore();

      src.dispose();
      codec.dispose();

      final outSize = Size(outW.toDouble(), outH.toDouble());
      _paintStrokesToCanvas(canvas, outSize, item.strokes);
      _paintStickersToCanvas(canvas, outSize, item.stickers);

      final picture = recorder.endRecording();
      final outImage = await picture.toImage(outW, outH);
      final byteData = await outImage.toByteData(
        format: ui.ImageByteFormat.png,
      );
      outImage.dispose();
      picture.dispose();

      if (byteData != null) {
        return byteData.buffer.asUint8List();
      }
    } catch (_) {
      // Fallback to original bytes if offscreen rasterization fails.
    }
    return item.bytes;
  }

  void _paintStickersToCanvas(
    Canvas canvas,
    Size size,
    List<PhotoSticker> stickers,
  ) {
    final unitScale = math.max(size.width, size.height) / 1000.0;
    for (final sticker in stickers) {
      final cx = sticker.x * size.width;
      final cy = sticker.y * size.height;
      final fontSize = (sticker.isBadge ? 28.0 : 72.0) * sticker.scale * unitScale;

      final painter = TextPainter(
        text: TextSpan(
          text: sticker.label,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: sticker.isBadge ? FontWeight.w700 : FontWeight.w400,
            color: Colors.white,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      if (sticker.isBadge) {
        final padH = 18.0 * sticker.scale * unitScale;
        final padV = 10.0 * sticker.scale * unitScale;
        final rect = Rect.fromCenter(
          center: Offset(cx, cy),
          width: painter.width + padH * 2,
          height: painter.height + padV * 2,
        );
        final rrect = RRect.fromRectAndRadius(
          rect,
          Radius.circular(24.0 * sticker.scale * unitScale),
        );
        canvas.drawRRect(
          rrect,
          Paint()..color = AppColors.primary.withValues(alpha: 0.92),
        );
        canvas.drawRRect(
          rrect,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.85)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0 * unitScale,
        );
      }

      painter.paint(
        canvas,
        Offset(cx - painter.width / 2, cy - painter.height / 2),
      );
    }
  }

  String _pngFileName(String original) {
    final dot = original.lastIndexOf('.');
    final stem = dot > 0 ? original.substring(0, dot) : original;
    return '${stem.isEmpty ? 'photo' : stem}.png';
  }

  Future<void> _downloadCurrent() async {
    if (_saving) {
      return;
    }
    setState(() => _saving = true);
    try {
      final bytes = await _bakeEditedBytes(_current);
      final name = _current.hasVisualEdits
          ? _pngFileName(_current.fileName)
          : _current.fileName;
      final ok = await downloadMemoryBytes(bytes: bytes, fileName: name);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              ok ? 'Photo saved' : AppStrings.actionFailed,
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _confirmSend() async {
    if (_saving) {
      return;
    }
    _current.caption = _captionController.text.trim();
    setState(() {
      _saving = true;
      _selectedStickerId = null;
      _activeTool = _PreviewTool.none;
    });

    try {
      for (final photo in _photos) {
        photo.caption = photo.caption.trim();
        if (photo.hasVisualEdits) {
          photo.bytes = await _bakeEditedBytes(photo);
          photo.mimeType = 'image/png';
          photo.fileName = _pngFileName(photo.fileName);
          photo.quarterTurns = 0;
        }
      }
      if (mounted) {
        Navigator.pop(context, List<PendingPhotoItem>.from(_photos));
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Size _logicalCanvasSize(PendingPhotoItem item) {
    final raw = item.naturalSize ?? const Size(1000, 1000);
    final disp = item.quarterTurns.isOdd ? Size(raw.height, raw.width) : raw;
    final maxSide = math.max(disp.width, disp.height);
    if (maxSide <= 0) {
      return const Size(1000, 1000);
    }
    final factor = 1000.0 / maxSide;
    return Size(
      math.max(120.0, disp.width * factor),
      math.max(120.0, disp.height * factor),
    );
  }

  void _onPencilStart(DragStartDetails details, Size canvasSize) {
    final norm = Offset(
      (details.localPosition.dx / canvasSize.width).clamp(0.0, 1.0),
      (details.localPosition.dy / canvasSize.height).clamp(0.0, 1.0),
    );
    final stroke = PhotoStroke(
      points: <Offset>[norm],
      color: _penColor,
      normalizedWidth: _penWidth / 1000.0,
    );
    setState(() {
      _activeStroke = stroke;
      _selectedStickerId = null;
    });
  }

  void _onPencilUpdate(DragUpdateDetails details, Size canvasSize) {
    final stroke = _activeStroke;
    if (stroke == null) {
      return;
    }
    final norm = Offset(
      (details.localPosition.dx / canvasSize.width).clamp(0.0, 1.0),
      (details.localPosition.dy / canvasSize.height).clamp(0.0, 1.0),
    );
    setState(() => stroke.points.add(norm));
  }

  void _onPencilEnd() {
    final stroke = _activeStroke;
    if (stroke == null) {
      return;
    }
    setState(() {
      if (stroke.points.length == 1) {
        stroke.points.add(stroke.points.first);
      }
      _current.strokes.add(stroke);
      _current.undoHistory.add(
        PhotoEditAction(PhotoEditActionType.stroke, 'stroke_${_current.strokes.length}'),
      );
      _activeStroke = null;
    });
  }

  Widget _buildTopCircleButton({
    required String tooltip,
    required IconData icon,
    required VoidCallback? onPressed,
    bool active = false,
  }) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(
        icon,
        color: active ? Colors.black : Colors.white,
        size: 21,
      ),
      style: IconButton.styleFrom(
        backgroundColor: active ? Colors.white : Colors.white12,
        minimumSize: const Size(40, 40),
        padding: EdgeInsets.zero,
      ),
    );
  }

  Widget _buildStickerWidget(PhotoSticker sticker, Size canvasSize) {
    final selected = _selectedStickerId == sticker.id;
    return Positioned(
      left: sticker.x * canvasSize.width,
      top: sticker.y * canvasSize.height,
      child: FractionalTranslation(
        translation: const Offset(-0.5, -0.5),
        child: GestureDetector(
          onTap: () {
            setState(() {
              _selectedStickerId = selected ? null : sticker.id;
              _activeTool = _PreviewTool.none;
            });
          },
          onPanUpdate: (details) {
            setState(() {
              _selectedStickerId = sticker.id;
              sticker.x = (sticker.x + details.delta.dx / canvasSize.width)
                  .clamp(0.06, 0.94);
              sticker.y = (sticker.y + details.delta.dy / canvasSize.height)
                  .clamp(0.06, 0.94);
            });
          },
          child: Transform.scale(
            scale: sticker.scale,
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: sticker.isBadge ? 18 : 6,
                vertical: sticker.isBadge ? 10 : 4,
              ),
              decoration: BoxDecoration(
                color: sticker.isBadge
                    ? AppColors.primary.withValues(alpha: 0.92)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: selected
                      ? Colors.white
                      : (sticker.isBadge
                          ? Colors.white.withValues(alpha: 0.85)
                          : Colors.transparent),
                  width: selected ? 3 : (sticker.isBadge ? 2 : 0),
                ),
              ),
              child: Text(
                sticker.label,
                style: TextStyle(
                  fontSize: sticker.isBadge ? 28 : 72,
                  fontWeight:
                      sticker.isBadge ? FontWeight.w700 : FontWeight.w400,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPencilPaletteBar() {
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 4, 14, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white12,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          for (final color in _penColors)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: GestureDetector(
                onTap: () => setState(() => _penColor = color),
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: _penColor == color ? Colors.white : Colors.white38,
                      width: _penColor == color ? 2.5 : 1,
                    ),
                  ),
                ),
              ),
            ),
          const Spacer(),
          for (final width in _penWidths)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: GestureDetector(
                onTap: () => setState(() => _penWidth = width),
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color:
                        _penWidth == width ? Colors.white24 : Colors.transparent,
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Container(
                      width: width + 2,
                      height: width + 2,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildStickerTray() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white12,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _badgeStickers.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final badge = _badgeStickers[index];
                return ActionChip(
                  backgroundColor: AppColors.primary.withValues(alpha: 0.9),
                  side: const BorderSide(color: Colors.white24),
                  label: Text(
                    badge,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                  onPressed: () => _addSticker(badge, isBadge: true),
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _emojiStickers.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final emoji = _emojiStickers[index];
                return InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _addSticker(emoji, isBadge: false),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Center(
                      child: Text(
                        emoji,
                        style: const TextStyle(fontSize: 24),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedStickerControls() {
    final sticker = _current.stickers
        .where((s) => s.id == _selectedStickerId)
        .firstOrNull;
    if (sticker == null) {
      return const SizedBox.shrink();
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white12,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Smaller',
            onPressed: () => setState(
              () => sticker.scale = (sticker.scale - 0.15).clamp(0.5, 2.2),
            ),
            icon: const Icon(Icons.remove, color: Colors.white, size: 18),
            visualDensity: VisualDensity.compact,
          ),
          IconButton(
            tooltip: 'Larger',
            onPressed: () => setState(
              () => sticker.scale = (sticker.scale + 0.15).clamp(0.5, 2.2),
            ),
            icon: const Icon(Icons.add, color: Colors.white, size: 18),
            visualDensity: VisualDensity.compact,
          ),
          IconButton(
            tooltip: AppStrings.delete,
            onPressed: () => _removeSticker(sticker.id),
            icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 18),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_photos.isEmpty) {
      return const SizedBox.shrink();
    }

    final canvasSize = _logicalCanvasSize(_current);
    final hasUndo =
        _current.undoHistory.isNotEmpty || _current.strokes.isNotEmpty;

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            // Top bar: Cancel, Download, [Undo], Rotate, Sticker, Pencil
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  _buildTopCircleButton(
                    tooltip: AppStrings.cancel,
                    icon: Icons.close,
                    onPressed: _saving ? null : _cancelPreview,
                  ),
                  const Spacer(),
                  _buildTopCircleButton(
                    tooltip: AppStrings.download,
                    icon: Icons.download_outlined,
                    onPressed: _saving ? null : _downloadCurrent,
                  ),
                  if (hasUndo) ...[
                    const SizedBox(width: 6),
                    _buildTopCircleButton(
                      tooltip: 'Undo',
                      icon: Icons.undo,
                      onPressed: _saving ? null : _undoLastEdit,
                    ),
                  ],
                  const SizedBox(width: 6),
                  _buildTopCircleButton(
                    tooltip: 'Rotate',
                    icon: Icons.crop_rotate,
                    onPressed: _saving ? null : _rotateCurrent,
                  ),
                  const SizedBox(width: 6),
                  _buildTopCircleButton(
                    tooltip: 'Sticker',
                    icon: Icons.sticky_note_2_outlined,
                    active: _activeTool == _PreviewTool.sticker,
                    onPressed: _saving
                        ? null
                        : () => setState(() {
                              _activeTool = _activeTool == _PreviewTool.sticker
                                  ? _PreviewTool.none
                                  : _PreviewTool.sticker;
                            }),
                  ),
                  const SizedBox(width: 6),
                  _buildTopCircleButton(
                    tooltip: 'Pencil',
                    icon: Icons.edit_outlined,
                    active: _activeTool == _PreviewTool.pencil,
                    onPressed: _saving
                        ? null
                        : () => setState(() {
                              _selectedStickerId = null;
                              _activeTool = _activeTool == _PreviewTool.pencil
                                  ? _PreviewTool.none
                                  : _PreviewTool.pencil;
                            }),
                  ),
                ],
              ),
            ),

            // Center image + freehand pencil canvas + draggable stickers
            Expanded(
              child: Stack(
                children: [
                  InteractiveViewer(
                    panEnabled: _activeTool != _PreviewTool.pencil,
                    scaleEnabled: _activeTool != _PreviewTool.pencil,
                    minScale: 1.0,
                    maxScale: 4.0,
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.contain,
                        child: SizedBox(
                          width: canvasSize.width,
                          height: canvasSize.height,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              RotatedBox(
                                quarterTurns: _current.quarterTurns,
                                child: Image.memory(
                                  _current.bytes,
                                  fit: BoxFit.fill,
                                  gaplessPlayback: true,
                                ),
                              ),
                              CustomPaint(
                                painter: _PhotoStrokesPainter(
                                  strokes: _current.strokes,
                                  activeStroke: _activeStroke,
                                ),
                              ),
                              for (final sticker in _current.stickers)
                                _buildStickerWidget(sticker, canvasSize),
                              if (_activeTool == _PreviewTool.pencil)
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onPanStart: (d) =>
                                      _onPencilStart(d, canvasSize),
                                  onPanUpdate: (d) =>
                                      _onPencilUpdate(d, canvasSize),
                                  onPanEnd: (_) => _onPencilEnd(),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_photos.length > 1)
                    Positioned(
                      top: 8,
                      left: 14,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          '${_currentIndex + 1}/${_photos.length}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),

            if (_selectedStickerId != null) _buildSelectedStickerControls(),
            if (_activeTool == _PreviewTool.pencil) _buildPencilPaletteBar(),
            if (_activeTool == _PreviewTool.sticker) _buildStickerTray(),

            // Multi-photo thumbnail strip (up to 5 photos)
            SizedBox(
              height: 68,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                scrollDirection: Axis.horizontal,
                itemCount: _photos.length +
                    (_photos.length < widget.maxPhotos ? 1 : 0),
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  if (index == _photos.length) {
                    return InkWell(
                      onTap: _saving ? null : _addMorePhotos,
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: Colors.white12,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.white24),
                        ),
                        child: const Icon(
                          Icons.add_photo_alternate_outlined,
                          color: Colors.white,
                        ),
                      ),
                    );
                  }
                  final item = _photos[index];
                  final selected = index == _currentIndex;
                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      GestureDetector(
                        onTap: () => _selectIndex(index),
                        child: Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color:
                                  selected ? AppColors.accent : Colors.white24,
                              width: selected ? 2.5 : 1,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              RotatedBox(
                                quarterTurns: item.quarterTurns,
                                child: Image.memory(
                                  item.bytes,
                                  fit: BoxFit.cover,
                                ),
                              ),
                              if (item.strokes.isNotEmpty)
                                CustomPaint(
                                  painter: _PhotoStrokesPainter(
                                    strokes: item.strokes,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      Positioned(
                        top: -4,
                        right: -4,
                        child: GestureDetector(
                          onTap: _saving ? null : () => _removeAt(index),
                          child: Container(
                            width: 18,
                            height: 18,
                            decoration: const BoxDecoration(
                              color: Colors.black87,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.close,
                              size: 12,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),

            // Caption box
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white12,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Add photo',
                      onPressed:
                          (!_saving && _photos.length < widget.maxPhotos)
                              ? _addMorePhotos
                              : null,
                      icon: Icon(
                        Icons.add_photo_alternate_outlined,
                        color: _photos.length < widget.maxPhotos
                            ? Colors.white70
                            : Colors.white24,
                      ),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _captionController,
                        style: const TextStyle(color: Colors.white),
                        maxLength: AppLimits.messageCharacters,
                        onChanged: (val) => _current.caption = val,
                        decoration: const InputDecoration(
                          hintText: 'Add a caption...',
                          hintStyle: TextStyle(color: Colors.white60),
                          counterText: '',
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Recipient chip + Send FAB
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 2, 14, 12),
              child: Row(
                children: [
                  if (widget.recipientName.trim().isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white12,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        widget.recipientName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  const Spacer(),
                  Material(
                    color: AppColors.primary,
                    shape: const CircleBorder(),
                    child: IconButton(
                      tooltip: AppStrings.send,
                      onPressed: _saving ? null : _confirmSend,
                      icon: _saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.send, color: Colors.white),
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void _paintStrokesToCanvas(
  Canvas canvas,
  Size size,
  List<PhotoStroke> strokes, {
  PhotoStroke? activeStroke,
}) {
  final unitScale = math.max(size.width, size.height);
  void drawOne(PhotoStroke stroke) {
    if (stroke.points.isEmpty) {
      return;
    }
    final paint = Paint()
      ..color = stroke.color
      ..strokeWidth = (stroke.normalizedWidth * unitScale).clamp(1.5, 48.0)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    if (stroke.points.length == 1) {
      final pt = Offset(
        stroke.points.first.dx * size.width,
        stroke.points.first.dy * size.height,
      );
      canvas.drawPoints(ui.PointMode.points, <Offset>[pt], paint);
      return;
    }

    final path = Path()
      ..moveTo(
        stroke.points.first.dx * size.width,
        stroke.points.first.dy * size.height,
      );
    for (var i = 1; i < stroke.points.length; i++) {
      path.lineTo(
        stroke.points[i].dx * size.width,
        stroke.points[i].dy * size.height,
      );
    }
    canvas.drawPath(path, paint);
  }

  for (final stroke in strokes) {
    drawOne(stroke);
  }
  if (activeStroke != null) {
    drawOne(activeStroke);
  }
}

class _PhotoStrokesPainter extends CustomPainter {
  const _PhotoStrokesPainter({
    required this.strokes,
    this.activeStroke,
  });

  final List<PhotoStroke> strokes;
  final PhotoStroke? activeStroke;

  @override
  void paint(Canvas canvas, Size size) {
    _paintStrokesToCanvas(
      canvas,
      size,
      strokes,
      activeStroke: activeStroke,
    );
  }

  @override
  bool shouldRepaint(covariant _PhotoStrokesPainter oldDelegate) => true;
}
