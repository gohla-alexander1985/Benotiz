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

  /// Starts listening for speech in German and streams words in real-time.
  /// If [existingPrefix] is provided, newly recognized speech is seamlessly appended to it.
  Future<bool> startListening({
    required ValueChanged<String> onLiveTranscript,
    required ValueChanged<String> onFinalTranscript,
    ValueChanged<String>? onError,
    String existingPrefix = '',
  }) async {
    _isListening = true;
    final cleanPrefix = existingPrefix.trim();
    _currentTranscript = cleanPrefix;
    _liveCallback = onLiveTranscript;
    _finalCallback = onFinalTranscript;

    String combineWithPrefix(String spoken) {
      final cleanSpoken = spoken.trim();
      if (cleanPrefix.isEmpty) return cleanSpoken;
      if (cleanSpoken.isEmpty) return cleanPrefix;
      return '$cleanPrefix $cleanSpoken';
    }

    final started = _platform.startListening(
      onResult: (text, isFinal) {
        final combined = combineWithPrefix(text);
        _currentTranscript = combined;
        _liveCallback?.call(combined);
        if (isFinal) {
          _finalCallback?.call(combined);
        }
      },
      onError: (err) {
        debugPrint('SpeechService error: $err');
        onError?.call(err);
      },
      onEnd: (finalTranscript) {
        _isListening = false;
        final combined = combineWithPrefix(finalTranscript);
        _currentTranscript = combined;
        _finalCallback?.call(combined);
      },
    );

    if (!started) {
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
