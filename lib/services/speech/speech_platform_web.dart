// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:html' as html;
import 'package:flutter/foundation.dart';
import 'speech_platform_interface.dart';

class SpeechPlatformWeb implements SpeechPlatform {
  html.SpeechRecognition? _recognition;
  bool _isListening = false;
  bool _explicitlyStopped = false;
  String _accumulatedTranscript = '';
  String _sessionTranscript = '';
  Timer? _restartTimer;
  void Function(String text, bool isFinal)? _onResultCallback;
  void Function(String error)? _onErrorCallback;
  void Function(String finalTranscript)? _onEndCallback;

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

    _explicitlyStopped = false;
    _accumulatedTranscript = '';
    _sessionTranscript = '';
    _onResultCallback = onResult;
    _onErrorCallback = onError;
    _onEndCallback = onEnd;

    try {
      _stopCurrent();
      _startSession();
      return true;
    } catch (e) {
      debugPrint('SpeechPlatformWeb start error: $e');
      onError(e.toString());
      return false;
    }
  }

  void _startSession() {
    if (_explicitlyStopped) return;

    try {
      if (_recognition != null) {
        try {
          _recognition!.abort();
        } catch (_) {}
      }

      final rec = html.SpeechRecognition();
      rec.continuous = true;
      rec.interimResults = true;
      rec.lang = 'de-DE';
      rec.maxAlternatives = 1;

      rec.onResult.listen((event) {
        try {
          final results = event.results;
          if (results == null) return;

          String interim = '';
          String finalTrans = '';
          bool hasFinal = false;

          for (int i = 0; i < results.length; i++) {
            final res = results[i];
            if ((res.length ?? 0) > 0) {
              final item = res.item(0);
              final transcript = item.transcript ?? '';
              if (res.isFinal == true) {
                finalTrans += '$transcript ';
                hasFinal = true;
              } else {
                interim += transcript;
              }
            }
          }

          _sessionTranscript = ('$finalTrans $interim').trim();
          final full = _accumulatedTranscript.isNotEmpty
              ? (_sessionTranscript.isNotEmpty
                  ? '$_accumulatedTranscript $_sessionTranscript'
                  : _accumulatedTranscript)
              : _sessionTranscript;

          _onResultCallback?.call(full.trim(), hasFinal);
        } catch (e) {
          debugPrint('Error in SpeechRecognition.onResult: $e');
        }
      });

      rec.onError.listen((event) {
        try {
          final dynamic dynEvent = event;
          final String errorType = (dynEvent.error as String?) ?? '';
          debugPrint('Web Speech onError: $errorType');

          // 'no-speech' is triggered when the user pauses. Not a fatal error.
          if (errorType == 'no-speech') {
            return;
          }

          if (errorType == 'not-allowed' || errorType == 'service-not-allowed') {
            _explicitlyStopped = true;
            _isListening = false;
            _onErrorCallback?.call(
              'Mikrofon-Berechtigung im Browser nicht erteilt. Bitte erlaube den Mikrofonzugriff.',
            );
            return;
          }

          if (errorType == 'audio-capture') {
            _onErrorCallback?.call(
              'Mikrofon wird bereits von einer anderen Funktion verwendet.',
            );
            return;
          }
        } catch (e) {
          debugPrint('Error reading speech error event: $e');
        }
      });

      rec.onEnd.listen((_) {
        debugPrint('Web Speech onEnd (isListening: $_isListening, stopped: $_explicitlyStopped)');

        // Merge this session's finalized words
        if (_sessionTranscript.trim().isNotEmpty) {
          _accumulatedTranscript = _accumulatedTranscript.isNotEmpty
              ? '$_accumulatedTranscript $_sessionTranscript'.trim()
              : _sessionTranscript.trim();
          _sessionTranscript = '';
        }

        if (_isListening && !_explicitlyStopped) {
          // Continuous restart after Chrome's silence timeout
          _restartTimer?.cancel();
          _restartTimer = Timer(const Duration(milliseconds: 150), () {
            if (_isListening && !_explicitlyStopped) {
              try {
                _startSession();
              } catch (e) {
                debugPrint('Web Speech restart exception: $e');
              }
            }
          });
        } else {
          _isListening = false;
          final total = _accumulatedTranscript.trim();
          _onEndCallback?.call(total);
        }
      });

      rec.start();
      _recognition = rec;
      _isListening = true;
    } catch (e) {
      debugPrint('SpeechRecognition create/start exception: $e');
      _onErrorCallback?.call(e.toString());
    }
  }

  void _stopCurrent() {
    _restartTimer?.cancel();
    _restartTimer = null;
    if (_recognition != null) {
      try {
        _recognition!.stop();
      } catch (_) {}
    }
    _isListening = false;
  }

  @override
  String stopListening() {
    _explicitlyStopped = true;
    _isListening = false;
    _restartTimer?.cancel();
    _restartTimer = null;

    try {
      _recognition?.stop();
    } catch (_) {}

    if (_sessionTranscript.trim().isNotEmpty) {
      _accumulatedTranscript = _accumulatedTranscript.isNotEmpty
          ? '$_accumulatedTranscript $_sessionTranscript'.trim()
          : _sessionTranscript.trim();
      _sessionTranscript = '';
    }

    final result = _accumulatedTranscript.trim();
    _onEndCallback?.call(result);
    return result;
  }
}

SpeechPlatform createSpeechPlatform() => SpeechPlatformWeb();
