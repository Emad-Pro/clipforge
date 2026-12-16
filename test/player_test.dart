import 'package:clipforge/clipforge.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

VideoComposition _clip() => VideoComposition(
      size: const Size(320, 180),
      duration: const Duration(seconds: 2),
      builder: (BuildContext context, VideoFrame frame) =>
          const ColoredBox(color: Color(0xFF223344)),
    );

void main() {
  // The player needs no MaterialApp: it is built from plain widgets.
  Widget host(VideoCompositionController controller) => Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 640,
            height: 360,
            child: VideoCompositionPlayer(
              composition: _clip(),
              controller: controller,
            ),
          ),
        ),
      );

  testWidgets('the play button toggles playback', (WidgetTester tester) async {
    final VideoCompositionController controller =
        VideoCompositionController(autoplay: false);
    addTearDown(controller.dispose);
    await tester.pumpWidget(host(controller));
    expect(controller.isPlaying, isFalse);
    expect(find.bySemanticsLabel('Play'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Play'));
    await tester.pump();
    expect(controller.isPlaying, isTrue);
    expect(find.bySemanticsLabel('Pause'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Pause'));
    await tester.pump();
    expect(controller.isPlaying, isFalse);
  });

  testWidgets('tapping and dragging the scrubber seeks',
      (WidgetTester tester) async {
    final VideoCompositionController controller =
        VideoCompositionController(autoplay: false);
    addTearDown(controller.dispose);
    await tester.pumpWidget(host(controller));

    final Finder scrubber = find.byWidgetPredicate(
      (Widget w) => w is Semantics && (w.properties.slider ?? false),
    );
    expect(scrubber, findsOneWidget);
    final Rect box = tester.getRect(scrubber);

    await tester.tapAt(Offset(box.right - 1, box.center.dy));
    await tester.pump();
    expect(controller.value, 59); // the last frame

    await tester.dragFrom(
      Offset(box.right - 1, box.center.dy),
      Offset(-box.width, 0),
    );
    await tester.pump();
    expect(controller.value, 0);

    await tester.tapAt(box.center);
    await tester.pump();
    expect(controller.value, inInclusiveRange(27, 32));
  });
}
