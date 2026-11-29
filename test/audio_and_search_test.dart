import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notes_app/widgets/search_highlight_controller.dart';
import 'package:notes_app/services/text_analysis_engine.dart';
import 'package:notes_app/widgets/audio_recorder_sheet.dart';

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
      expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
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
  });
}
