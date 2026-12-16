## 0.1.1

- The preview player's controls are now drawn with plain widgets, so
  `VideoCompositionPlayer` no longer imports `package:flutter/material.dart`
  (deprecated since Flutter 3.47) and works without a `MaterialApp`. The play
  button and the scrubber keep their screen-reader labels.
- Shorter package description.

## 0.1.0

First release.

- `VideoComposition`: a video described by a size, a frame rate, a duration
  and a widget builder, with background, text direction, locale and sound.
- Frame-driven animation: `VideoFrame.of(context)` with `interval`, `spring`
  and `progress`, plus `interpolate`, `interpolateColor` and
  `interpolateOffset`.
- Timeline widgets: `Sequence`, `Loop`, `Freeze` and `Series` with `fade`,
  `slide` and `zoom` transitions.
- Sound: `AudioClip` from assets, files or bytes, with start, trim, duration,
  volume, fades and looping, mixed at 48 kHz stereo through a soft limiter and
  encoded to AAC.
- `VideoFont` and `FontSource`: fonts loaded at run time from assets, files,
  bytes or URLs, before the first frame of a render or a preview.
- `VideoRenderer.render` and `VideoRenderer.start` with progress, time left
  and cancel, to a file or to memory. `RenderHold` delays a frame until its
  data is ready.
- `VideoCompositionPlayer` and `VideoCompositionController` for a live,
  frame-accurate preview.
- Encoders: MediaCodec on Android, Media Foundation on Windows, and WebCodecs
  with a Dart MP4 muxer on the web (JavaScript and WebAssembly builds). iOS
  and macOS follow in a later release.
- `Mp4Info` reads the tracks, size and duration of an MP4 file.
