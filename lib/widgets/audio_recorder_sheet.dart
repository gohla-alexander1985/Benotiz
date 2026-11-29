import 'dart:async';
import 'package:flutter/material.dart';
import '../services/ai_service.dart';
import '../services/audio_service.dart';
import '../services/speech_service.dart';
import '../services/task_service.dart';

class AudioRecorderSheet extends StatefulWidget {
  final Function(String transcription) onTranscriptionComplete;
  final Function(String liveText)? onLiveTranscription;

  const AudioRecorderSheet({
    super.key,
    required this.onTranscriptionComplete,
    this.onLiveTranscription,
  });

  @override
  State<AudioRecorderSheet> createState() => _AudioRecorderSheetState();
}

class _AudioRecorderSheetState extends State<AudioRecorderSheet> {
  bool _isRecording = false;
  bool _isAnalyzing = false;
  bool _isSummarizing = false;
  String? _recordedPath;
  int _recordDurationSeconds = 0;
  Timer? _timer;

  // Live and final transcript in plain text
  String _liveTranscript = '';
  final TextEditingController _transcriptController = TextEditingController();

  // Summary
  String? _summaryText;

  @override
  void initState() {
    super.initState();
    _startRecording();
  }

  @override
  void dispose() {
    _timer?.cancel();
    SpeechService.instance.cancel();
    _transcriptController.dispose();
    super.dispose();
  }

  void _startTimer() {
    _recordDurationSeconds = 0;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (mounted) {
        setState(() {
          _recordDurationSeconds++;
        });
      }
    });
  }

  Future<void> _startRecording() async {
    _liveTranscript = '';
    _transcriptController.clear();
    _summaryText = null;

    // 1. Live Speech Recognition (Prioritized on Web)
    if (SpeechService.instance.isSupported) {
      setState(() {
        _isRecording = true;
      });
      _startTimer();
      await SpeechService.instance.startListening(
        onLiveTranscript: (text) {
          if (mounted) {
            setState(() {
              _liveTranscript = text;
              _transcriptController.text = text;
            });
            widget.onLiveTranscription?.call(text);
          }
        },
        onFinalTranscript: (text) {
          if (mounted) {
            setState(() {
              _liveTranscript = text;
              _transcriptController.text = text;
            });
            widget.onLiveTranscription?.call(text);
          }
        },
      );
    } else {
      // 2. Audio file recorder (Native platforms without Web Speech API)
      try {
        final path = await AudioService.instance.startRecording();
        if (path != null || AudioService.instance.isRecording) {
          setState(() {
            _isRecording = true;
            _recordedPath = path;
          });
          _startTimer();
        } else {
          setState(() {
            _isRecording = false;
          });
        }
      } catch (e) {
        debugPrint('Audio recording start error: $e');
        setState(() {
          _isRecording = false;
        });
      }
    }
  }

  Future<void> _stopRecording() async {
    _timer?.cancel();
    String speechText = '';

    if (SpeechService.instance.isListening) {
      speechText = await SpeechService.instance.stopListening();
    }
    if (AudioService.instance.isRecording) {
      final path = await AudioService.instance.stopRecording();
      _recordedPath = path;
    }

    setState(() {
      _isRecording = false;
      if (speechText.isNotEmpty) {
        _liveTranscript = speechText;
        _transcriptController.text = speechText;
      }
    });

    // If speech was silent or speech recognition didn't yield text, but we have audio, run AI analysis
    if (_transcriptController.text.trim().isEmpty && _recordedPath != null) {
      await _analyzeAudioWithAI();
    }
  }

  Future<void> _analyzeAudioWithAI() async {
    setState(() => _isAnalyzing = true);
    final result = await AIService.instance.analyzeAudio(filePath: _recordedPath);
    setState(() => _isAnalyzing = false);

    final transcript = result['transcript'] as String? ?? '';
    setState(() {
      _transcriptController.text = transcript;
      _liveTranscript = transcript;
    });
    widget.onLiveTranscription?.call(transcript);
  }

  Future<void> _summarizeTranscript() async {
    final text = _transcriptController.text.trim();
    if (text.isEmpty) return;

    setState(() => _isSummarizing = true);
    final summary = await AIService.instance.summarizeText(text);

    // Auto-extract tasks
    final extractedTasks = await AIService.instance.extractTasksFromText('Sprachaufzeichnung', text);
    if (extractedTasks.isNotEmpty) {
      await TaskService.instance.addTasks(extractedTasks);
    }

    if (mounted) {
      setState(() {
        _summaryText = summary;
        _isSummarizing = false;
      });
    }
  }

  void _finishAndInsert({required bool includeTranscript, required bool includeSummary}) {
    final transcript = _transcriptController.text.trim();
    final buffer = StringBuffer();

    if (includeTranscript && transcript.isNotEmpty) {
      buffer.writeln('🎙️ **Sprachaufzeichnung (Klarschrift):**');
      buffer.writeln(transcript);
    }

    if (includeSummary && _summaryText != null && _summaryText!.isNotEmpty) {
      if (buffer.isNotEmpty) buffer.writeln();
      buffer.writeln('📋 **Zusammenfassung:**');
      buffer.writeln(_summaryText);
    }

    final finalOutput = buffer.toString().trim();
    if (finalOutput.isNotEmpty) {
      widget.onTranscriptionComplete(finalOutput);
    }

    Navigator.pop(context);
  }

  String _formatDuration(int seconds) {
    final min = (seconds ~/ 60).toString().padLeft(2, '0');
    final sec = (seconds % 60).toString().padLeft(2, '0');
    return '$min:$sec';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.all(20.0),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF131D38) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Handle bar
            Center(
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Header Row
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.mic_rounded,
                  color: _isRecording ? Colors.red : theme.colorScheme.primary,
                  size: 26,
                ),
                const SizedBox(width: 10),
                Text(
                  _isRecording
                      ? 'Tonaufnahme läuft...'
                      : (_isAnalyzing ? 'Transkribiere...' : 'Aufnahme beendet'),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Duration Timer
            Center(
              child: Text(
                _formatDuration(_recordDurationSeconds),
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'monospace',
                  color: _isRecording ? Colors.red.shade600 : theme.colorScheme.primary,
                ),
              ),
            ),
            const SizedBox(height: 16),

            // LIVE TEXT SECTION (Klarschrift)
            Text(
              'GESPROCHENER TEXT (KLARSCHRIFT):',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.0,
                color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
              ),
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF182647) : const Color(0xFFF3F7FC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: _isRecording ? Colors.red.shade300 : (isDark ? const Color(0xFF283B63) : Colors.grey.shade300),
                  width: _isRecording ? 1.5 : 1.0,
                ),
              ),
              child: _isRecording
                  ? Text(
                      _liveTranscript.isNotEmpty
                          ? _liveTranscript
                          : 'Sprich jetzt... Die gesprochenen Wörter werden direkt in Klarschrift erfasst.',
                      style: TextStyle(
                        fontSize: 14,
                        fontStyle: _liveTranscript.isEmpty ? FontStyle.italic : FontStyle.normal,
                        color: _liveTranscript.isEmpty ? Colors.grey.shade500 : (isDark ? Colors.white : Colors.black87),
                        height: 1.4,
                      ),
                    )
                  : TextField(
                      controller: _transcriptController,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        hintText: 'Transkribierter Text...',
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                      style: const TextStyle(fontSize: 14, height: 1.4),
                    ),
            ),
            const SizedBox(height: 16),

            // SUMMARY SECTION (If generated)
            if (_summaryText != null) ...[
              Text(
                'ZUSAMMENFASSUNG & SCHLAGWÖRTER:',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.0,
                  color: isDark ? const Color(0xFF90CAF9) : const Color(0xFF1565C0),
                ),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF10284A) : const Color(0xFFE3F2FD),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF1565C0).withValues(alpha: 0.3)),
                ),
                child: Text(
                  _summaryText!,
                  style: const TextStyle(fontSize: 13, height: 1.4),
                ),
              ),
              const SizedBox(height: 16),
            ],

            // CONTROLS & ACTIONS
            if (_isRecording) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () async {
                      _timer?.cancel();
                      await AudioService.instance.cancelRecording();
                      SpeechService.instance.cancel();
                      if (context.mounted) Navigator.pop(context);
                    },
                    icon: const Icon(Icons.close_rounded),
                    label: const Text('Verwerfen'),
                  ),
                  const SizedBox(width: 14),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _stopRecording,
                    icon: const Icon(Icons.stop_rounded),
                    label: const Text('Aufnahme beenden', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ] else ...[
              // Finished Recording Actions
              if (_summaryText == null) ...[
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1565C0),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _isSummarizing ? null : _summarizeTranscript,
                  icon: _isSummarizing
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : const Icon(Icons.auto_awesome_rounded),
                  label: const Text(
                    'Aufzeichnung zusammenfassen (KI)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () => _finishAndInsert(includeTranscript: true, includeSummary: false),
                        icon: const Icon(Icons.check_rounded, size: 18),
                        label: const Text('Transkript einfügen'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(Icons.refresh_rounded),
                      tooltip: 'Neu aufnehmen',
                      onPressed: () async {
                        await AudioService.instance.cancelRecording();
                        SpeechService.instance.cancel();
                        _startRecording();
                      },
                    ),
                  ],
                ),
              ] else ...[
                // Summary ready: Choice buttons
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2E7D32),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => _finishAndInsert(includeTranscript: true, includeSummary: true),
                  icon: const Icon(Icons.done_all_rounded),
                  label: const Text(
                    'Transkript & Zusammenfassung einfügen',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () => _finishAndInsert(includeTranscript: false, includeSummary: true),
                        child: const Text('Nur Zusammenfassung'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () => _finishAndInsert(includeTranscript: true, includeSummary: false),
                        child: const Text('Nur Transkript'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
