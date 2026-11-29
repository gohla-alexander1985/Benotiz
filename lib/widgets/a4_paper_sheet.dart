import 'package:flutter/material.dart';

class A4PaperSheet extends StatelessWidget {
  final String paperType; // 'blank', 'grid', 'lined', 'dots', 'cornell', 'meeting', 'planner', 'custom'
  final String? backgroundImageBase64;
  final bool? isDarkMode;
  final Widget child;

  const A4PaperSheet({
    super.key,
    required this.paperType,
    this.backgroundImageBase64,
    this.isDarkMode,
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
        final minSheetHeight = sheetWidth * 1.4142; // DIN A4 Seitenverhältnis 1 : √2 (1.4142)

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

  A4PaperPainter({
    required this.paperType,
    this.backgroundImageBase64,
    this.isDark = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (paperType == 'blank') return;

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
      oldDelegate.isDark != isDark;
}
