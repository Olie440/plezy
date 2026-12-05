import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/widgets.dart';

import '../mixins/mounted_set_state_mixin.dart';

/// Cross-fades [child] between panes: [PaneCrossFadeState.begin] freezes
/// what the child shows now as an image, which then fades out over whatever
/// the child shows next. The incoming pane's artwork landing (placeholders
/// filling in, posters fading up) happens beneath the outgoing one rather
/// than in plain view.
///
/// Cheap by construction: one snapshot of the child at the switch, then a
/// single image faded by paint alpha. No saveLayer, and no second copy of
/// the child's tree kept alive through the fade.
class PaneCrossFade extends StatefulWidget {
  const PaneCrossFade({super.key, required this.child, this.duration = const Duration(milliseconds: 300)});

  final Widget child;
  final Duration duration;

  @override
  State<PaneCrossFade> createState() => PaneCrossFadeState();
}

class PaneCrossFadeState extends State<PaneCrossFade> with SingleTickerProviderStateMixin, MountedSetStateMixin {
  final _boundaryKey = GlobalKey();
  ui.Image? _outgoing;
  late final AnimationController _controller = AnimationController(vsync: this, duration: widget.duration);
  late final Animation<double> _opacity = ReverseAnimation(
    CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
  );

  /// Whether an outgoing pane is fading out.
  @visibleForTesting
  bool get isFading => _outgoing != null;

  /// Freeze what the child shows now and fade it out over what it shows next.
  /// Call before switching the pane. A switch mid-fade freezes the blend on
  /// screen and starts over from it. Does nothing before the child is laid
  /// out and painted.
  void begin() {
    final boundary = _boundaryKey.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary || !boundary.hasSize) return;
    final ui.Image image;
    try {
      image = boundary.toImageSync(pixelRatio: MediaQuery.devicePixelRatioOf(context));
    } catch (_) {
      // Not painted yet (no layer to snapshot): switch without the fade.
      return;
    }
    _outgoing?.dispose();
    setState(() => _outgoing = image);
    _controller.forward(from: 0).whenComplete(() {
      if (!identical(_outgoing, image)) return;
      setStateIfMounted(() => _outgoing = null);
      image.dispose();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _outgoing?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final outgoing = _outgoing;
    return RepaintBoundary(
      key: _boundaryKey,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (outgoing != null)
            IgnorePointer(
              child: RawImage(image: outgoing, fit: BoxFit.fill, opacity: _opacity),
            ),
        ],
      ),
    );
  }
}
