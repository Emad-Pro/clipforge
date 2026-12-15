import 'package:flutter_web_plugins/flutter_web_plugins.dart';

/// Registers clipforge on the web.
///
/// Nothing needs to be set up: the web backend is picked when the package
/// is compiled for the web. The class exists so that Flutter lists the web
/// among the plugin's platforms.
class ClipforgeWeb {
  /// Called by the generated plugin registrant.
  static void registerWith(Registrar registrar) {}
}
