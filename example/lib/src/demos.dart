import 'package:frameforge/frameforge.dart';

import '../demos/arabic_quote.dart';
import '../demos/logo_sting.dart';
import '../demos/year_in_review.dart';

/// One composition of the gallery.
class Demo {
  const Demo({
    required this.title,
    required this.subtitle,
    required this.fileName,
    required this.build,
    this.scale = 2,
  });

  final String title;
  final String subtitle;
  final String fileName;
  final VideoComposition Function() build;

  /// Render scale: the compositions are designed at half size.
  final double scale;

  static final Expando<VideoComposition> _built = Expando<VideoComposition>();

  /// The composition, built once.
  VideoComposition get composition => _built[this] ??= build();
}

final List<Demo> demos = <Demo>[
  const Demo(
    title: 'Year in review',
    subtitle: '1080×1920 story · Series with fades, counters, springs',
    fileName: 'year_in_review.mp4',
    build: yearInReview,
  ),
  const Demo(
    title: 'Arabic quote',
    subtitle: '1080×1080 · right-to-left text revealed word by word',
    fileName: 'arabic_quote.mp4',
    build: arabicQuote,
  ),
  const Demo(
    title: 'Logo sting',
    subtitle: '1280×720 · spring physics and a synthesised sound track',
    fileName: 'logo_sting.mp4',
    build: logoSting,
  ),
];
