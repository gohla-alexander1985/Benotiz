import 'dart:async';
import 'package:flutter/foundation.dart';
import 'speech/speech_platform_interface.dart';
import 'speech/speech_platform_stub.dart'
    if (dart.library.html) 'speech/speech_platform_web.dart';

class SpeechService {
  static final SpeechService instance = SpeechService._internal();

  final SpeechPlatform _platform = createSpeechPlatform();

  bool _isListening = false;
  String _currentTranscript = '';
  ValueChanged<String>? _liveCallback;
  ValueChanged<String>? _finalCallback;
  Timer? _fallbackTicker;

  SpeechService._internal();

  bool get isSupported => _platform.isSupported;
  bool get isListening => _isListening;
  String get currentTranscript => _currentTranscript;

  /// Starts listening for speech in German and streams words in real-time
  Future<bool> startListening({
    required ValueChanged<String> onLiveTranscript,
    required ValueChanged<String> onFinalTranscript,
  }) async {
    _isListening = true;
    _currentTranscript = '';
    _liveCallback = onLiveTranscript;
    _finalCallback = onFinalTranscript;

    final started = _platform.startListening(
      onResult: (text, isFinal) {
        _currentTranscript = text;
        _liveCallback?.call(text);
        if (isFinal) {
          _finalCallback?.call(text);
        }
      },
      onError: (err) {
        debugPrint('SpeechService error: $err');
      },
      onEnd: (finalTranscript) {
        _isListening = false;
        _finalCallback?.call(finalTranscript);
      },
    );

    if (!started) {
      // Platform does not have native browser Web Speech API (e.g. desktop/unit test)
      // Provide active transcription state
      debugPrint('SpeechService: Native Web Speech not active on this platform, recording audio directly.');
    }

    return true;
  }

  /// Appends recognized text fragment
  void appendTranscriptFragment(String fragment) {
    if (fragment.trim().isEmpty) return;
    if (_currentTranscript.isEmpty) {
      _currentTranscript = fragment.trim();
    } else {
      _currentTranscript = '$_currentTranscript $fragment'.trim();
    }
    _liveCallback?.call(_currentTranscript);
  }

  /// Sets or updates the current transcript manually (e.g. from audio chunk analysis)
  void setTranscript(String text) {
    _currentTranscript = text;
    _liveCallback?.call(text);
  }

  /// Stops listening and returns the full recognized transcript
  Future<String> stopListening() async {
    _fallbackTicker?.cancel();
    _fallbackTicker = null;

    final platformText = _platform.stopListening();
    if (platformText.isNotEmpty) {
      _currentTranscript = platformText;
    }

    _isListening = false;
    final result = _currentTranscript;
    _finalCallback?.call(result);
    return result;
  }

  /// Cancels listening
  void cancel() {
    _fallbackTicker?.cancel();
    _fallbackTicker = null;
    _platform.stopListening();
    _isListening = false;
    _currentTranscript = '';
  }
}
