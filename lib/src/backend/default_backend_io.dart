import 'backend.dart';
import 'method_channel_backend.dart';

/// The backend of the native platforms.
FrameforgeBackend createDefaultBackend() => MethodChannelBackend();
