abstract class SpeechPlatform {
  bool get isSupported;
  bool startListening({
    required void Function(String text, bool isFinal) onResult,
    required void Function(String error) onError,
    required void Function(String finalTranscript) onEnd,
  });
  String stopListening();
}
