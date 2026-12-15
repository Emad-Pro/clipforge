import 'package:flutter/material.dart';
import 'package:frameforge/frameforge.dart';

import 'demos.dart';
import 'save.dart';

/// Previews one composition and renders it to MP4.
class DemoPage extends StatefulWidget {
  const DemoPage({super.key, required this.demo});

  final Demo demo;

  @override
  State<DemoPage> createState() => _DemoPageState();
}

class _DemoPageState extends State<DemoPage> {
  final VideoCompositionController _player = VideoCompositionController();
  VideoQuality _quality = VideoQuality.high;
  RenderJob? _job;
  RenderResult? _result;
  String? _error;

  @override
  void dispose() {
    _job?.cancel();
    _player.dispose();
    super.dispose();
  }

  Future<void> _render() async {
    final Demo demo = widget.demo;
    final String path = await outputPathFor(demo.fileName);
    final RenderJob job = VideoRenderer.start(
      demo.composition,
      output:
          rendersToFile ? RenderOutput.file(path) : const RenderOutput.memory(),
      settings: RenderSettings(scale: demo.scale, quality: _quality),
    );
    setState(() {
      _job = job;
      _result = null;
      _error = null;
    });
    try {
      final RenderResult result = await job.result;
      if (result.bytes != null) await download(result.bytes!, demo.fileName);
      if (mounted) setState(() => _result = result);
    } on RenderCancelledException {
      // The user pressed cancel; nothing to report.
    } on FrameforgeException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _job = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final Demo demo = widget.demo;
    return Scaffold(
      appBar: AppBar(title: Text(demo.title)),
      body: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final bool wide = constraints.maxWidth > 860;
          final Widget player = ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: ColoredBox(
              color: Colors.black,
              child: VideoCompositionPlayer(
                composition: demo.composition,
                controller: _player,
              ),
            ),
          );
          final Widget panel = _Panel(
            demo: demo,
            quality: _quality,
            onQuality: _job == null
                ? (VideoQuality q) => setState(() => _quality = q)
                : null,
            job: _job,
            result: _result,
            error: _error,
            onRender: _job == null ? _render : null,
          );
          if (wide) {
            return Padding(
              padding: const EdgeInsets.all(24),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(flex: 3, child: player),
                  const SizedBox(width: 24),
                  SizedBox(width: 340, child: panel),
                ],
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: <Widget>[
              SizedBox(height: constraints.maxHeight * 0.55, child: player),
              const SizedBox(height: 16),
              panel,
            ],
          );
        },
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.demo,
    required this.quality,
    required this.onQuality,
    required this.job,
    required this.result,
    required this.error,
    required this.onRender,
  });

  final Demo demo;
  final VideoQuality quality;
  final ValueChanged<VideoQuality>? onQuality;
  final RenderJob? job;
  final RenderResult? result;
  final String? error;
  final VoidCallback? onRender;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final VideoComposition c = demo.composition;
    final int width = (c.size.width * demo.scale).round();
    final int height = (c.size.height * demo.scale).round();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(demo.subtitle, style: text.bodyMedium),
        const SizedBox(height: 8),
        Text(
          '$width×$height · ${c.fps} fps · '
          '${(c.duration.inMilliseconds / 1000).toStringAsFixed(1)} s · '
          '${c.frameCount} frames',
          style: text.bodySmall,
        ),
        const SizedBox(height: 24),
        Text('Quality', style: text.labelLarge),
        const SizedBox(height: 8),
        SegmentedButton<VideoQuality>(
          segments: const <ButtonSegment<VideoQuality>>[
            ButtonSegment<VideoQuality>(
                value: VideoQuality.low, label: Text('Low')),
            ButtonSegment<VideoQuality>(
                value: VideoQuality.medium, label: Text('Medium')),
            ButtonSegment<VideoQuality>(
                value: VideoQuality.high, label: Text('High')),
          ],
          selected: <VideoQuality>{quality},
          onSelectionChanged: onQuality == null
              ? null
              : (Set<VideoQuality> s) => onQuality!(s.single),
        ),
        const SizedBox(height: 24),
        if (job == null)
          FilledButton.icon(
            onPressed: onRender,
            icon: const Icon(Icons.movie_creation_outlined),
            label: const Text('Render MP4'),
          )
        else
          _Progress(job: job!),
        if (error != null) ...<Widget>[
          const SizedBox(height: 16),
          Text(error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
        if (result != null) ...<Widget>[
          const SizedBox(height: 16),
          _ResultCard(result: result!),
        ],
      ],
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.job});

  final RenderJob job;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: job,
      builder: (BuildContext context, Widget? _) {
        final RenderProgress p = job.progress;
        final Duration? left = p.remaining;
        final String status = switch (p.phase) {
          RenderPhase.preparing => 'Preparing…',
          RenderPhase.rendering => 'Frame ${p.framesDone} of ${p.frameCount}'
              ' · ${p.framesPerSecond.toStringAsFixed(1)} fps'
              '${left == null ? '' : ' · ${left.inSeconds + 1} s left'}',
          RenderPhase.finishing => 'Finishing the file…',
          RenderPhase.done => 'Done',
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            LinearProgressIndicator(
                value: p.fraction,
                minHeight: 8,
                borderRadius: BorderRadius.circular(4)),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Expanded(child: Text(status)),
                TextButton(onPressed: job.cancel, child: const Text('Cancel')),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.result});

  final RenderResult result;

  @override
  Widget build(BuildContext context) {
    final int bytes = result.size ?? 0;
    final String size = bytes > 1024 * 1024
        ? '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB'
        : '${(bytes / 1024).toStringAsFixed(0)} KB';
    final String? path = result.path;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Icon(Icons.check_circle, color: Colors.greenAccent),
                const SizedBox(width: 8),
                Text(
                    'Rendered in ${(result.elapsed.inMilliseconds / 1000).toStringAsFixed(1)} s'),
              ],
            ),
            const SizedBox(height: 8),
            Text('$size · ${result.width}×${result.height}'
                '${result.hasAudio ? ' · with sound' : ''}'),
            if (result.encoderName != null) Text(result.encoderName!),
            for (final String w in result.warnings) Text(w),
            if (path != null) ...<Widget>[
              const SizedBox(height: 8),
              SelectableText(path,
                  style: Theme.of(context).textTheme.bodySmall),
              TextButton.icon(
                onPressed: () => reveal(path),
                icon: const Icon(Icons.folder_open),
                label: const Text('Show in folder'),
              ),
            ] else
              const Text('Saved to your downloads.'),
          ],
        ),
      ),
    );
  }
}
