import 'package:flutter/material.dart';

/// Keeps the submitted query visible while the user browses the catalogue.
class MobileSearchField extends StatefulWidget {
  const MobileSearchField({
    required this.query,
    required this.english,
    required this.onSearch,
    required this.onVoice,
    super.key,
  });

  final String query;
  final bool english;
  final ValueChanged<String> onSearch;
  final VoidCallback onVoice;

  @override
  State<MobileSearchField> createState() => _MobileSearchFieldState();
}

class _MobileSearchFieldState extends State<MobileSearchField> {
  late final text = TextEditingController(text: widget.query);
  final focus = FocusNode();

  @override
  void didUpdateWidget(MobileSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query != oldWidget.query && widget.query != text.text) {
      text.text = widget.query;
    }
  }

  @override
  void dispose() {
    focus.dispose();
    text.dispose();
    super.dispose();
  }

  void submit(String value) {
    focus.unfocus();
    widget.onSearch(value.trim());
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final label = widget.english ? 'Search' : 'Поиск';
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(28),
      borderSide: BorderSide(color: colors.outlineVariant),
    );
    return LayoutBuilder(
      builder: (context, bounds) {
        final compact =
            bounds.maxWidth <
            104 + MediaQuery.textScalerOf(context).scale(16) * 3.4;
        return TextField(
          key: const ValueKey('mobile-search-input'),
          controller: text,
          focusNode: focus,
          textInputAction: TextInputAction.search,
          onSubmitted: submit,
          onTapOutside: (_) => focus.unfocus(),
          decoration: InputDecoration(
            hintText: label,
            hintMaxLines: 1,
            prefixIcon: compact
                ? null
                : IconButton(
                    key: const ValueKey('mobile-search-open'),
                    tooltip: label,
                    onPressed: () => focus.hasFocus
                        ? submit(text.text)
                        : focus.requestFocus(),
                    icon: const Icon(Icons.search_rounded),
                  ),
            suffixIcon: ValueListenableBuilder<TextEditingValue>(
              valueListenable: text,
              builder: (_, value, _) => value.text.isEmpty
                  ? IconButton(
                      key: const ValueKey('mobile-search-voice'),
                      tooltip: widget.english
                          ? 'Voice search'
                          : 'Голосовой поиск',
                      onPressed: () {
                        focus.unfocus();
                        widget.onVoice();
                      },
                      icon: const Icon(Icons.mic_none_rounded),
                    )
                  : IconButton(
                      tooltip: widget.english
                          ? 'Clear search'
                          : 'Очистить поиск',
                      onPressed: () {
                        text.clear();
                        if (widget.query.isNotEmpty) widget.onSearch('');
                        focus.requestFocus();
                      },
                      icon: const Icon(Icons.close_rounded),
                    ),
            ),
            filled: true,
            fillColor: colors.surfaceContainerLow,
            border: border,
            enabledBorder: border,
            focusedBorder: border.copyWith(
              borderSide: BorderSide(color: colors.primary, width: 2),
            ),
            contentPadding: EdgeInsets.fromLTRB(compact ? 14 : 0, 14, 0, 14),
          ),
        );
      },
    );
  }
}
