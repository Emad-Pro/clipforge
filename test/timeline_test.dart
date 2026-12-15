import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frameforge/frameforge.dart';

/// Shows the frame it sees as text, so tests can read it.
class _Probe extends StatelessWidget {
  const _Probe(this.name);

  final String name;

  @override
  Widget build(BuildContext context) {
    final VideoFrame f = VideoFrame.of(context);
    return Text('$name:${f.frame}/${f.frameCount}@${f.absoluteFrame}');
  }
}

Future<void> _show(WidgetTester tester, Widget child, int frame) async {
  final VideoComposition c = VideoComposition(
    size: const Size(400, 400),
    duration: const Duration(seconds: 4),
    builder: (_, __) => child,
  );
  await tester.pumpWidget(
    CompositionView(composition: c, frame: ValueNotifier<int>(frame)),
  );
}

List<String> _texts(WidgetTester tester) => tester
    .widgetList<Text>(find.byType(Text))
    .map((Text t) => t.data!)
    .toList();

void main() {
  testWidgets('Sequence shifts time and hides outside its window', (
    WidgetTester tester,
  ) async {
    const Widget seq = Sequence(
      from: Duration(seconds: 1),
      duration: Duration(seconds: 2),
      child: _Probe('s'),
    );
    await _show(tester, seq, 29);
    expect(_texts(tester), isEmpty);
    await _show(tester, seq, 30);
    expect(_texts(tester), <String>['s:0/60@30']);
    await _show(tester, seq, 89);
    expect(_texts(tester), <String>['s:59/60@89']);
    await _show(tester, seq, 90);
    expect(_texts(tester), isEmpty);
  });

  testWidgets('nested sequences keep the absolute frame', (
    WidgetTester tester,
  ) async {
    const Widget seq = Sequence(
      from: Duration(seconds: 1),
      child: Sequence(
        from: Duration(milliseconds: 500),
        child: _Probe('n'),
      ),
    );
    await _show(tester, seq, 50);
    expect(_texts(tester), <String>['n:5/75@50']);
  });

  testWidgets('Loop repeats and stops after its times', (
    WidgetTester tester,
  ) async {
    const Widget loop = Loop(
      period: Duration(seconds: 1),
      times: 2,
      child: _Probe('l'),
    );
    await _show(tester, loop, 35);
    expect(_texts(tester), <String>['l:5/30@35']);
    await _show(tester, loop, 60);
    expect(_texts(tester), isEmpty);
  });

  testWidgets('Freeze holds its moment', (WidgetTester tester) async {
    const Widget freeze = Freeze(at: Duration(seconds: 2), child: _Probe('f'));
    await _show(tester, freeze, 7);
    expect(_texts(tester), <String>['f:60/120@7']);
  });

  testWidgets('Series plays entries in order and overlaps transitions', (
    WidgetTester tester,
  ) async {
    const List<SeriesEntry> entries = <SeriesEntry>[
      SeriesEntry(duration: Duration(seconds: 1), child: _Probe('a')),
      SeriesEntry(duration: Duration(seconds: 1), child: _Probe('b')),
    ];
    const Widget cut = Series(children: entries);
    await _show(tester, cut, 29);
    expect(_texts(tester), <String>['a:29/30@29']);
    await _show(tester, cut, 30);
    expect(_texts(tester), <String>['b:0/30@30']);

    const SeriesTransition fade =
        SeriesTransition.fade(duration: Duration(milliseconds: 200));
    const Widget faded = Series(transition: fade, children: entries);
    await _show(tester, faded, 25);
    expect(_texts(tester), <String>['a:25/30@25', 'b:1/30@25']);
    expect(find.byType(Opacity), findsOneWidget);
    expect(
      Series.lengthOf(entries, transition: fade),
      const Duration(milliseconds: 1800),
    );
  });

  testWidgets('VideoFrame.of throws a clear error outside a composition', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const Directionality(
      textDirection: TextDirection.ltr,
      child: _Probe('x'),
    ));
    final Object? error = tester.takeException();
    expect(error, isA<FlutterError>());
    expect('$error', contains('outside a VideoComposition'));
  });
}
