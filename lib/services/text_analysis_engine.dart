import 'dart:math';
import 'package:uuid/uuid.dart';

class SuggestedTaskDraft {
  final String id;
  String title;
  String description;
  String priority; // 'low', 'medium', 'high'
  DateTime? dueDate;
  String? assignedTo;
  String? assignedGroup;
  bool isSelected;

  SuggestedTaskDraft({
    String? id,
    required this.title,
    this.description = '',
    this.priority = 'medium',
    this.dueDate,
    this.assignedTo,
    this.assignedGroup,
    this.isSelected = true,
  }) : id = id ?? const Uuid().v4();

  SuggestedTaskDraft copyWith({
    String? title,
    String? description,
    String? priority,
    DateTime? dueDate,
    bool clearDueDate = false,
    String? assignedTo,
    bool clearAssignedTo = false,
    String? assignedGroup,
    bool clearAssignedGroup = false,
    bool? isSelected,
  }) {
    return SuggestedTaskDraft(
      id: id,
      title: title ?? this.title,
      description: description ?? this.description,
      priority: priority ?? this.priority,
      dueDate: clearDueDate ? null : (dueDate ?? this.dueDate),
      assignedTo: clearAssignedTo ? null : (assignedTo ?? this.assignedTo),
      assignedGroup: clearAssignedGroup ? null : (assignedGroup ?? this.assignedGroup),
      isSelected: isSelected ?? this.isSelected,
    );
  }
}

class ContentSummaryResult {
  final List<String> bulletPoints;
  final List<String> keywords;
  final List<SuggestedTaskDraft> suggestedTasks;

  const ContentSummaryResult({
    required this.bulletPoints,
    required this.keywords,
    required this.suggestedTasks,
  });

  /// Clean content-only bullet summary (no statistical fluff)
  String get formattedMarkdown {
    final buffer = StringBuffer();
    buffer.writeln('📌 **Kurzzusammenfassung (Kernaussagen):**');
    if (bulletPoints.isEmpty) {
      buffer.writeln('• Keine Kernaussagen erkannt.');
    } else {
      for (final bp in bulletPoints) {
        buffer.writeln('• $bp');
      }
    }
    if (keywords.isNotEmpty) {
      buffer.writeln();
      buffer.writeln('🏷️ **Themen:** ${keywords.map((k) => '#$k').join('  ')}');
    }
    return buffer.toString().trim();
  }
}

class TextAnalysisEngine {
  static final TextAnalysisEngine instance = TextAnalysisEngine._internal();
  TextAnalysisEngine._internal();

  static const Set<String> _germanStopWords = {
    'der', 'die', 'das', 'und', 'ist', 'in', 'für', 'von', 'mit', 'zu', 'auf',
    'den', 'des', 'dem', 'dass', 'ein', 'eine', 'einer', 'einem', 'einen', 'eines',
    'nicht', 'auch', 'es', 'an', 'als', 'nach', 'wie', 'im', 'bei', 'aus', 'um',
    'aber', 'wird', 'werden', 'sind', 'war', 'wurde', 'haben', 'hat', 'hatte',
    'vor', 'über', 'durch', 'man', 'nur', 'noch', 'sehr', 'so', 'oder', 'sie',
    'er', 'wir', 'ihr', 'ich', 'du', 'ihnen', 'ihre', 'ihrem', 'ihren', 'sein',
    'seine', 'seinem', 'seinen', 'dies', 'diese', 'dieser', 'diesem', 'diesen',
    'kann', 'können', 'soll', 'sollen', 'muss', 'müssen', 'hier', 'dort', 'da',
    'zur', 'vom', 'beim', 'ins', 'zum', 'am', 'unter', 'zwischen', 'dann', 'doch',
    'mal', 'eben', 'halt', 'also', 'jetzt', 'schon', 'wieder', 'mehr', 'immer',
    'wenn', 'weil', 'damit', 'sich', 'uns', 'euch', 'was', 'wer', 'wo', 'wann',
    'etwas', 'alles', 'alle', 'viele', 'gibt', 'gehen', 'geht', 'machen', 'macht',
    'würde', 'sollte', 'könnte', 'wäre', 'hatten', 'waren', 'worden', 'seid',
    'bitte', 'danke', 'hallo', 'guten', 'tag', 'morgen'
  };

  /// Content-focused bullet-point summary + actionable task suggestions.
  /// Works reliably for both written notes and continuous unpunctuated voice transcripts.
  /// Contains NO statistical filler (word counts, char counts, Flesch index, etc.).
  ContentSummaryResult summarizeContent(String rawText, {String? noteTitle}) {
    final cleaned = _stripMetaHeaders(rawText).trim();
    if (cleaned.isEmpty) {
      return const ContentSummaryResult(
        bulletPoints: [],
        keywords: [],
        suggestedTasks: [],
      );
    }

    // 1. Segment text into meaningful ideas/clauses (supports punctuated & spoken text)
    final segments = _segmentIdeas(cleaned);

    // 2. Extract keywords for topic weighting & tags
    final keywords = extractKeywords(cleaned, maxCount: 6);
    final wordFreq = _buildWordFrequencies(cleaned);

    // 3. Score each segment strictly by semantic/informational content
    final scored = <_ScoredSentence>[];
    final infoSignals = RegExp(
      r'\b(beschlossen|vereinbart|entschieden|ziel|ergebnis|problem|lösung|wichtig|termin|datum|projekt|kunde|auftrag|kosten|budget|preis|lieferung|qualität|prüfung|freigabe|status|plan|nächster|schritt|frist|deadline|angebot|vertrag|bestellung|wartung|prüfung|besprechung|feedback)\b',
      caseSensitive: false,
    );
    final concreteDetailSignals = RegExp(
      r'(\d+([.,]\d+)?\s*(€|eur|%|uhr|tage?|wochen?|monate?|stück|stk|mm|cm|m|kg|min|std)?|\b(montag|dienstag|mittwoch|donnerstag|freitag|samstag|sonntag|heute|morgen|übermorgen|nächste woche)\b)',
      caseSensitive: false,
    );

    for (int i = 0; i < segments.length; i++) {
      final seg = segments[i];
      final condensed = _cleanBulletText(seg);
      if (condensed.length < 6) continue;

      final words = condensed
          .split(RegExp(r'\s+'))
          .map((w) => w.replaceAll(RegExp(r'[^\wöäüßÖÄÜ]'), ''))
          .where((w) => w.isNotEmpty)
          .toList();
      if (words.isEmpty) continue;

      double score = 0;
      int contentWordCount = 0;
      for (final w in words) {
        final lower = w.toLowerCase();
        if (lower.length > 3 && !_germanStopWords.contains(lower)) {
          contentWordCount++;
          final key = '${w[0].toUpperCase()}${w.substring(1)}';
          score += (wordFreq[key] ?? 1) * 1.2;
          // German nouns (capitalized mid-sentence) carry strong topical meaning
          if (w[0] == w[0].toUpperCase() && w[0] != w[0].toLowerCase()) {
            score += 1.4;
          }
        }
      }

      // Normalize slightly so very long run-on segments don't unfairly dominate
      final density = contentWordCount / max(1, words.length);
      score = (score / max(1.0, words.length * 0.45)) + (density * 5.0);

      if (infoSignals.hasMatch(condensed)) score += 4.0;
      if (concreteDetailSignals.hasMatch(condensed)) score += 3.0;
      if (i == 0) score += 2.0; // Opening topic context
      if (i == segments.length - 1 && segments.length > 2) score += 1.2; // Closing conclusion

      scored.add(_ScoredSentence(sentence: condensed, score: score, index: i));
    }

    // 4. Select diverse, non-redundant top bullet points (3 to 6 bullets)
    scored.sort((a, b) => b.score.compareTo(a.score));
    final desiredCount = segments.length <= 2
        ? segments.length
        : min(6, max(3, (segments.length * 0.55).ceil()));

    final selected = <_ScoredSentence>[];
    for (final candidate in scored) {
      if (selected.length >= desiredCount) break;
      final isDuplicate = selected.any(
        (existing) => _jaccardSimilarity(existing.sentence, candidate.sentence) > 0.62,
      );
      if (!isDuplicate) {
        selected.add(candidate);
      }
    }

    // Preserve logical/chronological flow of the recording/note
    selected.sort((a, b) => a.index.compareTo(b.index));

    final bulletPoints = selected.map((s) => _formatConciseBullet(s.sentence)).toList();

    // If raw text was very short and yielded no bullets, use cleaned text as single bullet
    if (bulletPoints.isEmpty && cleaned.isNotEmpty) {
      bulletPoints.add(_formatConciseBullet(_cleanBulletText(cleaned)));
    }

    // 5. Extract actionable, editable task suggestions
    final suggestedTasks = extractSuggestedTasks(cleaned, noteTitle: noteTitle);

    return ContentSummaryResult(
      bulletPoints: bulletPoints,
      keywords: keywords,
      suggestedTasks: suggestedTasks,
    );
  }

  /// Extracts smart, editable German task suggestions from written or spoken text.
  List<SuggestedTaskDraft> extractSuggestedTasks(String rawText, {String? noteTitle}) {
    final cleaned = _stripMetaHeaders(rawText).trim();
    if (cleaned.isEmpty) return [];

    final segments = _segmentIdeas(cleaned);
    final drafts = <SuggestedTaskDraft>[];
    final seenTitles = <String>{};

    final explicitChecklist = RegExp(r'^(\[\s*\]|□|to-?do:?|aufgabe:?)\s*(.+)$', caseSensitive: false);
    final actionVerbPattern = RegExp(
      r'\b(muss|müssen|müsste|müssten|soll|sollen|sollte|sollten|bitte|dringend|wichtig|nicht vergessen|aufgabe|to-?do|'
      r'prüfen|überprüfen|kontrollieren|freigeben|abstimmen|erledigen|kontaktieren|einreichen|besprechen|'
      r'vorbereiten|senden|versenden|schicken|abschicken|anrufen|zurückrufen|bestellen|erstellen|schreiben|'
      r'aktualisieren|überarbeiten|organisieren|planen|kaufen|reparieren|warten|vereinbaren|klären|fertigstellen|'
      r'beauftragen|nachfragen|nachhaken|dokumentieren|weiterleiten|beantworten|kalkulieren|vergleichen|liefern|abholen)\b',
      caseSensitive: false,
    );

    for (final rawSeg in segments) {
      final trimmed = rawSeg.trim();
      if (trimmed.length < 4) continue;

      // Ignore already checked items "[x]"
      if (RegExp(r'^\[[xX]\]').hasMatch(trimmed)) continue;

      String? candidateText;
      bool isExplicit = false;

      final checklistMatch = explicitChecklist.firstMatch(trimmed);
      if (checklistMatch != null) {
        candidateText = checklistMatch.group(2)?.trim();
        isExplicit = true;
      } else if (actionVerbPattern.hasMatch(trimmed)) {
        candidateText = trimmed;
      }

      if (candidateText == null || candidateText.length < 4) continue;

      // Split compound action clauses on " und dann " or "; " into distinct tasks if appropriate
      final subActions = _splitCompoundTasks(candidateText);
      for (final sub in subActions) {
        final taskTitle = _toActionableTaskTitle(sub);
        if (taskTitle.length < 4) continue;

        final normKey = taskTitle.toLowerCase().replaceAll(RegExp(r'[^\wöäüß]'), '');
        if (seenTitles.contains(normKey)) continue;
        seenTitles.add(normKey);

        final priority = _detectPriority(sub);
        final dueDate = _detectDueDate(sub);

        drafts.add(SuggestedTaskDraft(
          title: taskTitle,
          description: isExplicit || sub == taskTitle ? '' : 'Aus Aufzeichnung: $sub',
          priority: priority,
          dueDate: dueDate,
          isSelected: true,
        ));
      }
    }

    // If no explicit action verbs were found, derive 1 helpful follow-up suggestion from top content
    if (drafts.isEmpty && segments.isNotEmpty) {
      final firstClean = _cleanBulletText(segments.first);
      final fallbackTitle = (noteTitle != null && noteTitle.trim().isNotEmpty)
          ? 'Nachbereitung: ${noteTitle.trim()}'
          : 'Nachbereiten: ${_truncateText(firstClean, 60)}';
      drafts.add(SuggestedTaskDraft(
        title: fallbackTitle,
        description: firstClean,
        priority: 'medium',
        dueDate: DateTime.now().add(const Duration(days: 1)),
        isSelected: true,
      ));
    }

    return drafts.take(8).toList();
  }

  /// Legacy structured report (kept for backwards compatibility with existing callers).
  String analyze(String rawText) {
    final text = rawText.trim();
    if (text.isEmpty) return 'Kein Text zur Analyse vorhanden.';

    final words = text
        .split(RegExp(r'\s+'))
        .map((w) => w.replaceAll(RegExp(r'[^\wöäüßÖÄÜ]'), ''))
        .where((w) => w.isNotEmpty)
        .toList();

    final wordCount = words.length;
    final charCount = text.length;
    final paragraphs = text.split(RegExp(r'\n\s*\n')).where((p) => p.trim().isNotEmpty).length;

    final rawSentences = text
        .split(RegExp(r'(?<=[.!?])\s+|\n+'))
        .map((s) => s.trim())
        .where((s) => s.length > 5)
        .toList();

    final sentenceCount = max(1, rawSentences.length);
    final avgWordsPerSentence = (wordCount / sentenceCount).toStringAsFixed(1);
    final readingTimeMinutes = max(1, (wordCount / 200).ceil());

    final summary = summarizeContent(text);

    final buffer = StringBuffer();
    buffer.writeln('📋 **Textanalyse & Zusammenfassung**\n');
    buffer.writeln('### 📌 Kernaussagen (Kurzzusammenfassung):');
    for (final bp in summary.bulletPoints) {
      buffer.writeln('• $bp');
    }
    buffer.writeln();

    if (summary.keywords.isNotEmpty) {
      buffer.writeln('### 🏷️ Zentrale Schlagwörter & Themen:');
      buffer.writeln(summary.keywords.map((k) => '`#$k`').join('   '));
      buffer.writeln();
    }

    if (summary.suggestedTasks.isNotEmpty) {
      buffer.writeln('### ⚡ Erkannte Handlungsfelder & Aufgaben:');
      for (final task in summary.suggestedTasks.take(4)) {
        buffer.writeln('• [ ] ${task.title}');
      }
      buffer.writeln();
    }

    buffer.writeln('### 📊 Kennzahlen:');
    buffer.writeln('• **Umfang:** $wordCount Wörter, $charCount Zeichen, $sentenceCount Sätze, $paragraphs Absätze (Ø $avgWordsPerSentence Wörter/Satz)');
    buffer.writeln('• **Lesedauer:** ca. $readingTimeMinutes Minute${readingTimeMinutes > 1 ? "n" : ""}');

    return buffer.toString();
  }

  /// Improves grammar, formatting and structure locally
  String improve(String text) {
    if (text.trim().isEmpty) return text;

    final lines = text.split('\n');
    final formattedLines = <String>[];

    for (var line in lines) {
      var trimmed = line.trim();
      if (trimmed.isEmpty) {
        formattedLines.add('');
        continue;
      }

      if (trimmed.isNotEmpty && RegExp(r'^[a-zäöü]').hasMatch(trimmed)) {
        trimmed = trimmed[0].toUpperCase() + trimmed.substring(1);
      }

      trimmed = trimmed.replaceAll(RegExp(r'[ \t]{2,}'), ' ');

      if (RegExp(r'^[-*•]\s+').hasMatch(trimmed)) {
        trimmed = '• ${trimmed.replaceAll(RegExp(r'^[-*•]\s+'), '')}';
      }

      formattedLines.add(trimmed);
    }

    return formattedLines.join('\n');
  }

  /// Extracts the most prominent keywords (Schlagwörter) from text
  List<String> extractKeywords(String rawText, {int maxCount = 8}) {
    final text = _stripMetaHeaders(rawText).trim();
    if (text.isEmpty) return [];

    final wordFreq = _buildWordFrequencies(text);
    final sorted = wordFreq.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return sorted.take(maxCount).map((e) => e.key).toList();
  }

  Map<String, int> _buildWordFrequencies(String text) {
    final words = text
        .split(RegExp(r'\s+'))
        .map((w) => w.replaceAll(RegExp(r'[^\wöäüßÖÄÜ]'), ''))
        .where((w) => w.isNotEmpty)
        .toList();

    final wordFreq = <String, int>{};
    for (final w in words) {
      final lower = w.toLowerCase();
      if (lower.length > 3 && !_germanStopWords.contains(lower) && !RegExp(r'^\d+$').hasMatch(lower)) {
        final capitalized = w.length > 1 ? '${w[0].toUpperCase()}${w.substring(1)}' : w;
        wordFreq[capitalized] = (wordFreq[capitalized] ?? 0) + 1;
      }
    }
    return wordFreq;
  }

  String _stripMetaHeaders(String rawText) {
    final lines = rawText.split('\n');
    final kept = <String>[];
    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.startsWith('🎙️ **Sprachaufzeichnung') ||
          trimmed.startsWith('📋 **Zusammenfassung') ||
          trimmed.startsWith('📌 **Kurzzusammenfassung') ||
          trimmed.startsWith('🏷️ **Themen:') ||
          trimmed.startsWith('### ')) {
        continue;
      }
      kept.add(line);
    }
    return kept.join('\n');
  }

  List<String> _segmentIdeas(String text) {
    final roughParts = text
        .split(RegExp(r'(?<=[.!?])\s+|\n+|(?:\s*[;]\s*)'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    final discourseSplitter = RegExp(
      r'(?:,\s+|\s+)(?=(?:außerdem|zusätzlich|danach|anschließend|weiterhin|zweitens|drittens|viertens|zum schluss|abschließend|wichtig ist|und dann|und bitte|bitte noch|wir müssen|ich muss|es muss|nicht vergessen)\b)',
      caseSensitive: false,
    );

    final result = <String>[];
    for (final part in roughParts) {
      // Remove leading bullet markers if present (except checkboxes)
      final cleanedPart = part.replaceFirst(RegExp(r'^[•\-\*]\s+'), '').trim();
      if (cleanedPart.isEmpty) continue;

      final wordCount = cleanedPart.split(RegExp(r'\s+')).length;
      if (wordCount > 16) {
        final subParts = cleanedPart
            .split(discourseSplitter)
            .map((s) => s.trim())
            .where((s) => s.length > 4)
            .toList();
        if (subParts.length > 1) {
          result.addAll(subParts);
          continue;
        }
      }
      result.add(cleanedPart);
    }
    return result;
  }

  String _cleanBulletText(String raw) {
    var text = raw.trim();
    text = text.replaceFirst(RegExp(r'^(\[\s*[xX ]?\s*\]|[-*•□])\s*'), '');
    text = text.replaceAll(RegExp(r'\*\*'), '');

    // Remove spoken German filler prefixes
    final fillerPrefix = RegExp(
      r'^(?:also|ähm?|ja|nun|okay|ok|gut|äh|sozusagen|eigentlich|übrigens|wie gesagt|ich wollte noch sagen,?\s*(?:dass)?|wir haben besprochen,?\s*(?:dass)?)\s*,?\s*',
      caseSensitive: false,
    );
    while (fillerPrefix.hasMatch(text)) {
      text = text.replaceFirst(fillerPrefix, '').trim();
    }

    // Collapse multiple spaces
    text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return text;
  }

  String _formatConciseBullet(String text) {
    var result = text.trim();
    if (result.isEmpty) return result;
    result = result[0].toUpperCase() + result.substring(1);
    if (result.length > 150) {
      result = _truncateText(result, 145);
    }
    if (!RegExp(r'[.!?]$').hasMatch(result)) {
      result = '$result.';
    }
    return result;
  }

  String _truncateText(String text, int maxLen) {
    if (text.length <= maxLen) return text;
    final cut = text.substring(0, maxLen);
    final lastSpace = cut.lastIndexOf(' ');
    if (lastSpace > maxLen * 0.6) {
      return '${cut.substring(0, lastSpace)}…';
    }
    return '$cut…';
  }

  List<String> _splitCompoundTasks(String text) {
    final parts = text
        .split(RegExp(r'\s+(?:und dann|sowie|außerdem)\s+|;\s*', caseSensitive: false))
        .map((s) => s.trim())
        .where((s) => s.length > 4)
        .toList();
    return parts.isNotEmpty ? parts : [text];
  }

  String _toActionableTaskTitle(String raw) {
    var s = _cleanBulletText(raw);

    // Strip leading polite/modal wrappers to create a crisp imperative/infinitive task title
    final modalWrappers = [
      RegExp(r'^(?:wir|ich|man|das team)\s+(?:müssen|muss|müssten|sollen|soll|sollten|wollen|werden)\s+(?:noch\s+)?(?:unbedingt\s+)?(?:dringend\s+)?(?:bitte\s+)?', caseSensitive: false),
      RegExp(r'^(?:es\s+muss|es\s+sollte|es\s+ist\s+wichtig,?\s*(?:dass\s+wir)?)\s+(?:noch\s+)?', caseSensitive: false),
      RegExp(r'^(?:bitte\s+(?:noch\s+)?|nicht\s+vergessen,?\s*(?:zu\s+)?|denk(?:e|t)?\s+daran,?\s*)', caseSensitive: false),
      RegExp(r'^(?:aufgabe|to-?do)\s*:\s*', caseSensitive: false),
    ];

    for (final rx in modalWrappers) {
      s = s.replaceFirst(rx, '').trim();
    }

    // Strip trailing period
    s = s.replaceAll(RegExp(r'[.]+$'), '').trim();
    if (s.isEmpty) return '';

    s = s[0].toUpperCase() + s.substring(1);
    return _truncateText(s, 110);
  }

  String _detectPriority(String text) {
    final lower = text.toLowerCase();
    if (RegExp(r'\b(dringend|sofort|eilig|kritisch|wichtig|unbedingt|prio|asap|heute noch|deadline)\b')
        .hasMatch(lower)) {
      return 'high';
    }
    if (RegExp(r'\b(optional|irgendwann|später|bei gelegenheit|niedrig)\b').hasMatch(lower)) {
      return 'low';
    }
    return 'medium';
  }

  DateTime? _detectDueDate(String text) {
    final lower = text.toLowerCase();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 17, 0);

    if (RegExp(r'\bheute\b').hasMatch(lower)) {
      return today;
    }
    if (RegExp(r'\bübermorgen\b').hasMatch(lower)) {
      return today.add(const Duration(days: 2));
    }
    if (RegExp(r'\bmorgen\b').hasMatch(lower)) {
      return today.add(const Duration(days: 1));
    }
    if (RegExp(r'\bnächste\s+woche\b').hasMatch(lower)) {
      return today.add(const Duration(days: 7));
    }

    // German weekday matching
    const weekdays = {
      'montag': DateTime.monday,
      'dienstag': DateTime.tuesday,
      'mittwoch': DateTime.wednesday,
      'donnerstag': DateTime.thursday,
      'freitag': DateTime.friday,
      'samstag': DateTime.saturday,
      'sonntag': DateTime.sunday,
    };
    for (final entry in weekdays.entries) {
      if (RegExp('\\b${entry.key}\\b').hasMatch(lower)) {
        int diff = (entry.value - today.weekday) % 7;
        if (diff <= 0) diff += 7;
        return today.add(Duration(days: diff));
      }
    }

    // Explicit German date DD.MM. or DD.MM.YYYY
    final dateMatch = RegExp(r'\b(\d{1,2})\.(\d{1,2})\.(\d{2,4})?\b').firstMatch(lower);
    if (dateMatch != null) {
      final day = int.tryParse(dateMatch.group(1)!);
      final month = int.tryParse(dateMatch.group(2)!);
      final yearRaw = dateMatch.group(3);
      if (day != null && month != null && day >= 1 && day <= 31 && month >= 1 && month <= 12) {
        int year = now.year;
        if (yearRaw != null && yearRaw.isNotEmpty) {
          final parsedY = int.tryParse(yearRaw) ?? now.year;
          year = parsedY < 100 ? 2000 + parsedY : parsedY;
        }
        try {
          return DateTime(year, month, day, 17, 0);
        } catch (_) {}
      }
    }

    return null;
  }

  double _jaccardSimilarity(String a, String b) {
    final setA = a
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .map((w) => w.replaceAll(RegExp(r'[^\wöäüß]'), ''))
        .where((w) => w.length > 2)
        .toSet();
    final setB = b
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .map((w) => w.replaceAll(RegExp(r'[^\wöäüß]'), ''))
        .where((w) => w.length > 2)
        .toSet();
    if (setA.isEmpty || setB.isEmpty) return 0;
    final intersection = setA.intersection(setB).length;
    final union = setA.union(setB).length;
    return intersection / max(1, union);
  }
}

class _ScoredSentence {
  final String sentence;
  final double score;
  final int index;

  _ScoredSentence({
    required this.sentence,
    required this.score,
    required this.index,
  });
}
