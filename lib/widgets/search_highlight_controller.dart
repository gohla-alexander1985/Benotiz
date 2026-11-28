import 'package:flutter/material.dart';

class SearchHighlightController extends TextEditingController {
  String _searchQuery = '';
  int _currentMatchIndex = -1;
  List<TextSelection> _matches = [];

  SearchHighlightController({super.text});

  String get searchQuery => _searchQuery;
  int get currentMatchIndex => _currentMatchIndex;
  int get matchCount => _matches.length;
  List<TextSelection> get matches => _matches;

  void setSearchQuery(String query) {
    final clean = query.trim();
    if (_searchQuery == clean) return;
    _searchQuery = clean;
    _recalculateMatches();
    if (_matches.isNotEmpty && _currentMatchIndex >= 0) {
      selection = _matches[_currentMatchIndex];
    }
    notifyListeners();
  }

  void _recalculateMatches() {
    _matches = [];
    if (_searchQuery.isEmpty) {
      _currentMatchIndex = -1;
      return;
    }

    try {
      final pattern = RegExp(RegExp.escape(_searchQuery), caseSensitive: false);
      for (final match in pattern.allMatches(text)) {
        _matches.add(TextSelection(
          baseOffset: match.start,
          extentOffset: match.end,
        ));
      }

      if (_matches.isNotEmpty) {
        if (_currentMatchIndex < 0 || _currentMatchIndex >= _matches.length) {
          _currentMatchIndex = 0;
        }
      } else {
        _currentMatchIndex = -1;
      }
    } catch (_) {
      _matches = [];
      _currentMatchIndex = -1;
    }
  }

  /// Jumps to the next search match and highlights it
  void nextMatch() {
    if (_matches.isEmpty) return;
    _currentMatchIndex = (_currentMatchIndex + 1) % _matches.length;
    selection = _matches[_currentMatchIndex];
    notifyListeners();
  }

  /// Jumps to the previous search match and highlights it
  void previousMatch() {
    if (_matches.isEmpty) return;
    _currentMatchIndex = (_currentMatchIndex - 1 + _matches.length) % _matches.length;
    selection = _matches[_currentMatchIndex];
    notifyListeners();
  }

  /// Clears the active search query and highlights
  void clearSearch() {
    _searchQuery = '';
    _matches = [];
    _currentMatchIndex = -1;
    notifyListeners();
  }

  @override
  set text(String newText) {
    super.text = newText;
    if (_searchQuery.isNotEmpty) {
      _recalculateMatches();
    }
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (_searchQuery.isEmpty || _matches.isEmpty) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final defaultHighlightColor = isDark ? const Color(0xFF805B00) : const Color(0xFFFFF176);
    final activeHighlightColor = isDark ? const Color(0xFFE65100) : const Color(0xFFFFB74D);
    final textColor = isDark ? Colors.white : Colors.black87;

    final children = <InlineSpan>[];
    final fullText = text;
    int lastIndex = 0;

    for (int i = 0; i < _matches.length; i++) {
      final match = _matches[i];
      if (match.start > lastIndex && match.start <= fullText.length) {
        children.add(TextSpan(
          text: fullText.substring(lastIndex, match.start),
          style: style,
        ));
      }

      final isCurrent = i == _currentMatchIndex;
      final matchEnd = match.end <= fullText.length ? match.end : fullText.length;
      if (match.start < fullText.length) {
        children.add(TextSpan(
          text: fullText.substring(match.start, matchEnd),
          style: (style ?? const TextStyle()).copyWith(
            backgroundColor: isCurrent ? activeHighlightColor : defaultHighlightColor,
            color: textColor,
            fontWeight: FontWeight.bold,
          ),
        ));
      }
      lastIndex = matchEnd;
    }

    if (lastIndex < fullText.length) {
      children.add(TextSpan(
        text: fullText.substring(lastIndex),
        style: style,
      ));
    }

    return TextSpan(children: children, style: style);
  }
}
