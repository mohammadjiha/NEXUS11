import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// A small grey copy of one camera frame, kept during a form check set so
/// the AI can see the key moments the joint angles alone can't show (grip,
/// bar path, feet). Grey and small: a few KB each, and the AI reads it at
/// low resolution anyway.
class KeyFrame {
  /// Milliseconds since the set started (the clock PoseTrack uses).
  final int tMs;
  final int width;
  final int height;

  /// One brightness byte per pixel, row by row.
  final Uint8List luma;

  const KeyFrame(this.tMs, this.width, this.height, this.luma);

  /// Shrinks a camera plane to at most [maxSide] px on its long side.
  /// [bgra] is iOS's BGRA8888 plane; otherwise the plane is Android NV21's
  /// first (brightness) plane. [rowStride] is the plane's bytes per row.
  factory KeyFrame.fromPlane({
    required int tMs,
    required Uint8List bytes,
    required int width,
    required int height,
    required int rowStride,
    required bool bgra,
    int maxSide = 240,
  }) {
    final step = math.max(1, (math.max(width, height) / maxSide).ceil());
    final w = width ~/ step, h = height ~/ step;
    final out = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      final row = y * step * rowStride;
      for (var x = 0; x < w; x++) {
        if (bgra) {
          final i = row + x * step * 4;
          if (i + 2 >= bytes.length) continue;
          out[y * w + x] =
              (0.114 * bytes[i] + 0.587 * bytes[i + 1] + 0.299 * bytes[i + 2])
                  .round();
        } else {
          final i = row + x * step;
          if (i >= bytes.length) continue;
          out[y * w + x] = bytes[i];
        }
      }
    }
    return KeyFrame(tMs, w, h, out);
  }
}

/// Keeps a frame every [everyMs] during the set, at most [maxFrames].
class KeyFrameBuffer {
  final int everyMs;
  final int maxFrames;
  final List<KeyFrame> frames = [];
  int _nextMs = 0;

  KeyFrameBuffer({this.everyMs = 200, this.maxFrames = 90});

  /// Whether a frame taken at [tMs] should be kept (cheap: ask before
  /// copying the camera plane).
  bool wants(int tMs) => tMs >= _nextMs && frames.length < maxFrames;

  void add(KeyFrame f) {
    if (!wants(f.tMs)) return;
    frames.add(f);
    _nextMs = f.tMs + everyMs;
  }

  /// The kept frame nearest to [tMs], or null when there is none.
  KeyFrame? nearest(int tMs) {
    KeyFrame? best;
    for (final f in frames) {
      if (best == null || (f.tMs - tMs).abs() < (best.tMs - tMs).abs()) {
        best = f;
      }
    }
    return best;
  }
}

/// Up to [max] moments worth showing: the turn of the first, middle and
/// last rep (the bottom of a squat, the top of a press). Distinct, in order.
List<int> keyMoments(List<int> turnTimesMs, {int max = 3}) {
  if (turnTimesMs.isEmpty) return const [];
  final n = turnTimesMs.length;
  final picks = <int>{
    turnTimesMs.first,
    if (n > 2) turnTimesMs[n ~/ 2],
    turnTimesMs.last,
  }.toList();
  return picks.take(max).toList();
}

/// The [frames] side by side, each turned upright by [rotationDeg] (the
/// camera's sensor orientation, as ML Kit is given it), as one JPEG.
/// One small grey picture the AI reads in a few hundred tokens.
Uint8List contactSheet(List<KeyFrame> frames, {int rotationDeg = 0}) {
  final tiles = <img.Image>[
    for (final f in frames)
      _upright(
        img.Image.fromBytes(
          width: f.width,
          height: f.height,
          bytes: f.luma.buffer,
          numChannels: 1,
        ),
        rotationDeg,
      ),
  ];
  const gap = 4;
  final h = tiles.map((t) => t.height).reduce(math.max);
  final w = tiles.fold<int>(0, (s, t) => s + t.width) + gap * (tiles.length - 1);
  final sheet = img.Image(width: w, height: h, numChannels: 1);
  img.fill(sheet, color: img.ColorUint8.rgb(0, 0, 0));
  var x = 0;
  for (final t in tiles) {
    img.compositeImage(sheet, t, dstX: x, dstY: 0);
    x += t.width + gap;
  }
  return Uint8List.fromList(img.encodeJpg(sheet, quality: 70));
}

img.Image _upright(img.Image i, int rotationDeg) {
  final r = ((rotationDeg % 360) + 360) % 360;
  return r == 0 ? i : img.copyRotate(i, angle: r);
}
