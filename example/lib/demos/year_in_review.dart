import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:frameforge/frameforge.dart';

/// A vertical "year in review" story: three scenes joined by fades.
///
/// Designed at 540×960 and rendered at scale 2, so the video is 1080×1920
/// with every line drawn at full resolution.
VideoComposition yearInReview() {
  const SeriesTransition fade = SeriesTransition.fade();
  const List<SeriesEntry> scenes = <SeriesEntry>[
    SeriesEntry(duration: Duration(milliseconds: 3000), child: _TitleScene()),
    SeriesEntry(duration: Duration(milliseconds: 3800), child: _StatsScene()),
    SeriesEntry(duration: Duration(milliseconds: 3700), child: _ChartScene()),
  ];
  return VideoComposition(
    size: const Size(540, 960),
    duration: Series.lengthOf(scenes, transition: fade),
    background: const Color(0xFF0B1020),
    builder: (BuildContext context, VideoFrame frame) => const Stack(
      fit: StackFit.expand,
      children: <Widget>[
        _Backdrop(),
        Series(transition: fade, children: scenes),
      ],
    ),
  );
}

const Color _violet = Color(0xFF7C5CFF);
const Color _cyan = Color(0xFF22D3EE);
const Color _amber = Color(0xFFFBBF24);

/// Two soft lights drifting slowly behind every scene.
class _Backdrop extends StatelessWidget {
  const _Backdrop();

  @override
  Widget build(BuildContext context) {
    final double t = VideoFrame.of(context).seconds;
    return CustomPaint(painter: _BackdropPainter(t));
  }
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter(this.t);

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    void light(Offset centre, double radius, Color color) {
      canvas.drawCircle(
        centre,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: <Color>[
              color.withValues(alpha: 0.45),
              color.withValues(alpha: 0)
            ],
          ).createShader(Rect.fromCircle(center: centre, radius: radius)),
      );
    }

    light(
      Offset(
        size.width * (0.2 + 0.1 * math.sin(t * 0.7)),
        size.height * (0.25 + 0.05 * math.cos(t * 0.5)),
      ),
      size.width * 0.9,
      _violet,
    );
    light(
      Offset(
        size.width * (0.85 + 0.08 * math.cos(t * 0.6)),
        size.height * (0.8 + 0.05 * math.sin(t * 0.8)),
      ),
      size.width * 0.8,
      _cyan,
    );
  }

  @override
  bool shouldRepaint(_BackdropPainter old) => old.t != t;
}

class _TitleScene extends StatelessWidget {
  const _TitleScene();

  @override
  Widget build(BuildContext context) {
    final VideoFrame f = VideoFrame.of(context);
    final double pop = f.spring(damping: 12);
    final double rise = f.interval(
      const Duration(milliseconds: 500),
      const Duration(milliseconds: 1200),
      curve: Curves.easeOutCubic,
    );
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Transform.scale(
            scale: pop,
            child: ShaderMask(
              shaderCallback: (Rect r) => const LinearGradient(
                colors: <Color>[_violet, _cyan],
              ).createShader(r),
              child: const Text(
                '2026',
                style: TextStyle(
                  fontSize: 150,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                  letterSpacing: -4,
                  height: 1,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Opacity(
            opacity: rise,
            child: Transform.translate(
              offset: Offset(0, 40 * (1 - rise)),
              child: const Text(
                'Your year in review',
                style: TextStyle(fontSize: 30, color: Colors.white70),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatsScene extends StatelessWidget {
  const _StatsScene();

  static const List<(String, int, String, Color)> _stats =
      <(String, int, String, Color)>[
    ('Orders shipped', 12840, '', _violet),
    ('Happy customers', 3120, '', _cyan),
    ('Average rating', 49, '★', _amber),
  ];

  @override
  Widget build(BuildContext context) {
    final VideoFrame f = VideoFrame.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 44),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (int i = 0; i < _stats.length; i++)
            _StatRow(
              label: _stats[i].$1,
              value: _stats[i].$2,
              suffix: _stats[i].$3,
              color: _stats[i].$4,
              progress: f.interval(
                Duration(milliseconds: 200 + i * 450),
                Duration(milliseconds: 1700 + i * 450),
                curve: Curves.easeOutCubic,
              ),
            ),
        ],
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({
    required this.label,
    required this.value,
    required this.suffix,
    required this.color,
    required this.progress,
  });

  final String label;
  final int value;
  final String suffix;
  final Color color;
  final double progress;

  String get _number {
    final int shown = (value * progress).round();
    if (suffix == '★') return '${(shown / 10).toStringAsFixed(1)} ★';
    final String digits = '$shown';
    final StringBuffer out = StringBuffer();
    for (int i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
      out.write(digits[i]);
    }
    return out.toString();
  }

  @override
  Widget build(BuildContext context) {
    final double appear = (progress * 3).clamp(0.0, 1.0);
    return Opacity(
      opacity: appear,
      child: Transform.translate(
        offset: Offset(-30 * (1 - appear), 0),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 22),
          child: Row(
            children: <Widget>[
              Container(
                width: 8,
                height: 88,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(width: 24),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    _number,
                    style: const TextStyle(
                      fontSize: 58,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      height: 1.1,
                      fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    label,
                    style: const TextStyle(fontSize: 24, color: Colors.white60),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChartScene extends StatelessWidget {
  const _ChartScene();

  static const List<double> _months = <double>[
    0.32,
    0.41,
    0.38,
    0.52,
    0.61,
    0.58,
    0.67,
    0.74,
    0.7,
    0.83,
    0.91,
    1.0,
  ];

  @override
  Widget build(BuildContext context) {
    final VideoFrame f = VideoFrame.of(context);
    final double caption = f.interval(
      const Duration(milliseconds: 1900),
      const Duration(milliseconds: 2500),
      curve: Curves.easeOut,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(40, 120, 40, 120),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            'Growth, month by month',
            style: TextStyle(
              fontSize: 34,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 40),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                for (int i = 0; i < _months.length; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: FractionallySizedBox(
                        heightFactor: (_months[i] *
                                f.spring(
                                  delay: Duration(milliseconds: 300 + i * 70),
                                  damping: 14,
                                ))
                            .clamp(0.0, 1.2),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            gradient: LinearGradient(
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                              colors: <Color>[
                                _violet,
                                i == _months.length - 1 ? _amber : _cyan,
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 40),
          Opacity(
            opacity: caption,
            child: const Text(
              'Thank you for an amazing year.',
              style: TextStyle(fontSize: 28, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}
