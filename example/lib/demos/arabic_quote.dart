import 'package:flutter/material.dart';
import 'package:frameforge/frameforge.dart';

/// A square Arabic quote card: right-to-left text revealed word by word.
VideoComposition arabicQuote() => VideoComposition(
      size: const Size(540, 540),
      duration: const Duration(seconds: 6),
      background: const Color(0xFF0F172A),
      textDirection: TextDirection.rtl,
      locale: const Locale('ar'),
      // Loaded at run time. A FontSource can also be a file the user picked,
      // bytes, or a URL.
      fonts: const <VideoFont>[
        VideoFont('Cairo', <FontSource>[
          FontSource.asset('assets/fonts/Cairo-Regular.ttf'),
          FontSource.asset('assets/fonts/Cairo-Bold.ttf'),
        ]),
      ],
      builder: (BuildContext context, VideoFrame frame) => const _QuoteCard(),
    );

const String _quote = 'العلم في الصغر كالنقش على الحجر';
const String _source = 'مثل عربي';
const Color _gold = Color(0xFFE9C46A);

class _QuoteCard extends StatelessWidget {
  const _QuoteCard();

  @override
  Widget build(BuildContext context) {
    final VideoFrame f = VideoFrame.of(context);
    final List<String> words = _quote.split(' ');
    final double line = f.interval(
      const Duration(milliseconds: 2600),
      const Duration(milliseconds: 3400),
      curve: Curves.easeInOutCubic,
    );
    final double source = f.interval(
      const Duration(milliseconds: 3200),
      const Duration(milliseconds: 3900),
      curve: Curves.easeOut,
    );
    // Everything fades out together over the last half second.
    final double out = 1 -
        f.interval(
          f.duration - const Duration(milliseconds: 500),
          f.duration,
        );
    return Opacity(
      opacity: out,
      child: Padding(
        padding: const EdgeInsets.all(48),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '”',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 120,
                height: 0.8,
                color: _gold.withValues(
                    alpha: f.interval(
                        Duration.zero, const Duration(milliseconds: 400))),
              ),
            ),
            Wrap(
              spacing: 14,
              runSpacing: 4,
              children: <Widget>[
                for (int i = 0; i < words.length; i++)
                  _Word(
                    words[i],
                    progress: f.interval(
                      Duration(milliseconds: 400 + i * 300),
                      Duration(milliseconds: 900 + i * 300),
                      curve: Curves.easeOutCubic,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 28),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: SizedBox(
                width: 120 * line,
                height: 3,
                child: const ColoredBox(color: _gold),
              ),
            ),
            const SizedBox(height: 16),
            Opacity(
              opacity: source,
              child: const Text(
                _source,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 24,
                  color: Colors.white60,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Word extends StatelessWidget {
  const _Word(this.word, {required this.progress});

  final String word;
  final double progress;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: progress,
      child: Transform.translate(
        offset: Offset(0, 24 * (1 - progress)),
        child: Text(
          word,
          style: const TextStyle(
            fontFamily: 'Cairo',
            fontSize: 46,
            fontWeight: FontWeight.w700,
            color: Colors.white,
            height: 1.5,
          ),
        ),
      ),
    );
  }
}
