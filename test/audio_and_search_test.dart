import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:notes_app/models/note.dart';
import 'package:notes_app/services/ai_service.dart';
import 'package:notes_app/services/storage_service.dart';
import 'package:notes_app/services/task_service.dart';
import 'package:notes_app/widgets/search_highlight_controller.dart';
import 'package:notes_app/services/text_analysis_engine.dart';
import 'package:notes_app/widgets/audio_recorder_sheet.dart';
import 'package:notes_app/widgets/stylus_canvas_screen.dart';
import 'package:notes_app/widgets/summary_tasks_dialog.dart';

void main() {
  group('SearchHighlightController Tests', () {
    test('Calculates matches and navigates correctly', () {
      final controller = SearchHighlightController(text: 'Flutter macht Spaß mit BEnotiz. Flutter ist schnell.');

      expect(controller.matchCount, 0);
      expect(controller.currentMatchIndex, -1);

      controller.setSearchQuery('Flutter');
      expect(controller.matchCount, 2);
      expect(controller.currentMatchIndex, 0);
      expect(controller.selection.baseOffset, 0);
      expect(controller.selection.extentOffset, 7);

      // Next match
      controller.nextMatch();
      expect(controller.currentMatchIndex, 1);
      expect(controller.selection.baseOffset, 32);
      expect(controller.selection.extentOffset, 39);

      // Wrap around to first match
      controller.nextMatch();
      expect(controller.currentMatchIndex, 0);

      // Previous match wraps around to last match
      controller.previousMatch();
      expect(controller.currentMatchIndex, 1);

      // Clear search
      controller.clearSearch();
      expect(controller.matchCount, 0);
      expect(controller.currentMatchIndex, -1);
      expect(controller.searchQuery, '');
    });

    test('Case-insensitive search works', () {
      final controller = SearchHighlightController(text: 'Notiz notiz NOTIZ');
      controller.setSearchQuery('notiz');

      expect(controller.matchCount, 3);
    });

    testWidgets('buildTextSpan produces highlighted spans', (tester) async {
      final controller = SearchHighlightController(text: 'Hallo Welt Test');
      controller.setSearchQuery('Welt');

      late TextSpan span;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              span = controller.buildTextSpan(context: context, withComposing: false);
              return Container();
            },
          ),
        ),
      );

      expect(span.children, isNotNull);
      expect(span.children!.length, greaterThanOrEqualTo(2));
      // One of the children should have the highlighted background
      final highlighted = span.children!.whereType<TextSpan>().firstWhere(
            (s) => s.text == 'Welt',
          );
      expect(highlighted.style?.backgroundColor, isNotNull);
    });
  });

  group('TextAnalysisEngine Tests', () {
    test('extractKeywords filters stopwords and returns top keywords', () {
      const sample = '''
        Das Projekt BEnotiz ist eine moderne Notizen-App. 
        In diesem Projekt können Benutzer Aufgaben erstellen und Notizen mit dem Stift schreiben.
        Das Projekt unterstützt auch Audioaufnahmen und KI-Zusammenfassungen für Aufgaben.
      ''';

      final keywords = TextAnalysisEngine.instance.extractKeywords(sample, maxCount: 5);

      expect(keywords, isNotEmpty);
      // 'Projekt' should be one of the top keywords
      expect(keywords.any((k) => k.toLowerCase().contains('projekt')), isTrue);
      // German stop words like 'das', 'und', 'ist' must be excluded
      expect(keywords.contains('Das'), isFalse);
      expect(keywords.contains('und'), isFalse);
      expect(keywords.contains('ist'), isFalse);
    });
  });

  group('AudioRecorderSheet Widget Tests', () {
    testWidgets('Renders live Klarschrift section and controls', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AudioRecorderSheet(
              onTranscriptionComplete: (_) {},
              onLiveTranscription: (_) {},
            ),
          ),
        ),
      );

      await tester.pump();

      expect(find.text('GESPROCHENER TEXT (KLARSCHRIFT):'), findsOneWidget);
      expect(find.byIcon(Icons.mic_rounded), findsWidgets);
      expect(find.text('Aufzeichnung zusammenfassen (KI)'), findsOneWidget);
      expect(find.text('Transkript einfügen'), findsOneWidget);
    });

    testWidgets('Entering text and tapping Transkript einfügen calls callback with Klarschrift format', (tester) async {
      String result = '';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AudioRecorderSheet(
              onTranscriptionComplete: (text) {
                result = text;
              },
            ),
          ),
        ),
      );

      await tester.pump();

      // Enter text into transkribierter text field
      final textFieldFinder = find.byType(TextField);
      expect(textFieldFinder, findsOneWidget);
      await tester.enterText(textFieldFinder, 'Das ist eine Testaufnahme für Klarschrift.');
      await tester.pump();

      // Tap 'Transkript einfügen'
      await tester.tap(find.text('Transkript einfügen'));
      await tester.pump();

      expect(result, contains('🎙️ **Sprachaufzeichnung (Klarschrift):**'));
      expect(result, contains('Das ist eine Testaufnahme für Klarschrift.'));
    });

    testWidgets('AudioRecorderSheet calls onRecordingSaved with persisted NoteAudioRecording', (tester) async {
      NoteAudioRecording? savedRec;
      String savedFormatted = '';

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AudioRecorderSheet(
              noteId: 'note_audio_1',
              noteTitle: 'Baustellen-Protokoll',
              onTranscriptionComplete: (_) {},
              onRecordingSaved: (rec, formatted) {
                savedRec = rec;
                savedFormatted = formatted;
              },
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.enterText(
        find.byType(TextField),
        'Wir müssen bis Freitag das Angebot prüfen und Herrn Müller zurückrufen.',
      );
      await tester.pump();

      await tester.tap(find.text('Transkript einfügen'));
      await tester.pump();

      expect(savedRec, isNotNull);
      expect(savedRec!.transcript, contains('Angebot prüfen'));
      expect(savedFormatted, contains('Herrn Müller zurückrufen'));
    });
  });

  group('Content Summary, Editable Task Suggestions & Non-Overlapping Persistence Tests', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('NoteAudioRecording persists cleanly with Note in StorageService', () async {
      final recording = NoteAudioRecording(
        id: 'rec_1',
        title: 'Tonaufnahme (02.12.2026, 14:30)',
        createdAt: DateTime(2026, 12, 2, 14, 30),
        durationSeconds: 45,
        transcript: 'Die Lieferung kommt am Montag an und muss kontrolliert werden.',
        summary: '• Lieferung kommt am Montag an.',
      );

      final note = Note(
        id: 'note_persist_1',
        title: 'Lieferung Montag',
        content: '🎙️ **Sprachaufzeichnung (Klarschrift):**\n${recording.transcript}',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        audioRecordings: [recording],
      );

      await StorageService.instance.saveOrUpdateNote(note);
      final loaded = await StorageService.instance.loadNotes();
      final restored = loaded.firstWhere((n) => n.id == 'note_persist_1');

      expect(restored.content, contains('Die Lieferung kommt am Montag an'));
      expect(restored.audioRecordings.length, 1);
      expect(restored.audioRecordings.first.transcript, recording.transcript);
      expect(restored.audioRecordings.first.formattedDuration, '00:45');
    });

    test('summarizeContent creates content bullet points without statistical metrics and suggests tasks', () async {
      const spokenTranscript =
          'Also wir haben heute mit dem Kunden über die neue Fertigungslinie gesprochen, '
          'außerdem müssen wir dringend bis Freitag das Werkzeug prüfen, '
          'und dann bitte noch das Protokoll an das Team versenden.';

      final result = await AIService.instance.summarizeAndSuggestTasks(
        spokenTranscript,
        noteTitle: 'Kundengespräch',
      );

      expect(result.bulletPoints, isNotEmpty);
      expect(result.formattedMarkdown, contains('• '));
      // Must NOT be a statistical summary
      expect(result.formattedMarkdown, isNot(contains('Lesbarkeitsindex')));
      expect(result.formattedMarkdown, isNot(contains('Wörter/Satz')));
      expect(result.formattedMarkdown, isNot(contains('Kennzahlen')));

      // Must extract actionable task suggestions
      expect(result.suggestedTasks, isNotEmpty);
      expect(
        result.suggestedTasks.any((t) => t.title.toLowerCase().contains('werkzeug') || t.title.toLowerCase().contains('protokoll')),
        isTrue,
      );
      expect(result.suggestedTasks.any((t) => t.priority == 'high'), isTrue);
    });

    testWidgets('SummaryTasksPanel lets user delete, add, and adopt tasks into TaskService', (tester) async {
      final summary = ContentSummaryResult(
        bulletPoints: const [
          'Kundentermin am Donnerstag bestätigt.',
          'Werkzeugprüfung vor Versand erforderlich.',
        ],
        keywords: const ['Kundentermin', 'Werkzeugprüfung'],
        suggestedTasks: [
          SuggestedTaskDraft(title: 'Werkzeug prüfen', priority: 'high'),
          SuggestedTaskDraft(title: 'Unwichtiger Vorschlag', priority: 'low'),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SummaryTasksPanel(
                summaryResult: summary,
                noteId: 'note_sum_1',
                noteTitle: 'Kundentermin',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Bullet summary visible
      expect(find.text('Kundentermin am Donnerstag bestätigt.'), findsOneWidget);
      expect(find.text('Werkzeug prüfen'), findsOneWidget);
      expect(find.text('Unwichtiger Vorschlag'), findsOneWidget);

      // Delete the second suggestion
      final deleteButtons = find.byTooltip('Vorschlag löschen');
      expect(deleteButtons, findsNWidgets(2));
      await tester.tap(deleteButtons.last);
      await tester.pumpAndSettle();
      expect(find.text('Unwichtiger Vorschlag'), findsNothing);

      // Add a new custom suggestion via 'Ergänzen'
      await tester.tap(find.text('Ergänzen'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Protokoll verschicken');
      await tester.tap(find.text('Hinzufügen'));
      await tester.pumpAndSettle();
      expect(find.text('Protokoll verschicken'), findsOneWidget);

      // Adopt into task list
      await tester.tap(find.textContaining('In Aufgabenliste übernehmen'));
      await tester.pumpAndSettle();

      final savedTasks = await TaskService.instance.loadTasks();
      expect(savedTasks.any((t) => t.title == 'Werkzeug prüfen'), isTrue);
      expect(savedTasks.any((t) => t.title == 'Protokoll verschicken'), isTrue);
      expect(savedTasks.any((t) => t.title == 'Unwichtiger Vorschlag'), isFalse);

      // Distribute button is also present
      expect(find.text('Übernehmen & Verteilen'), findsOneWidget);
    });

    testWidgets('StylusCanvasScreen shifts Klarschrift below handwritten strokes to prevent overlap', (tester) async {
      final strokeData = '[{"points":[{"x":100,"y":120,"p":1.0},{"x":300,"y":360,"p":1.0}],"color":4279592384,"width":3.5,"style":"ballpoint","isEraser":false}]';
      final note = Note(
        id: 'note_no_overlap',
        title: 'Skizze & Sprache',
        content: '🎙️ **Sprachaufzeichnung (Klarschrift):**\nDieser Text darf die Zeichnung nicht überlappen.',
        drawingData: strokeData,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          home: StylusCanvasScreen(
            note: note,
            title: note.title,
            initialDrawingData: strokeData,
            onSave: (_, _) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final klarschriftFinder = find.byKey(const Key('klarschrift_content_container'));
      expect(klarschriftFinder, findsOneWidget);

      final canvasTop = tester.getTopLeft(find.byKey(const Key('stylus_drawing_canvas'))).dy;
      final klarschriftTop = tester.getTopLeft(klarschriftFinder).dy;
      final relativeY = klarschriftTop - canvasTop;

      // Stroke ends at y=360, so Klarschrift must start cleanly below y=360!
      expect(relativeY, greaterThanOrEqualTo(395.0));
    });

    testWidgets('AudioRecorderSheet preserves long multi-paragraph Klarschrift without truncation', (tester) async {
      NoteAudioRecording? savedRec;
      String savedFormatted = '';

      final longLines = List.generate(
        25,
        (i) => 'Zeile ${i + 1}: Dies ist ein vollständiger Satz aus einer langen Besprechungsaufnahme mit wichtigen Projektdetails.',
      );
      final longTranscript = longLines.join('\n');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AudioRecorderSheet(
              noteId: 'note_long_audio',
              noteTitle: 'Lange Besprechung',
              onTranscriptionComplete: (_) {},
              onRecordingSaved: (rec, formatted) {
                savedRec = rec;
                savedFormatted = formatted;
              },
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.enterText(find.byType(TextField), longTranscript);
      await tester.pump();

      await tester.tap(find.text('Transkript einfügen'));
      await tester.pump();

      expect(savedRec, isNotNull);
      expect(savedRec!.transcript, contains('Zeile 1:'));
      expect(savedRec!.transcript, contains('Zeile 25:'));
      expect(savedFormatted, contains('Zeile 25:'));
    });

    testWidgets('StylusCanvasScreen supports 16+ consecutive DIN A4 pages and persists pageCount', (tester) async {
      Note? lastUpdated;
      final note = Note(
        id: 'note_multipage_1',
        title: 'Mehrseitige Notiz',
        content: '',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          home: StylusCanvasScreen(
            note: note,
            title: note.title,
            paperType: 'lined',
            onSave: (_, _) {},
            onNoteUpdated: (updated) => lastUpdated = updated,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Initially 1 page
      expect(find.text('Seite 1/1'), findsOneWidget);

      // Add 15 more pages (total 16 pages: Seite 1 + 15 weitere Seiten)
      final addPageBtn = find.byKey(const Key('stylus_add_page_button'));
      expect(addPageBtn, findsOneWidget);
      for (int i = 0; i < 15; i++) {
        await tester.ensureVisible(addPageBtn);
        await tester.tap(addPageBtn);
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(find.text('Seite 16/16'), findsOneWidget);
      expect(lastUpdated, isNotNull);
      expect(lastUpdated!.pageCount, 16);

      // Verify persisted in StorageService
      final loaded = await StorageService.instance.loadNotes();
      final persisted = loaded.firstWhere((n) => n.id == 'note_multipage_1');
      expect(persisted.pageCount, 16);
    });
  });
}
