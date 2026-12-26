import 'dart:async';

import 'package:flutter/material.dart';

/// A search box that reports its text once the typing stops, so a list is filtered or asked for once and
/// not for every letter. The keyboard's search key and the clear button report at once.
class SearchField extends StatefulWidget {
  const SearchField({super.key, required this.onSearch, this.decoration = const InputDecoration(), this.initial = '', this.wait = const Duration(milliseconds: 350), this.autofocus = false});

  /// Gets the text without spaces at its ends, only when it has changed.
  final ValueChanged<String> onSearch;

  /// The app's own look. The clear button is added to it.
  final InputDecoration decoration;
  final String initial;
  final Duration wait;
  final bool autofocus;

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  late final _text = TextEditingController(text: widget.initial);
  late String _reported = widget.initial.trim();
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _report() {
    _timer?.cancel();
    final text = _text.text.trim();
    if (text == _reported) return;
    _reported = text;
    widget.onSearch(text);
  }

  void _typed(String _) {
    _timer?.cancel();
    _timer = Timer(widget.wait, _report);
  }

  void _clear() {
    _text.clear();
    _report();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: _text,
        builder: (context, value, _) => TextField(
          controller: _text,
          autofocus: widget.autofocus,
          textInputAction: TextInputAction.search,
          onChanged: _typed,
          onSubmitted: (_) => _report(),
          decoration: value.text.isEmpty
              ? widget.decoration
              : widget.decoration.copyWith(suffixIcon: IconButton(icon: const Icon(Icons.clear, size: 18), tooltip: 'Clear the search', onPressed: _clear)),
        ),
      );
}
