import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../models/note.dart';
import '../services/ai_service.dart';
import '../services/audio_service.dart';
import '../services/speech_service.dart';
import '../services/text_analysis_engine.dart';
import 'summary_tasks_dialog.dart';

class AudioRecorderSheet extends StatefulWidget {
  final Function(String transcription) onTranscriptionComplete;
  final Function(String liveText)? onLiveTranscription;
  final Function(NoteAudioRecording recording, String formattedOutput)? onRecordingSaved;
  final String? noteId;
  final String? noteTitle;

  const AudioRecorderSheet({
    super.key,
    required this.onTranscriptionComplete,
    this.onLiveTranscription,
    this.onRecordingSaved,
    this.noteId,
    this.noteTitle,
  });

  @override
  State<AudioRecorderSheet> createState() => _AudioRecorderSheetState();
}

class _AudioRecorderSheetState extends State<AudioRecorderSheet> {
  bool _isRecording = false;
  bool _isAnalyzing = false;
  bool _isSummarizing = false;
  bool _wasSaved = false;
  bool _wasDiscarded = false;
  String? _recordedPath;
  String? _errorMessage;
  int _recordDurationSeconds = 0;
  Timer? _timer;

  // Live and final transcript in plain text (Klarschrift) — unlimited length!
  String _liveTranscript = '';
  final TextEditingController _transcriptController = TextEditingController();
  final ScrollController _liveScrollController = ScrollController();

  // Structured content summary (Stichpunkte + editable task suggestions)
  ContentSummaryResult? _summaryResult;

  @override
  void initState() {
    super.initState();
    _startRecording();
  }

  @override
  void dispose() {
    _timer?.cancel();
    // Auto-save recording & Klarschrift if the sheet is dismissed without explicit discard
    if (!_wasSaved && !_wasDiscarded) {
      final transcript = _transcriptController.text.trim().isNotEmpty
          ? _transcriptController.text.trim()
          : _liveTranscript.trim();
      if (transcript.isNotEmpty || (_recordedPath != null && _recordedPath!.isNotEmpty)) {
        _emitSavedPayload(
          includeTranscript: true,
          includeSummary: _summaryResult != null,
          transcriptOverride: transcript,
        );
      }
    }
    SpeechService.instance.cancel();
    _transcriptController.dispose();
    _liveScrollController.dispose();
    super.dispose();
  }

  void _startTimer({bool reset = true}) {
    if (reset) _recordDurationSeconds = 0;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (mounted) {
        setState(() {
          _recordDurationSeconds++;
        });
      }
    });
  }

  void _scrollLiveToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_liveScrollController.hasClients) {
        _liveScrollController.animateTo(
          _liveScrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _startRecording({bool appendToExisting = false}) async {
    final existingPrefix = appendToExisting ? _transcriptController.text.trim() : '';
    if (!appendToExisting) {
      _liveTranscript = '';
      _transcriptController.clear();
    } else {
      _liveTranscript = existingPrefix;
    }
    _summaryResult = null;
    _errorMessage = null;
    _wasSaved = false;
    _wasDiscarded = false;

    // 1. Live Speech Recognition (Continuous without length limit until Stop is pressed)
    if (SpeechService.instance.isSupported) {
      setState(() {
        _isRecording = true;
      });
      _startTimer(reset: !appendToExisting);
      await SpeechService.instance.startListening(
        existingPrefix: existingPrefix,
        onLiveTranscript: (text) {
          if (mounted) {
            setState(() {
              _liveTranscript = text;
              _transcriptController.text = text;
            });
            _scrollLiveToBottom();
            widget.onLiveTranscription?.call(text);
          }
        },
        onFinalTranscript: (text) {
          if (mounted) {
            setState(() {
              _liveTranscript = text;
              _transcriptController.text = text;
            });
            _scrollLiveToBottom();
            widget.onLiveTranscription?.call(text);
          }
        },
        onError: (err) {
          if (mounted) {
            setState(() {
              _errorMessage = err;
              _isRecording = false;
            });
            _timer?.cancel();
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
          _startTimer(reset: !appendToExisting);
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
    if (!mounted) return;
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
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bitte zuerst sprechen oder Klarschrift eingeben.')),
      );
      return;
    }

    setState(() => _isSummarizing = true);
    final result = await AIService.instance.summarizeAndSuggestTasks(
      text,
      noteTitle: widget.noteTitle ?? 'Sprachaufzeichnung',
    );

    if (mounted) {
      setState(() {
        _summaryResult = result;
        _isSummarizing = false;
      });
    }
  }

  NoteAudioRecording _buildRecordingObject(String transcript) {
    final now = DateTime.now();
    String timeLabel;
    try {
      timeLabel = DateFormat('dd.MM.yyyy, HH:mm').format(now);
    } catch (_) {
      timeLabel = '${now.day}.${now.month}.${now.year} ${now.hour}:${now.minute.toString().padLeft(2, '0')}';
    }
    return NoteAudioRecording(
      id: const Uuid().v4(),
      title: 'Tonaufnahme ($timeLabel)',
      createdAt: now,
      durationSeconds: _recordDurationSeconds,
      transcript: transcript,
      summary: _summaryResult?.formattedMarkdown,
      audioPath: _recordedPath,
    );
  }

  void _emitSavedPayload({
    required bool includeTranscript,
    required bool includeSummary,
    String? transcriptOverride,
  }) {
    final transcript = (transcriptOverride ?? _transcriptController.text).trim();
    final buffer = StringBuffer();

    if (includeTranscript && transcript.isNotEmpty) {
      buffer.writeln('🎙️ **Sprachaufzeichnung (Klarschrift):**');
      buffer.writeln(transcript);
    }

    if (includeSummary && _summaryResult != null && _summaryResult!.bulletPoints.isNotEmpty) {
      if (buffer.isNotEmpty) buffer.writeln();
      buffer.writeln('📋 **Zusammenfassung (Stichpunkte):**');
      for (final bp in _summaryResult!.bulletPoints) {
        buffer.writeln('• $bp');
      }
    }

    final finalOutput = buffer.toString().trim();
    final hasAudio = _recordedPath != null && _recordedPath!.isNotEmpty;

    if (finalOutput.isNotEmpty || hasAudio) {
      _wasSaved = true;
      final recording = _buildRecordingObject(transcript);
      if (widget.onRecordingSaved != null) {
        widget.onRecordingSaved!(recording, finalOutput);
      } else if (finalOutput.isNotEmpty) {
        widget.onTranscriptionComplete(finalOutput);
      }
    }
  }

  void _finishAndInsert({required bool includeTranscript, required bool includeSummary}) {
    _emitSavedPayload(
      includeTranscript: includeTranscript,
      includeSummary: includeSummary,
    );
    Navigator.pop(context);
  }

  String _formatDuration(int seconds) {
    final hrs = seconds ~/ 3600;
    final min = ((seconds % 3600) ~/ 60).toString().padLeft(2, '0');
    final sec = (seconds % 60).toString().padLeft(2, '0');
    if (hrs > 0) {
      return '${hrs.toString().padLeft(2, '0')}:$min:$sec';
    }
    return '$min:$sec';
  }

  int get _wordCount {
    final text = _isRecording ? _liveTranscript.trim() : _transcriptController.text.trim();
    if (text.isEmpty) return 0;
    return text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final words = _wordCount;

    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.92,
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
                      ? 'Daueraufnahme läuft...'
                      : (_isAnalyzing ? 'Transkribiere vollständig...' : 'Aufnahme beendet'),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),

            // Duration Timer + Live Word Count
            Center(
              child: Column(
                children: [
                  Text(
                    _formatDuration(_recordDurationSeconds),
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'monospace',
                      color: _isRecording ? Colors.red.shade600 : theme.colorScheme.primary,
                    ),
                  ),
                  if (_isRecording)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Unbegrenzte Aufnahme aktiv – läuft durchgehend bis zum Stopp',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: isDark ? Colors.red.shade200 : Colors.red.shade700,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.red.shade300),
                ),
                child: Text(
                  _errorMessage!,
                  style: TextStyle(color: Colors.red.shade800, fontSize: 12.5),
                ),
              ),
            ],
            const SizedBox(height: 14),

            // LIVE TEXT SECTION (Klarschrift) — Unlimited length, auto-scrolling!
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'GESPROCHENER TEXT (KLARSCHRIFT):',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.0,
                    color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E3A66) : const Color(0xFFE3F2FD),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '$words ${words == 1 ? "Wort" : "Wörter"}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: isDark ? const Color(0xFF90CAF9) : const Color(0xFF1565C0),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(12),
              constraints: BoxConstraints(
                minHeight: 110,
                maxHeight: _isRecording ? 240 : 300,
              ),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF182647) : const Color(0xFFF3F7FC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: _isRecording ? Colors.red.shade300 : (isDark ? const Color(0xFF283B63) : Colors.grey.shade300),
                  width: _isRecording ? 1.5 : 1.0,
                ),
              ),
              child: _isRecording
                  ? SingleChildScrollView(
                      controller: _liveScrollController,
                      child: Text(
                        _liveTranscript.isNotEmpty
                            ? _liveTranscript
                            : 'Sprich jetzt... Alle gesprochenen Wörter werden durchgehend und vollständig in Klarschrift erfasst.',
                        style: TextStyle(
                          fontSize: 14,
                          fontStyle: _liveTranscript.isEmpty ? FontStyle.italic : FontStyle.normal,
                          color: _liveTranscript.isEmpty ? Colors.grey.shade500 : (isDark ? Colors.white : Colors.black87),
                          height: 1.45,
                        ),
                      ),
                    )
                  : TextField(
                      controller: _transcriptController,
                      minLines: 6,
                      maxLines: 14,
                      keyboardType: TextInputType.multiline,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        hintText: 'Vollständiger transkribierter Text (Klarschrift)...',
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                      style: const TextStyle(fontSize: 14, height: 1.45),
                    ),
            ),
            const SizedBox(height: 16),

            // CONTENT BULLET SUMMARY & EDITABLE TASK SUGGESTIONS (If generated)
            if (_summaryResult != null) ...[
              SummaryTasksPanel(
                summaryResult: _summaryResult!,
                noteId: widget.noteId,
                noteTitle: widget.noteTitle ?? 'Sprachaufzeichnung',
                compact: true,
              ),
              const SizedBox(height: 16),
              const Divider(),
              const SizedBox(height: 10),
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
                      _wasDiscarded = true;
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
              if (_summaryResult == null) ...[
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
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () => _finishAndInsert(includeTranscript: true, includeSummary: false),
                        icon: const Icon(Icons.check_rounded, size: 18),
                        label: const Text('Transkript einfügen'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Tooltip(
                      message: 'Weiter aufnehmen (an bestehenden Text anhängen)',
                      child: IconButton(
                        icon: const Icon(Icons.mic_rounded, color: Color(0xFF1565C0)),
                        onPressed: () => _startRecording(appendToExisting: true),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.refresh_rounded),
                      tooltip: 'Neu aufnehmen',
                      onPressed: () async {
                        await AudioService.instance.cancelRecording();
                        SpeechService.instance.cancel();
                        _startRecording(appendToExisting: false);
                      },
                    ),
                    IconButton(
                      icon: Icon(Icons.delete_outline_rounded, color: Colors.red.shade400),
                      tooltip: 'Verwerfen',
                      onPressed: () async {
                        _wasDiscarded = true;
                        await AudioService.instance.cancelRecording();
                        SpeechService.instance.cancel();
                        if (context.mounted) Navigator.pop(context);
                      },
                    ),
                  ],
                ),
              ] else ...[
                // Summary ready: Choice buttons to save into note
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1565C0),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => _finishAndInsert(includeTranscript: true, includeSummary: true),
                  icon: const Icon(Icons.save_rounded),
                  label: const Text(
                    'Klarschrift & Zusammenfassung speichern',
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
                        child: const Text('Nur Klarschrift'),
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
