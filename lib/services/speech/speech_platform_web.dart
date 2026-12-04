// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:html' as html;
import 'package:flutter/foundation.dart';
import 'speech_platform_interface.dart';

class SpeechPlatformWeb implements SpeechPlatform {
  html.SpeechRecognition? _recognition;
  int _sessionId = 0;
  bool _isListening = false;
  bool _explicitlyStopped = false;
  int _consecutiveQuickRestarts = 0;

  String _accumulatedTranscript = '';
  String _sessionFinalTranscript = '';
  String _sessionInterimTranscript = '';

  Timer? _restartTimer;
  Timer? _watchdogTimer;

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
    _consecutiveQuickRestarts = 0;
    _accumulatedTranscript = '';
    _sessionFinalTranscript = '';
    _sessionInterimTranscript = '';
    _onResultCallback = onResult;
    _onErrorCallback = onError;
    _onEndCallback = onEnd;

    try {
      _stopCurrentInternal();
      _startSession();
      _startWatchdog();
      return true;
    } catch (e) {
      debugPrint('SpeechPlatformWeb start error: $e');
      onError(e.toString());
      return false;
    }
  }

  void _startWatchdog() {
    _watchdogTimer?.cancel();
    _watchdogTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (_explicitlyStopped) {
        _watchdogTimer?.cancel();
        _watchdogTimer = null;
        return;
      }
      // If browser silently dropped recognition while user is still recording, restart cleanly
      if (!_isListening && _restartTimer == null) {
        debugPrint('Web Speech watchdog: restarting stalled session');
        _startSession();
      }
    });
  }

  String _mergeTranscript(String base, String addition) {
    final cleanBase = base.trim();
    final cleanAdd = addition.trim();
    if (cleanBase.isEmpty) return cleanAdd;
    if (cleanAdd.isEmpty) return cleanBase;

    // Avoid accidental duplicate tail/head overlap on mobile Chrome session restarts
    final lowerBase = cleanBase.toLowerCase();
    final lowerAdd = cleanAdd.toLowerCase();
    if (lowerBase.endsWith(lowerAdd)) {
      return cleanBase;
    }
    return '$cleanBase $cleanAdd';
  }

  void _commitSessionTranscript() {
    final sessionCombined = _mergeTranscript(_sessionFinalTranscript, _sessionInterimTranscript);
    if (sessionCombined.isNotEmpty) {
      _accumulatedTranscript = _mergeTranscript(_accumulatedTranscript, sessionCombined);
    }
    _sessionFinalTranscript = '';
    _sessionInterimTranscript = '';
  }

  String _currentFullTranscript() {
    final sessionCombined = _mergeTranscript(_sessionFinalTranscript, _sessionInterimTranscript);
    return _mergeTranscript(_accumulatedTranscript, sessionCombined);
  }

  void _scheduleRestart({int? delayMs}) {
    if (_explicitlyStopped) return;
    _restartTimer?.cancel();

    // Gentle backoff only when consecutive empty restarts happen rapidly, capped at 1200ms
    final effectiveDelay = delayMs ??
        (_consecutiveQuickRestarts <= 2
            ? 250
            : (_consecutiveQuickRestarts <= 5 ? 550 : 1000));

    _restartTimer = Timer(Duration(milliseconds: effectiveDelay), () {
      _restartTimer = null;
      if (!_explicitlyStopped) {
        _startSession();
      }
    });
  }

  void _startSession() {
    if (_explicitlyStopped) return;

    _sessionId++;
    final int mySession = _sessionId;

    try {
      // Detach old recognition cleanly without letting its late events affect the new session
      final oldRec = _recognition;
      _recognition = null;
      if (oldRec != null) {
        try {
          oldRec.abort();
        } catch (_) {}
      }

      final rec = html.SpeechRecognition();
      rec.continuous = true;
      rec.interimResults = true;
      rec.lang = 'de-DE';
      rec.maxAlternatives = 1;

      rec.onResult.listen((event) {
        if (mySession != _sessionId || _explicitlyStopped) return;
        try {
          final results = event.results;
          if (results == null) return;

          _consecutiveQuickRestarts = 0;

          final finalSegments = <String>[];
          final interimSegments = <String>[];
          bool hasFinal = false;

          for (int i = 0; i < results.length; i++) {
            final res = results[i];
            if ((res.length ?? 0) > 0) {
              final item = res.item(0);
              final transcript = (item.transcript ?? '').trim();
              if (transcript.isEmpty) continue;

              if (res.isFinal == true) {
                // Guard against Android Chrome repeating the exact same final segment consecutively
                if (finalSegments.isEmpty ||
                    finalSegments.last.toLowerCase() != transcript.toLowerCase()) {
                  finalSegments.add(transcript);
                }
                hasFinal = true;
              } else {
                interimSegments.add(transcript);
              }
            }
          }

          _sessionFinalTranscript = finalSegments.join(' ').trim();
          _sessionInterimTranscript = interimSegments.join(' ').trim();

          final full = _currentFullTranscript();
          if (full.isNotEmpty) {
            _onResultCallback?.call(full, hasFinal);
          }
        } catch (e) {
          debugPrint('Error in SpeechRecognition.onResult: $e');
        }
      });

      rec.onError.listen((event) {
        if (mySession != _sessionId || _explicitlyStopped) return;
        try {
          final dynamic dynEvent = event;
          final String errorType = (dynEvent.error as String?) ?? '';
          debugPrint('Web Speech onError: $errorType');

          if (errorType == 'not-allowed' || errorType == 'service-not-allowed') {
            _explicitlyStopped = true;
            _isListening = false;
            _watchdogTimer?.cancel();
            _restartTimer?.cancel();
            _onErrorCallback?.call(
              'Mikrofon-Berechtigung im Browser nicht erteilt. Bitte erlaube den Mikrofonzugriff.',
            );
            return;
          }

          // Non-fatal / transient errors ('no-speech', 'aborted', 'network', transient 'audio-capture'):
          // Keep recording alive until user explicitly stops!
          if (errorType == 'network' || errorType == 'audio-capture' || errorType == 'aborted') {
            _isListening = false;
            _commitSessionTranscript();
            _consecutiveQuickRestarts++;
            _scheduleRestart(delayMs: 600);
          }
        } catch (e) {
          debugPrint('Error reading speech error event: $e');
        }
      });

      rec.onEnd.listen((_) {
        if (mySession != _sessionId) return;
        debugPrint('Web Speech onEnd (stopped: $_explicitlyStopped)');

        // Preserve every recognized word from the ended session before restarting
        final hadText = _sessionFinalTranscript.isNotEmpty || _sessionInterimTranscript.isNotEmpty;
        _commitSessionTranscript();
        _isListening = false;

        if (!_explicitlyStopped) {
          if (!hadText) {
            _consecutiveQuickRestarts++;
          } else {
            _consecutiveQuickRestarts = 0;
          }
          // Emit preserved accumulated transcript so UI stays completely synced
          if (_accumulatedTranscript.isNotEmpty) {
            _onResultCallback?.call(_accumulatedTranscript, true);
          }
          // Seamless continuous restart so recording continues indefinitely until user clicks Stop
          _scheduleRestart();
        } else {
          final total = _accumulatedTranscript.trim();
          _onEndCallback?.call(total);
        }
      });

      _recognition = rec;
      rec.start();
      _isListening = true;
    } catch (e) {
      debugPrint('SpeechRecognition create/start exception: $e');
      _isListening = false;
      if (!_explicitlyStopped) {
        _consecutiveQuickRestarts++;
        _scheduleRestart(delayMs: 700);
      } else {
        _onErrorCallback?.call(e.toString());
      }
    }
  }

  void _stopCurrentInternal() {
    _sessionId++;
    _restartTimer?.cancel();
    _restartTimer = null;
    if (_recognition != null) {
      try {
        _recognition!.stop();
      } catch (_) {}
      _recognition = null;
    }
    _isListening = false;
  }

  @override
  String stopListening() {
    _explicitlyStopped = true;
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    _restartTimer?.cancel();
    _restartTimer = null;

    _commitSessionTranscript();
    _stopCurrentInternal();

    final result = _accumulatedTranscript.trim();
    _onEndCallback?.call(result);
    return result;
  }
}

SpeechPlatform createSpeechPlatform() => SpeechPlatformWeb();
