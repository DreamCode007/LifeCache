import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';

/// Text with Ledger citations ([E:id], [S:id], [I:id]) turned into small tappable chips.
class CitationText extends StatefulWidget {
  const CitationText({super.key, required this.text, required this.onCite, this.style});

  final String text;
  final void Function(String prefix, String id) onCite;
  final TextStyle? style;

  @override
  State<CitationText> createState() => _CitationTextState();
}

class _CitationTextState extends State<CitationText> {
  static final RegExp _re = RegExp(r'\[(E|S|I):([A-Za-z0-9_\-]+)\]');
  final List<TapGestureRecognizer> _recognizers = [];

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  Color _color(String p) => switch (p) {
        'E' => AppColors.teal,
        'S' => AppColors.blue,
        _ => AppColors.amber,
      };

  @override
  Widget build(BuildContext context) {
    _disposeRecognizers();
    final base = widget.style ?? AppText.body(15, color: AppColors.ink, height: 1.5);
    final spans = <InlineSpan>[];
    var last = 0;
    for (final m in _re.allMatches(widget.text)) {
      if (m.start > last) spans.add(TextSpan(text: widget.text.substring(last, m.start)));
      final prefix = m.group(1)!;
      final id = m.group(2)!;
      spans.add(WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: GestureDetector(
          onTap: () => widget.onCite(prefix, id),
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 2),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(color: _color(prefix).withValues(alpha: 0.16), borderRadius: BorderRadius.circular(6)),
            child: Text(prefix, style: AppText.body(10, weight: FontWeight.w800, color: _color(prefix), height: 1.2)),
          ),
        ),
      ));
      last = m.end;
    }
    if (last < widget.text.length) spans.add(TextSpan(text: widget.text.substring(last)));
    return Text.rich(TextSpan(style: base, children: spans));
  }
}
