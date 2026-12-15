import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frameforge/frameforge.dart';
import 'package:frameforge_example/src/demos.dart';
import 'package:integration_test/integration_test.dart';

/// Renders every demo of the gallery at full size and checks the files.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  for (final Demo demo in demos) {
    testWidgets('renders ${demo.title}', (WidgetTester tester) async {
      final String path =
          '${Directory.systemTemp.path}${Platform.pathSeparator}${demo.fileName}';
      final RenderResult result = await VideoRenderer.render(
        demo.composition,
        output: RenderOutput.file(path),
        settings: RenderSettings(scale: demo.scale),
      );
      final double fps =
          result.frameCount * 1000 / result.elapsed.inMilliseconds;
      debugPrint('${demo.title}: ${result.width}x${result.height}, '
          '${result.frameCount} frames in ${result.elapsed.inMilliseconds} ms '
          '(${fps.toStringAsFixed(1)} fps), ${result.size} bytes, '
          '${result.encoderName} -> $path');
      final Mp4Info info = Mp4Info.parse(await File(path).readAsBytes());
      expect(info.video!.sampleCount, demo.composition.frameCount);
      expect(info.video!.width, result.width);
      expect(info.audio != null, demo.composition.audio.isNotEmpty);
    });
  }
}
