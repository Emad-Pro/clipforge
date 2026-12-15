# Contributing

Thank you for helping. A bug report with the smallest composition that shows
the problem, and the platform it happened on, is the most useful thing you
can send.

## How the code is laid out

| Folder | What it holds |
| --- | --- |
| `lib/src/core` | Compositions, `VideoFrame`, timeline widgets, `RenderHold` |
| `lib/src/render` | The offscreen stage and the render loop |
| `lib/src/audio` | WAV decoding, resampling and the mixer |
| `lib/src/backend` | The interface every encoder implements, and the method channel |
| `lib/src/mp4` | The MP4 muxer used on the web, and `Mp4Info` |
| `lib/src/web` | WebCodecs bindings and the web encoder |
| `android`, `windows` | The native encoders |
| `darwin` | The iOS and macOS encoder, not released yet: enable it in `pubspec.yaml` to work on it |

Dart decides everything it can: frame timing, mixing, validation and errors.
The native code only encodes frames and sound and decodes compressed audio,
through the methods of `dev.frameforge/encoder`.

## Making a change

1. Open an issue first for anything bigger than a fix, so we can agree on the
   API before you write it.
2. Keep the public API documented: `flutter analyze` reports any public
   member without a doc comment.
3. Add a test. Dart behaviour is tested against a fake encoder
   (`test/support/fake_backend.dart`).
4. Run the checks:

   ```sh
   dart format .
   flutter analyze
   flutter test
   ```

### Native changes

Run the integration tests in `example/` on each platform you touched. They
encode real files and decode them back:

```sh
cd example
flutter test integration_test/render_test.dart -d windows   # or macos, an emulator, a simulator
```

For the web, build the example and run the self-check in headless Chrome
(Node 22 or newer):

```sh
cd example
flutter build web --release          # and again with --wasm
node ../tool/web_self_check.mjs build/web
```

## Releasing (maintainers)

1. Update `version` in `pubspec.yaml` and add a `CHANGELOG.md` entry.
2. Merge to `main`, then push a tag: `git tag v0.2.0 && git push --tags`.
3. The `Publish` workflow publishes to pub.dev and creates the GitHub release.
