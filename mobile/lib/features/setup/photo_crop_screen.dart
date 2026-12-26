import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../../app/theme/hicoach_colors.dart';
import '../../app/theme/hicoach_text.dart';
import '../../app/theme/hicoach_theme.dart';
import '../../core/widgets/page_band.dart';

/// The longest side the photo is worked on at, and the largest square sent.
const _workingSide = 1440;

/// Twice the largest a photo is shown anywhere: 200 points, 400 pixels, on
/// staff's page. Coaches moved from the old app get the same: SIDE in
/// backend/app/services/import/v1/files.rb.
const _sentSide = 800;

const _maxZoom = 4.0;

/// Opens the crop screen for [bytes]; answers the square JPEG to send, or
/// null when the coach went back.
Future<Uint8List?> cropPhotoSquare(BuildContext context, Uint8List bytes) =>
    Navigator.of(context).push<Uint8List>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PhotoCropScreen(bytes: bytes),
      ),
    );

/// Crops the coach's photo square (spec: "cropped square in the app"): the
/// photo fills a square the coach moves and zooms it in, and "Use photo"
/// answers that square as a JPEG of at most 800 px.
class PhotoCropScreen extends StatefulWidget {
  const PhotoCropScreen({super.key, required this.bytes});

  final Uint8List bytes;

  @override
  State<PhotoCropScreen> createState() => _PhotoCropScreenState();
}

class _PhotoCropScreenState extends State<PhotoCropScreen> {
  final _view = TransformationController();
  img.Image? _image;
  Uint8List? _preview;
  String? _failure;
  double? _placedFor;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    Future(_prepare);
  }

  @override
  void dispose() {
    _view.dispose();
    super.dispose();
  }

  /// Reads the photo, turns it the right way up and shrinks it to work on.
  void _prepare() {
    final decoded = img.decodeImage(widget.bytes);
    if (decoded == null) {
      if (mounted) {
        setState(
          () => _failure = "This photo can't be read. Pick a JPG or PNG.",
        );
      }
      return;
    }
    var image = img.bakeOrientation(decoded);
    if (math.max(image.width, image.height) > _workingSide) {
      image = image.width >= image.height
          ? img.copyResize(image, width: _workingSide)
          : img.copyResize(image, height: _workingSide);
    }
    if (!mounted) return;
    setState(() {
      _image = image;
      _preview = img.encodeJpg(image, quality: 90);
    });
  }

  /// The arrow keys move the photo and plus and minus zoom it about the middle,
  /// for a coach with no mouse. Never past its edges, as when it is dragged.
  KeyEventResult _onKey(KeyEvent event, double side, Size photo) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    const step = 20.0;
    var by = Offset.zero;
    var times = 1.0;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        by = const Offset(-step, 0);
      case LogicalKeyboardKey.arrowRight:
        by = const Offset(step, 0);
      case LogicalKeyboardKey.arrowUp:
        by = const Offset(0, -step);
      case LogicalKeyboardKey.arrowDown:
        by = const Offset(0, step);
      case LogicalKeyboardKey.equal ||
          LogicalKeyboardKey.add ||
          LogicalKeyboardKey.numpadAdd:
        times = 1.1;
      case LogicalKeyboardKey.minus || LogicalKeyboardKey.numpadSubtract:
        times = 1 / 1.1;
      default:
        return KeyEventResult.ignored;
    }
    final zoom = _view.value.getMaxScaleOnAxis();
    final to = (zoom * times).clamp(1.0, _maxZoom);
    final t = _view.value.getTranslation();
    double place(double at, double length, double move) =>
        (side / 2 - (side / 2 - at) * to / zoom + move)
            .clamp(side - length * to, 0.0)
            .toDouble();
    _view.value = Matrix4.translationValues(
      place(t.x, photo.width, by.dx),
      place(t.y, photo.height, by.dy),
      0,
    )..scaleByDouble(to, to, to, 1);
    return KeyEventResult.handled;
  }

  /// The square of the photo now in the frame, in the photo's pixels.
  Uint8List _crop(img.Image image, double side) {
    final fit = side / math.min(image.width, image.height);
    final m = _view.value;
    final zoom = m.getMaxScaleOnAxis();
    final t = m.getTranslation();
    final size = (side / zoom / fit)
        .round()
        .clamp(1, math.min(image.width, image.height))
        .toInt();
    final x = (-t.x / zoom / fit).round().clamp(0, image.width - size).toInt();
    final y = (-t.y / zoom / fit).round().clamp(0, image.height - size).toInt();
    var square = img.copyCrop(image, x: x, y: y, width: size, height: size);
    if (size > _sentSide) {
      square = img.copyResize(square, width: _sentSide, height: _sentSide);
    }
    return img.encodeJpg(square, quality: 88);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final image = _image;
    final preview = _preview;
    return Scaffold(
      backgroundColor: c.paper2,
      body: Column(
        children: [
          HcPageBand(
            onBack: () => Navigator.of(context).pop(),
            title: 'Your photo',
            about: _failure == null
                ? 'Move and zoom it so your face fills the square.'
                : null,
          ),
          // Not a page that scrolls: a finger here moves the photo.
          Expanded(
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: HiCoachShape.space20,
                ),
                child: LayoutBuilder(
                  builder: (context, box) {
                    final side = math.min(box.maxWidth, 360.0);
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: HiCoachShape.space20),
                        if (_failure case final failure?)
                          Text(
                            failure,
                            style: HiCoachText.bodyText.copyWith(
                              color: c.danger,
                            ),
                          ),
                        Center(
                          child: SizedBox.square(
                            dimension: side,
                            child: image != null && preview != null
                                ? _frame(image, preview, side)
                                : _failure == null
                                ? Center(
                                    child: CircularProgressIndicator(
                                      color: c.emerald700,
                                      semanticsLabel: 'Loading',
                                    ),
                                  )
                                : null,
                          ),
                        ),
                        const Spacer(),
                        FilledButton(
                          onPressed: image == null
                              ? null
                              : () =>
                                    Navigator.of(context)
                                        .pop(_crop(image, side)),
                          child: const Text('Use photo'),
                        ),
                        const SizedBox(height: HiCoachShape.space16),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The photo, filling the square at first and centred in it.
  Widget _frame(img.Image image, Uint8List preview, double side) {
    final c = context.colors;
    final fit = side / math.min(image.width, image.height);
    final width = image.width * fit;
    final height = image.height * fit;
    if (_placedFor != side) {
      _placedFor = side;
      _view.value = Matrix4.translationValues(
        -(width - side) / 2,
        -(height - side) / 2,
        0,
      );
    }
    final radius = BorderRadius.circular(HiCoachShape.radiusLg);
    // The border is drawn on top, so the frame is the whole square.
    return Focus(
      onKeyEvent: (_, event) => _onKey(event, side, Size(width, height)),
      onFocusChange: (v) => setState(() => _focused = v),
      child: ClipRRect(
        borderRadius: radius,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: _focused
                ? Border.all(color: c.emerald700, width: 2)
                : Border.all(color: c.line),
            borderRadius: radius,
          ),
          child: InteractiveViewer(
            transformationController: _view,
            constrained: false,
            minScale: 1,
            maxScale: _maxZoom,
            child: SizedBox(
              width: width,
              height: height,
              child: Image.memory(
                preview,
                fit: BoxFit.fill,
                semanticLabel: 'Your photo',
                gaplessPlayback: true,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
