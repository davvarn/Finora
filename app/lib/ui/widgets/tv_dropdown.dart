import 'package:flutter/material.dart';

/// TV-optimized dropdown button with high-contrast glowing focus outline,
/// subtle background tint, and tactile scale feedback on TV remote navigation.
class TvDropdownButton<T> extends StatefulWidget {
  const TvDropdownButton({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.focusNode,
    this.dropdownColor,
    this.hint,
    this.disabledHint,
  });

  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final FocusNode? focusNode;
  final Color? dropdownColor;
  final Widget? hint;
  final Widget? disabledHint;

  @override
  State<TvDropdownButton<T>> createState() => _TvDropdownButtonState<T>();
}

class _TvDropdownButtonState<T> extends State<TvDropdownButton<T>> {
  late final FocusNode _effectiveFocusNode;
  bool _isFocused = false;

  @override
  void initState() {
    super.initState();
    _effectiveFocusNode = widget.focusNode ?? FocusNode(debugLabel: 'TvDropdown_${widget.value}');
    _effectiveFocusNode.addListener(_onFocusChange);
  }

  @override
  void didUpdateWidget(covariant TvDropdownButton<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode && widget.focusNode != null) {
      _effectiveFocusNode.removeListener(_onFocusChange);
      _effectiveFocusNode = widget.focusNode!;
      _effectiveFocusNode.addListener(_onFocusChange);
    }
  }

  @override
  void dispose() {
    _effectiveFocusNode.removeListener(_onFocusChange);
    if (widget.focusNode == null) {
      _effectiveFocusNode.dispose();
    }
    super.dispose();
  }

  void _onFocusChange() {
    if (mounted) {
      setState(() {
        _isFocused = _effectiveFocusNode.hasFocus;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final screenW = MediaQuery.sizeOf(context).width;
    final compact = screenW < 600;
    final maxLabelWidth = compact ? 108.0 : 240.0;

    return AnimatedScale(
      scale: _isFocused ? 1.04 : 1.0,
      duration: const Duration(milliseconds: 140),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: EdgeInsets.symmetric(horizontal: compact ? 11 : 14, vertical: 6),
        decoration: BoxDecoration(
          color: _isFocused
              ? accent.withValues(alpha: 0.22)
              : Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: _isFocused ? accent : Colors.white24,
            width: _isFocused ? 2.5 : 1.0,
          ),
          boxShadow: _isFocused
              ? [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.55),
                    blurRadius: 14,
                    spreadRadius: 1.5,
                  ),
                ]
              : null,
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            focusNode: _effectiveFocusNode,
            value: widget.value,
            items: widget.items,
            selectedItemBuilder: (ctx) => [
              for (final item in widget.items)
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxLabelWidth),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: 1.0,
                    child: DefaultTextStyle.merge(
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      child: item.child,
                    ),
                  ),
                ),
            ],
            onChanged: widget.onChanged,
            isDense: true,
            dropdownColor: widget.dropdownColor ?? const Color(0xFF20202C),
            icon: Padding(
              padding: EdgeInsets.only(left: compact ? 4 : 8),
              child: Icon(
                Icons.arrow_drop_down,
                color: _isFocused ? accent : Colors.white70,
                size: compact ? 20 : 24,
              ),
            ),
            style: TextStyle(
              color: _isFocused ? Colors.white : Colors.white70,
              fontSize: compact ? 13 : 14,
              fontWeight: _isFocused ? FontWeight.w700 : FontWeight.w500,
            ),
            hint: widget.hint,
            disabledHint: widget.disabledHint,
          ),
        ),
      ),
    );
  }
}
