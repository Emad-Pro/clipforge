import 'package:flutter/material.dart';
import 'package:frameforge/frameforge.dart';

import 'src/demo_page.dart';
import 'src/demos.dart';
import 'src/self_check.dart';

void main() => runApp(const FrameforgeExample());

class FrameforgeExample extends StatelessWidget {
  const FrameforgeExample({super.key});

  @override
  Widget build(BuildContext context) {
    final bool selfCheck = Uri.base.queryParameters.containsKey('selfcheck');
    return MaterialApp(
      title: 'frameforge',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFF7C5CFF),
        useMaterial3: true,
      ),
      home: selfCheck ? const SelfCheckPage() : const GalleryPage(),
    );
  }
}

class GalleryPage extends StatelessWidget {
  const GalleryPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('frameforge'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Check this device',
            icon: const Icon(Icons.fact_check_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SelfCheckPage()),
            ),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final int columns = (constraints.maxWidth / 360).floor().clamp(1, 3);
          return GridView.builder(
            padding: const EdgeInsets.all(16),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: 16,
              crossAxisSpacing: 16,
              childAspectRatio: 0.82,
            ),
            itemCount: demos.length,
            itemBuilder: (BuildContext context, int i) => _DemoCard(demos[i]),
          );
        },
      ),
    );
  }
}

class _DemoCard extends StatelessWidget {
  const _DemoCard(this.demo);

  final Demo demo;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => DemoPage(demo: demo)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: ColoredBox(
                color: Colors.black,
                child: IgnorePointer(
                  child: VideoCompositionPlayer(
                    composition: demo.composition,
                    showControls: false,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(demo.title, style: text.titleMedium),
                  const SizedBox(height: 4),
                  Text(demo.subtitle, style: text.bodySmall),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
