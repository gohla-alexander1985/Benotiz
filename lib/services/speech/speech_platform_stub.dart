import 'speech_platform_interface.dart';

class SpeechPlatformImpl implements SpeechPlatform {
  @override
  bool get isSupported => false;

  @override
  bool startListening({
    required void Function(String text, bool isFinal) onResult,
    required void Function(String error) onError,
    required void Function(String finalTranscript) onEnd,
  }) {
    return false;
  }

  @override
  String stopListening() {
    return '';
  }
}

SpeechPlatform createSpeechPlatform() => SpeechPlatformImpl();
