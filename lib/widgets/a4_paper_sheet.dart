import 'package:flutter/material.dart';

class A4PaperSheet extends StatelessWidget {
  final String paperType; // 'blank', 'grid', 'lined', 'dots', 'cornell', 'meeting', 'planner', 'custom'
  final String? backgroundImageBase64;
  final bool? isDarkMode;
  final int pageCount;
  final Widget child;

  const A4PaperSheet({
    super.key,
    required this.paperType,
    this.backgroundImageBase64,
    this.isDarkMode,
    this.pageCount = 1,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = isDarkMode ?? (theme.brightness == Brightness.dark);

    return LayoutBuilder(
      builder: (context, constraints) {
        final screenWidth = MediaQuery.of(context).size.width;
        final availableWidth = constraints.maxWidth.isFinite ? constraints.maxWidth : screenWidth;
        // Dynamisch an den Bildschirm anpassen (auf Smartphones volle Breite minus Rand, auf Tablet/Desktop bis 820px)
        final sheetWidth = availableWidth > 844 ? 820.0 : (availableWidth - 16.0).clamp(260.0, 820.0);
        final singlePageHeight = sheetWidth * 1.4142; // DIN A4 Seitenverhältnis 1 : √2 (1.4142)
        final effectivePages = pageCount.clamp(1, 30);
        final minSheetHeight = singlePageHeight * effectivePages;

        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: sheetWidth,
              minHeight: minSheetHeight,
            ),
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(8),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withAlpha(isDark ? 50 : 20),
                    blurRadius: 16,
                    spreadRadius: 2,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: CustomPaint(
                painter: A4PaperPainter(
                  paperType: paperType,
                  backgroundImageBase64: backgroundImageBase64,
                  isDark: isDark,
                  singlePageHeight: singlePageHeight,
                ),
                child: Padding(
                  padding: EdgeInsets.only(
                    left: paperType == 'lined' ? (sheetWidth < 400 ? 36.0 : 46.0) : (paperType == 'cornell' ? (sheetWidth < 400 ? 16.0 : 24.0) : (sheetWidth < 400 ? 20.0 : 30.0)),
                    right: sheetWidth < 400 ? 18.0 : 30.0,
                    top: sheetWidth < 400 ? 24.0 : 34.0,
                    bottom: paperType == 'cornell' ? 120.0 : 36.0,
                  ),
                  child: child,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class A4PaperPainter extends CustomPainter {
  final String paperType;
  final String? backgroundImageBase64;
  final bool isDark;
  final double? singlePageHeight;

  A4PaperPainter({
    required this.paperType,
    this.backgroundImageBase64,
    this.isDark = false,
    this.singlePageHeight,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (paperType == 'grid' || paperType == 'planner') {
      _paintGrid(canvas, size);
    } else if (paperType == 'lined') {
      _paintLined(canvas, size);
    } else if (paperType == 'dots') {
      _paintDots(canvas, size);
    } else if (paperType == 'cornell') {
      _paintCornell(canvas, size);
    } else if (paperType == 'meeting') {
      _paintMeeting(canvas, size);
    }

    // Paint subtle DIN A4 page break dividers when content spans multiple pages
    if (singlePageHeight != null && singlePageHeight! > 200 && size.height > singlePageHeight! + 40) {
      _paintPageBreakDividers(canvas, size, singlePageHeight!);
    }
  }

  void _paintPageBreakDividers(Canvas canvas, Size size, double pageH) {
    final dividerPaint = Paint()
      ..color = isDark ? const Color(0xFF475569) : const Color(0xFF94A3B8)
      ..strokeWidth = 1.2;

    int pageNum = 2;
    for (double y = pageH; y < size.height - 20; y += pageH) {
      // Dashed horizontal page break line
      const dashWidth = 10.0;
      const dashSpace = 6.0;
      double x = 16;
      while (x < size.width - 16) {
        final endX = (x + dashWidth).clamp(0.0, size.width - 16);
        canvas.drawLine(Offset(x, y), Offset(endX, y), dividerPaint);
        x += dashWidth + dashSpace;
      }

      // Page label badge
      final tp = TextPainter(
        text: TextSpan(
          text: ' Seite $pageNum ',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: isDark ? const Color(0xFF90CAF9) : const Color(0xFF1565C0),
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          ),
        ),
        textDirection: TextDirection.ltr,
      );
      tp.layout();
      tp.paint(canvas, Offset(size.width - tp.width - 20, y - tp.height / 2));
      pageNum++;
    }
  }

  void _paintGrid(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = isDark ? const Color(0xFF334155) : const Color(0xFFD6E4F0) // Soft A4 Grid
      ..strokeWidth = 0.8;

    const step = 20.0; // ~5mm scale
    for (double x = 0; x <= size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y <= size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  void _paintLined(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = isDark ? const Color(0xFF334155) : const Color(0xFFCFD8DC)
      ..strokeWidth = 0.8;

    final marginPaint = Paint()
      ..color = isDark ? const Color(0xFFE57373) : const Color(0xFFEF9A9A) // Margin line
      ..strokeWidth = 1.2;

    const lineSpacing = 28.0;
    const startY = 60.0;

    for (double y = startY; y < size.height; y += lineSpacing) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);
    }

    // Vertical margin line at 42px
    canvas.drawLine(const Offset(42, 0), Offset(42, size.height), marginPaint);
  }

  void _paintDots(Canvas canvas, Size size) {
    final dotPaint = Paint()
      ..color = isDark ? const Color(0xFF475569) : const Color(0xFF90A4AE).withAlpha(150)
      ..style = PaintingStyle.fill;

    const step = 22.0;
    for (double x = step; x < size.width; x += step) {
      for (double y = step; y < size.height; y += step) {
        canvas.drawCircle(Offset(x, y), 1.2, dotPaint);
      }
    }
  }

  void _paintCornell(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = isDark ? const Color(0xFF334155) : const Color(0xFFCFD8DC)
      ..strokeWidth = 0.8;

    final dividerPaint = Paint()
      ..color = isDark ? const Color(0xFF60A5FA).withAlpha(150) : const Color(0xFF1565C0).withAlpha(120)
      ..strokeWidth = 1.8;

    // Cornell layout: Vertical cue column
    final cueColumnWidth = (size.width * 0.28).clamp(80.0, 200.0);
    canvas.drawLine(
      Offset(cueColumnWidth, 50),
      Offset(cueColumnWidth, size.height - 120),
      dividerPaint,
    );

    // Summary horizontal line at bottom 120px
    canvas.drawLine(
      Offset(0, size.height - 120),
      Offset(size.width, size.height - 120),
      dividerPaint,
    );

    // Horizontal ruled lines in right column
    const lineSpacing = 28.0;
    for (double y = 80.0; y < size.height - 120; y += lineSpacing) {
      canvas.drawLine(Offset(cueColumnWidth, y), Offset(size.width, y), linePaint);
    }
  }

  void _paintMeeting(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)
      ..strokeWidth = 0.8;

    const step = 24.0;
    for (double y = 80.0; y < size.height; y += step) {
      canvas.drawLine(Offset(20, y), Offset(size.width - 20, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant A4PaperPainter oldDelegate) =>
      oldDelegate.paperType != paperType ||
      oldDelegate.backgroundImageBase64 != backgroundImageBase64 ||
      oldDelegate.isDark != isDark ||
      oldDelegate.singlePageHeight != singlePageHeight;
}

/// Renders multiple stacked DIN A4 sheets with clear desk gaps, page templates,
/// and page number badges (Seite 1 / N ... Seite N / N) for the StylusCanvasScreen.
class MultiPageA4CanvasPainter extends CustomPainter {
  final String paperType;
  final bool isDark;
  final int pageCount;
  final double pageHeight;
  final double pageGap;

  MultiPageA4CanvasPainter({
    required this.paperType,
    required this.isDark,
    required this.pageCount,
    this.pageHeight = 1220.0,
    this.pageGap = 28.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final pitch = pageHeight + pageGap;
    final deskPaint = Paint()
      ..color = isDark ? const Color(0xFF0F172A) : const Color(0xFFE8EEF5);
    final paperPaint = Paint()
      ..color = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderPaint = Paint()
      ..color = isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    // Fill desk background so gaps between pages look like separate DIN A4 sheets
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), deskPaint);

    final singlePainter = A4PaperPainter(paperType: paperType, isDark: isDark);

    for (int i = 0; i < pageCount; i++) {
      final top = i * pitch;
      final pageRect = Rect.fromLTWH(0, top, size.width, pageHeight);
      final rrect = RRect.fromRectAndRadius(pageRect, const Radius.circular(8));

      // Subtle sheet elevation shadow
      canvas.drawShadow(
        Path()..addRRect(rrect),
        Colors.black.withAlpha(isDark ? 90 : 35),
        8.0,
        false,
      );

      // Paper sheet surface & border
      canvas.drawRRect(rrect, paperPaint);

      // Clip & paint the template lines/grid/dots/Cornell on each individual page
      canvas.save();
      canvas.clipRRect(rrect);
      canvas.translate(0, top);
      singlePainter.paint(canvas, Size(size.width, pageHeight));

      // Page number footer badge (e.g. "Seite 2 / 16")
      final tp = TextPainter(
        text: TextSpan(
          text: 'Seite ${i + 1} / $pageCount',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
          ),
        ),
        textDirection: TextDirection.ltr,
      );
      tp.layout();
      tp.paint(canvas, Offset(size.width - tp.width - 28, pageHeight - tp.height - 16));
      canvas.restore();

      canvas.drawRRect(rrect, borderPaint);
    }
  }

  @override
  bool shouldRepaint(covariant MultiPageA4CanvasPainter oldDelegate) =>
      oldDelegate.paperType != paperType ||
      oldDelegate.isDark != isDark ||
      oldDelegate.pageCount != pageCount ||
      oldDelegate.pageHeight != pageHeight ||
      oldDelegate.pageGap != pageGap;
}
