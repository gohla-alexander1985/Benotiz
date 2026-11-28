// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'speech_platform_interface.dart';

class SpeechPlatformWeb implements SpeechPlatform {
  html.SpeechRecognition? _recognition;
  bool _isListening = false;
  String _currentTranscript = '';

  @override
  bool get isSupported => html.SpeechRecognition.supported;

  @override
  bool startListening({
    required void Function(String text, bool isFinal) onResult,
    required void Function(String error) onError,
    required void Function(String finalTranscript) onEnd,
  }) {
    if (!isSupported) {
      onError('Web Speech API wird von diesem Browser nicht unterstützt.');
      return false;
    }

    try {
      _stopCurrent();

      final rec = html.SpeechRecognition();
      rec.continuous = true;
      rec.interimResults = true;
      rec.lang = 'de-DE';

      rec.onResult.listen((event) {
        final results = event.results;
        if (results == null) return;

        String interim = '';
        String finalTrans = '';
        bool hasFinal = false;

        for (final res in results) {
          final item = res.item(0);
          final text = item.transcript ?? '';
          if (res.isFinal == true) {
            finalTrans += '$text ';
            hasFinal = true;
          } else {
            interim += text;
          }
        }

        final full = ('$finalTrans $interim').trim();
        _currentTranscript = full;
        onResult(full, hasFinal);
      });

      rec.onError.listen((event) {
        onError(event.toString());
      });

      rec.onEnd.listen((_) {
        _isListening = false;
        onEnd(_currentTranscript);
      });

      rec.start();
      _recognition = rec;
      _isListening = true;
      _currentTranscript = '';
      return true;
    } catch (e) {
      onError(e.toString());
      return false;
    }
  }

  void _stopCurrent() {
    if (_recognition != null && _isListening) {
      try {
        _recognition!.stop();
      } catch (_) {}
    }
    _isListening = false;
  }

  @override
  String stopListening() {
    _stopCurrent();
    return _currentTranscript;
  }
}

SpeechPlatform createSpeechPlatform() => SpeechPlatformWeb();
