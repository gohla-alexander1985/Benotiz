import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/task_item.dart';
import 'math_engine.dart';
import 'text_analysis_engine.dart';

class AIService {
  static final AIService instance = AIService._internal();
  static const String _apiKeyPrefs = 'gemini_api_key_v1';

  AIService._internal();

  /// Retrieve saved Gemini API key
  Future<String?> getApiKey() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_apiKeyPrefs);
  }

  /// Save Gemini API key
  Future<void> setApiKey(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_apiKeyPrefs, key.trim());
  }

  /// Creates a structured content-focused bullet-point summary and actionable task suggestions.
  /// Works for both written notes and audio transcripts (Klarschrift).
  Future<ContentSummaryResult> summarizeAndSuggestTasks(
    String text, {
    String? noteTitle,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return const ContentSummaryResult(
        bulletPoints: [],
        keywords: [],
        suggestedTasks: [],
      );
    }

    final apiKey = await getApiKey();
    if (apiKey != null && apiKey.isNotEmpty) {
      try {
        final prompt = 'Analysiere den folgenden deutschen Text (Notiz oder Tonaufnahme-Klarschrift). '
            'Erstelle KEINE statistische Auswertung (keine Wortanzahl, keine Zeichenzahl, keinen Lesbarkeitsindex). '
            'Gib stattdessen NUR ein valides JSON-Objekt mit genau dieser Struktur zurück:\n'
            '{\n'
            '  "bullets": ["Prägnanter inhaltlicher Stichpunkt 1", "Inhaltlicher Stichpunkt 2"],\n'
            '  "keywords": ["Thema1", "Thema2"],\n'
            '  "tasks": [\n'
            '    {"title": "Konkrete umsetzbare Aufgabe", "description": "Kurzer Kontext", "priority": "high|medium|low", "daysUntilDue": 2}\n'
            '  ]\n'
            '}\n\n'
            'Regeln:\n'
            '- "bullets": 3 bis 6 prägnante, inhaltliche Stichpunkte über das Wesentliche der Aufzeichnung.\n'
            '- "tasks": Konkrete, klar formulierte Aufgabenvorschläge aus dem Inhalt (leeres Array nur wenn wirklich keine Handlung ableitbar ist).\n'
            '- "daysUntilDue": ganze Zahl (z.B. 0 für heute, 1 für morgen) oder null.\n\n'
            '${noteTitle != null && noteTitle.isNotEmpty ? "Titel: $noteTitle\n" : ""}'
            'Inhalt:\n$trimmed';

        final response = await _callGeminiText(apiKey, prompt);
        final cleanJson = response.replaceAll(RegExp(r'```json|```'), '').trim();
        final dynamic decoded = json.decode(cleanJson);
        if (decoded is Map<String, dynamic>) {
          final bullets = (decoded['bullets'] as List? ?? [])
              .map((e) => e.toString().trim())
              .where((s) => s.isNotEmpty)
              .toList();
          final keywords = (decoded['keywords'] as List? ?? [])
              .map((e) => e.toString().trim())
              .where((s) => s.isNotEmpty)
              .toList();
          final now = DateTime.now();
          final tasks = (decoded['tasks'] as List? ?? [])
              .whereType<Map<String, dynamic>>()
              .map((item) {
            final days = (item['daysUntilDue'] as num?)?.toInt();
            final prioRaw = (item['priority'] as String? ?? 'medium').toLowerCase();
            final priority = ['low', 'medium', 'high'].contains(prioRaw) ? prioRaw : 'medium';
            return SuggestedTaskDraft(
              title: (item['title'] as String? ?? '').trim(),
              description: (item['description'] as String? ?? '').trim(),
              priority: priority,
              dueDate: days != null ? DateTime(now.year, now.month, now.day, 17, 0).add(Duration(days: days)) : null,
              isSelected: true,
            );
          }).where((t) => t.title.isNotEmpty).toList();

          if (bullets.isNotEmpty) {
            return ContentSummaryResult(
              bulletPoints: bullets,
              keywords: keywords.isNotEmpty
                  ? keywords
                  : TextAnalysisEngine.instance.extractKeywords(trimmed, maxCount: 6),
              suggestedTasks: tasks.isNotEmpty
                  ? tasks
                  : TextAnalysisEngine.instance.extractSuggestedTasks(trimmed, noteTitle: noteTitle),
            );
          }
        }
      } catch (e) {
        debugPrint('Gemini structured summary fallback: $e');
      }
    }

    // High quality offline content-based NLP summary & task suggestions
    return TextAnalysisEngine.instance.summarizeContent(trimmed, noteTitle: noteTitle);
  }

  /// Summarizes text concisely in content-focused bullet points (no statistical metrics)
  Future<String> summarizeText(String text) async {
    if (text.trim().isEmpty) return 'Kein Text zum Zusammenfassen vorhanden.';

    final structured = await summarizeAndSuggestTasks(text);
    return structured.formattedMarkdown;
  }

  /// Improves grammar and writing style
  Future<String> improveWriting(String text) async {
    if (text.trim().isEmpty) return text;

    final apiKey = await getApiKey();
    if (apiKey != null && apiKey.isNotEmpty) {
      try {
        final prompt = 'Überarbeite folgenden Text stilistisch und grammatikalisch auf Deutsch. '
            'Behalte den ursprünglichen Sinn bei und gib nur den verbesserten Text ohne Vorwort aus:\n\n$text';
        return await _callGeminiText(apiKey, prompt);
      } catch (e) {
        // Fallback
      }
    }

    return TextAnalysisEngine.instance.improve(text);
  }

  /// Solves mathematical formulas, equations, or word problems (with optional handwriting image)
  Future<String> solveMathProblem({required String query, String? drawingImageBase64}) async {
    final apiKey = await getApiKey();

    if (apiKey != null && apiKey.isNotEmpty) {
      try {
        if (drawingImageBase64 != null && drawingImageBase64.isNotEmpty) {
          // Multimodal math solver: recognizes handwritten formula from image
          final url = Uri.parse(
            'https://generativelanguage.googleapis.com/v1beta/models/gemini-1.5-flash:generateContent?key=$apiKey',
          );
          final body = {
            'contents': [
              {
                'parts': [
                  {
                    'text': 'Löse diese handschriftliche mathematische Formel oder Aufgabe Schritt für Schritt auf Deutsch. '
                        'Erkenne die Formel, zeige den Rechenweg, erkläre die Schritte und gib das Endergebnis fett hervorgehoben an:\n\n'
                        '${query.isNotEmpty ? "Zusatzfrage: $query" : ""}',
                  },
                  {
                    'inline_data': {
                      'mime_type': 'image/png',
                      'data': drawingImageBase64,
                    }
                  }
                ]
              }
            ]
          };

          final response = await http.post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: json.encode(body),
          );

          if (response.statusCode == 200) {
            final resData = json.decode(response.body);
            final text = resData['candidates']?[0]?['content']?['parts']?[0]?['text'] as String?;
            if (text != null && text.isNotEmpty) return text.trim();
          }
        }

        // Text math solver
        final prompt = 'Du bist ein mathematischer KI-Experte. Löse folgende mathematische Aufgabe oder Formel auf Deutsch. '
            'Zeige: 1) Gegebene Formel / Problemstellung, 2) Schritt-für-Schritt Rechenweg, 3) Endergebnis:\n\n$query';
        return await _callGeminiText(apiKey, prompt);
      } catch (_) {}
    }

    // Smart Local Fallback
    return _localMathSolver(query);
  }

  /// Enhances or completes an incomplete mathematical formula
  Future<String> enhanceOrCompleteFormula(String formula) async {
    final apiKey = await getApiKey();
    if (apiKey != null && apiKey.isNotEmpty) {
      try {
        final prompt = 'Vervollständige, vereinfache oder korrigiere folgende mathematische Formel auf Deutsch. '
            'Erkläre kurz die mathematische Bedeutung der Ergänzungen:\n\n$formula';
        return await _callGeminiText(apiKey, prompt);
      } catch (_) {}
    }

    return MathEngine.instance.completeFormula(formula);
  }

  /// Transcribes stroke coordinates directly into printed text (Druckschrift)
  /// using Google Input Tools handwriting API (free, fast, German handwriting model)
  /// with Gemini API multimodal fallback.
  Future<String> transcribeStrokes({
    required List<List<Offset>> strokes,
    double width = 600,
    double height = 240,
    String? imageBase64,
  }) async {
    if (strokes.isEmpty) return '';

    // 1. Primary: Google Input Tools Handwriting Recognition (High accuracy for German stylus handwriting)
    try {
      final inkList = <List<List<int>>>[];
      int timeOffset = 0;

      for (final stroke in strokes) {
        if (stroke.isEmpty) continue;
        final xs = <int>[];
        final ys = <int>[];
        final ts = <int>[];

        for (final pt in stroke) {
          xs.add(pt.dx.round());
          ys.add(pt.dy.round());
          ts.add(timeOffset);
          timeOffset += 16;
        }
        timeOffset += 100;
        inkList.add([xs, ys, ts]);
      }

      if (inkList.isNotEmpty) {
        final url = Uri.parse(
          'https://inputtools.google.com/request?ime=handwriting&app=mobilesearch&cs=1&oe=UTF-8',
        );
        final body = {
          'options': 'enable_pre_space',
          'requests': [
            {
              'writing_guide': {
                'writing_area_width': width.round(),
                'writing_area_height': height.round(),
              },
              'ink': inkList,
              'language': 'de',
            }
          ]
        };

        final response = await http.post(
          url,
          headers: {'Content-Type': 'application/json'},
          body: json.encode(body),
        );

        if (response.statusCode == 200) {
          final dynamic resData = json.decode(response.body);
          if (resData is List && resData.length > 1 && resData[0] == 'SUCCESS') {
            final results = resData[1] as List<dynamic>;
            final recognizedWords = <String>[];
            for (final item in results) {
              if (item is List && item.length > 1 && item[1] is List) {
                final candidates = item[1] as List<dynamic>;
                if (candidates.isNotEmpty) {
                  recognizedWords.add(candidates.first.toString());
                }
              }
            }
            final resultText = recognizedWords.join(' ').trim();
            if (resultText.isNotEmpty) {
              return resultText;
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Google Input Tools transcription error: $e');
    }

    // 2. Multimodal Fallback: Gemini Vision if image and API key are available
    if (imageBase64 != null && imageBase64.isNotEmpty) {
      final geminiText = await transcribeHandwriting(imageBase64);
      if (geminiText.isNotEmpty && !geminiText.contains('OCR-Simulation')) {
        return geminiText;
      }
    }

    return '';
  }

  /// Transcribes handwriting from stylus drawing canvas into digital text (OCR)
  Future<String> transcribeHandwriting(String imageBase64) async {
    final apiKey = await getApiKey();
    if (apiKey != null && apiKey.isNotEmpty) {
      try {
        final url = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/gemini-1.5-flash:generateContent?key=$apiKey',
        );
        final body = {
          'contents': [
            {
              'parts': [
                {
                  'text': 'Transkribiere die Handschrift auf diesem Bild exakt in digitalen deutschen Text. '
                      'Gib NUR den erkannten Text aus, keine Begrüßung oder Erklärungen.',
                },
                {
                  'inline_data': {
                    'mime_type': 'image/png',
                    'data': imageBase64,
                  }
                }
              ]
            }
          ]
        };

        final response = await http.post(
          url,
          headers: {'Content-Type': 'application/json'},
          body: json.encode(body),
        );

        if (response.statusCode == 200) {
          final resData = json.decode(response.body);
          final text = resData['candidates']?[0]?['content']?['parts']?[0]?['text'] as String?;
          if (text != null && text.isNotEmpty) return text.trim();
        }
      } catch (_) {}
    }

    return 'Handschriftliche Notiz (OCR-Simulation: Bitte Gemini API-Schlüssel in den Einstellungen hinterlegen).';
  }

  /// Extracts actionable tasks from a note text
  Future<List<TaskItem>> extractTasksFromText(
    String noteTitle,
    String text, {
    String? noteId,
  }) async {
    final apiKey = await getApiKey();
    if (apiKey != null && apiKey.isNotEmpty) {
      try {
        final prompt = 'Extrahiere alle konkreten Aufgaben (To-Dos und Checklisten-Elemente) aus folgendem Notiztext als valides JSON-Array. '
            'Jedes Element soll Felder haben: "title" (String), "priority" ("low", "medium", oder "high"), und optional "daysUntilDue" (Zahl oder null).\n\n'
            'Notiztitel: $noteTitle\nText:\n$text\n\n'
            'Antworte NUR mit dem JSON-Array: [{"title": "...", "priority": "medium", "daysUntilDue": 1}]';

        final response = await _callGeminiText(apiKey, prompt);
        final cleanJson = response.replaceAll(RegExp(r'```json|```'), '').trim();
        final List<dynamic> parsed = json.decode(cleanJson);
        final now = DateTime.now();

        return parsed.map((item) {
          final days = item['daysUntilDue'] as int?;
          final due = days != null ? now.add(Duration(days: days)) : now.add(const Duration(days: 1));
          return TaskItem.create(
            title: item['title'] as String? ?? 'Neue Aufgabe',
            priority: item['priority'] as String? ?? 'medium',
            dueDate: due,
            reminderDateTime: due.subtract(const Duration(hours: 2)),
            linkedNoteId: noteId,
            linkedNoteTitle: noteTitle.isNotEmpty ? noteTitle : 'Notiz',
          );
        }).toList();
      } catch (_) {}
    }

    // Smart local task extraction fallback
    final drafts = TextAnalysisEngine.instance.extractSuggestedTasks(text, noteTitle: noteTitle);
    if (drafts.isNotEmpty) {
      return drafts.map((d) {
        final due = d.dueDate ?? DateTime.now().add(const Duration(days: 1));
        return TaskItem.create(
          title: d.title,
          description: d.description,
          priority: d.priority,
          dueDate: due,
          reminderDateTime: due.subtract(const Duration(hours: 2)),
          linkedNoteId: noteId,
          linkedNoteTitle: noteTitle.isNotEmpty ? noteTitle : 'Notiz',
        );
      }).toList();
    }

    return [
      TaskItem.create(
        title: noteTitle.isNotEmpty ? 'Aufgabe zu: $noteTitle' : 'Notiz überprüfen',
        dueDate: DateTime.now().add(const Duration(days: 1)),
        priority: 'medium',
        linkedNoteId: noteId,
        linkedNoteTitle: noteTitle.isNotEmpty ? noteTitle : 'Notiz',
      ),
    ];
  }

  /// Analyzes an audio recording: transcribes speech and extracts summary
  Future<Map<String, dynamic>> analyzeAudio({
    String? filePath,
    Uint8List? audioBytes,
    String mimeType = 'audio/m4a',
  }) async {
    final apiKey = await getApiKey();

    Uint8List? bytes = audioBytes;
    if (bytes == null && filePath != null && filePath.isNotEmpty) {
      if (kIsWeb) {
        try {
          final res = await http.get(Uri.parse(filePath));
          if (res.statusCode == 200) {
            bytes = res.bodyBytes;
          }
        } catch (e) {
          debugPrint('Error fetching web audio blob: $e');
        }
      } else {
        try {
          final file = File(filePath);
          if (await file.exists()) {
            bytes = await file.readAsBytes();
          }
        } catch (_) {}
      }
    }

    final effectiveMime = kIsWeb ? 'audio/webm' : mimeType;

    if (apiKey != null && apiKey.isNotEmpty && bytes != null && bytes.isNotEmpty) {
      try {
        final base64Audio = base64Encode(bytes);
        final url = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/gemini-1.5-flash:generateContent?key=$apiKey',
        );

        final body = {
          'contents': [
            {
              'parts': [
                {
                  'text': 'Analysiere diese Tonaufnahme auf Deutsch. '
                      'Erstelle: 1) Eine genaue, wortwörtliche Transkription des Gesagten in Klarschrift (ohne Metatexte), '
                      '2) Eine kurze Zusammenfassung und '
                      '3) Eine Liste von extrahierten Aufgaben/To-Dos falls vorhanden.',
                },
                {
                  'inline_data': {
                    'mime_type': effectiveMime,
                    'data': base64Audio,
                  }
                }
              ]
            }
          ]
        };

        final response = await http.post(
          url,
          headers: {'Content-Type': 'application/json'},
          body: json.encode(body),
        );

        if (response.statusCode == 200) {
          final resData = json.decode(response.body);
          final text = resData['candidates']?[0]?['content']?['parts']?[0]?['text'] as String?;
          if (text != null && text.isNotEmpty) {
            return {
              'transcript': text.trim(),
              'summary': 'Erfolgreich mit Gemini transkribiert.',
            };
          }
        }
      } catch (e) {
        debugPrint('Gemini audio transcription error: $e');
      }
    }

    return {
      'transcript': '',
      'summary': '',
      'info': 'Kein Gemini API-Schlüssel hinterlegt oder keine Audiodaten empfangen.',
    };
  }

  Future<String> _callGeminiText(String apiKey, String prompt) async {
    final url = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-1.5-flash:generateContent?key=$apiKey',
    );

    final response = await http.post(
      url,
      headers: {'Content-Type': 'application/json'},
      body: json.encode({
        'contents': [
          {
            'parts': [
              {'text': prompt}
            ]
          }
        ]
      }),
    );

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      final text = data['candidates']?[0]?['content']?['parts']?[0]?['text'] as String?;
      if (text != null && text.isNotEmpty) {
        return text.trim();
      }
    }
    throw Exception('Gemini API Fehler: Status ${response.statusCode}');
  }

  String _localMathSolver(String query) {
    return MathEngine.instance.solve(query);
  }
}
