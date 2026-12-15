# frameforge example

A gallery of three compositions made with frameforge:

- **Year in review**: a 1080×1920 story with a `Series` of scenes, counters
  and springs.
- **Arabic quote**: a 1080×1080 right-to-left card revealed word by word.
- **Logo sting**: a 1280×720 spring animation with a sound made in Dart.

Tap one to preview it live, pick a quality and render it. On desktop the video
is saved to Downloads, on phones to the app's documents, and on the web it is
downloaded.

```sh
flutter run -d windows     # or macos, an Android or iOS device, chrome
```

The integration tests encode real files on the device and decode them back:

```sh
flutter test integration_test/render_test.dart -d windows
flutter test integration_test/demos_test.dart -d windows
```

The demos are in [`lib/demos`](lib/demos). The Cairo font is under the SIL
Open Font License (`assets/fonts/OFL.txt`).
