import 'backend.dart';
import 'method_channel_backend.dart';

/// The backend of Android, iOS, macOS and Windows.
FrameforgeBackend createDefaultBackend() => MethodChannelBackend();
