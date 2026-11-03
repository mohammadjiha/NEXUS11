import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nexus/src/features/coaching/services/form_keyframes.dart';

void main() {
  test('a grey NV21 plane is shrunk to the long side', () {
    // 480x320, brightness = x % 256, rows padded to 512 bytes.
    final bytes = Uint8List(512 * 320);
    for (var y = 0; y < 320; y++) {
      for (var x = 0; x < 480; x++) {
        bytes[y * 512 + x] = x % 256;
      }
    }
    final f = KeyFrame.fromPlane(
      tMs: 0, bytes: bytes, width: 480, height: 320, rowStride: 512, bgra: false);
    expect(f.width, 240);
    expect(f.height, 160);
    expect(f.luma[10], 20); // pixel 10 is source x 20
  });

  test('a BGRA plane is turned into brightness', () {
    // 2x1 white then black.
    final bytes = Uint8List.fromList([255, 255, 255, 255, 0, 0, 0, 255]);
    final f = KeyFrame.fromPlane(
      tMs: 0, bytes: bytes, width: 2, height: 1, rowStride: 8, bgra: true);
    expect(f.luma, [255, 0]);
  });

  test('the buffer keeps a frame every 200 ms and finds the nearest', () {
    final b = KeyFrameBuffer();
    for (var t = 0; t < 1000; t += 50) {
      if (b.wants(t)) b.add(KeyFrame(t, 1, 1, Uint8List(1)));
    }
    expect([for (final f in b.frames) f.tMs], [0, 200, 400, 600, 800]);
    expect(b.nearest(470)!.tMs, 400);
    expect(KeyFrameBuffer().nearest(0), isNull);
  });

  test('key moments: the first, middle and last rep', () {
    expect(keyMoments([]), isEmpty);
    expect(keyMoments([100]), [100]);
    expect(keyMoments([100, 900]), [100, 900]);
    expect(keyMoments([1, 2, 3, 4, 5, 6, 7]), [1, 4, 7]);
  });

  test('the contact sheet is one JPEG, tiles turned upright', () {
    final frames = [
      for (var i = 0; i < 3; i++) KeyFrame(i, 240, 160, Uint8List(240 * 160)),
    ];
    final jpeg = contactSheet(frames, rotationDeg: 90);
    final back = img.decodeJpg(jpeg)!;
    // Each 240x160 tile turned to 160x240, three side by side with 4 px gaps.
    expect(back.width, 160 * 3 + 8);
    expect(back.height, 240);
    expect(jpeg.length, lessThan(30000));
  });
}
