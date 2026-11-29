import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';

/// Key event handler for TV text inputs to ensure D-pad navigation never gets trapped.
KeyEventResult handleTvFieldKey(
  FocusNode node,
  BuildContext context,
  KeyEvent event, {
  VoidCallback? onEnter,
}) {
  if (event is! KeyDownEvent) return KeyEventResult.ignored;
  final k = event.logicalKey;

  if (k == LogicalKeyboardKey.arrowDown) {
    SystemChannels.textInput.invokeMethod('TextInput.hide');
    FocusScope.of(context).nextFocus();
    return KeyEventResult.handled;
  }
  if (k == LogicalKeyboardKey.arrowUp) {
    SystemChannels.textInput.invokeMethod('TextInput.hide');
    FocusScope.of(context).previousFocus();
    return KeyEventResult.handled;
  }
  if (k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.goBack) {
    SystemChannels.textInput.invokeMethod('TextInput.hide');
    FocusScope.of(context).nextFocus();
    return KeyEventResult.handled;
  }
  if (k == LogicalKeyboardKey.enter ||
      k == LogicalKeyboardKey.numpadEnter ||
      k == LogicalKeyboardKey.select) {
    if (onEnter != null) {
      onEnter();
      return KeyEventResult.handled;
    }
  }
  return KeyEventResult.ignored;
}

/// Wraps a standard TextField with D-pad navigation handling so that pressing
/// Arrow Down/Up on a TV remote moves focus outside the field instead of trapping the cursor.
class TvNavigableField extends StatefulWidget {
  const TvNavigableField({
    super.key,
    required this.child,
    this.focusNode,
    this.onEnterPressed,
  });

  final Widget child;
  final FocusNode? focusNode;
  final VoidCallback? onEnterPressed;

  @override
  State<TvNavigableField> createState() => _TvNavigableFieldState();
}

class _TvNavigableFieldState extends State<TvNavigableField> {
  FocusNode? _fallbackNode;
  FocusNode get _node => widget.focusNode ?? (_fallbackNode ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _attach(_node);
  }

  @override
  void didUpdateWidget(TvNavigableField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      _detach(oldWidget.focusNode);
      _attach(_node);
    }
  }

  void _attach(FocusNode node) {
    node.onKeyEvent = (n, e) => handleTvFieldKey(
          n,
          context,
          e,
          onEnter: widget.onEnterPressed,
        );
  }

  void _detach(FocusNode? node) {
    node?.onKeyEvent = null;
  }

  @override
  void dispose() {
    _detach(widget.focusNode);
    _fallbackNode?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, event) => handleTvFieldKey(
        node,
        context,
        event,
        onEnter: widget.onEnterPressed,
      ),
      child: widget.child,
    );
  }
}

/// Drop-in replacement for TextField that attaches a TV D-pad un-trapping FocusNode automatically.
class TvTextField extends StatefulWidget {
  const TvTextField({
    super.key,
    this.controller,
    this.focusNode,
    this.decoration = const InputDecoration(),
    this.keyboardType,
    this.textInputAction,
    this.obscureText = false,
    this.autofocus = false,
    this.onSubmitted,
    this.onChanged,
  });

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final InputDecoration decoration;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final bool obscureText;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;

  @override
  State<TvTextField> createState() => _TvTextFieldState();
}

class _TvTextFieldState extends State<TvTextField> {
  FocusNode? _internalNode;
  FocusNode get _effectiveNode => widget.focusNode ?? (_internalNode ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _effectiveNode.onKeyEvent = (node, event) => handleTvFieldKey(
          node,
          context,
          event,
          onEnter: () {
            if (widget.onSubmitted != null && widget.controller != null) {
              widget.onSubmitted!(widget.controller!.text);
            }
          },
        );
  }

  @override
  void didUpdateWidget(TvTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode?.onKeyEvent = null;
      _effectiveNode.onKeyEvent = (node, event) => handleTvFieldKey(
            node,
            context,
            event,
            onEnter: () {
              if (widget.onSubmitted != null && widget.controller != null) {
                widget.onSubmitted!(widget.controller!.text);
              }
            },
          );
    }
  }

  @override
  void dispose() {
    if (widget.focusNode != null) {
      widget.focusNode!.onKeyEvent = null;
    }
    _internalNode?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: widget.controller,
      focusNode: _effectiveNode,
      decoration: widget.decoration,
      keyboardType: widget.keyboardType,
      textInputAction: widget.textInputAction,
      obscureText: widget.obscureText,
      autofocus: widget.autofocus,
      onSubmitted: widget.onSubmitted,
      onChanged: widget.onChanged,
    );
  }
}

/// Full-featured on-screen TV keyboard dialog navigated with D-pad remote.
/// Provides quick IP/protocol chips, full QWERTY keyboard, symbols, and physical keyboard passthrough.
class TvKeyboardDialog extends ConsumerStatefulWidget {
  const TvKeyboardDialog({
    super.key,
    required this.title,
    this.initialValue = '',
    this.hintText = '',
    this.isPassword = false,
    this.isUrl = false,
  });

  final String title;
  final String initialValue;
  final String hintText;
  final bool isPassword;
  final bool isUrl;

  static Future<String?> show(
    BuildContext context, {
    required String title,
    String initialValue = '',
    String hintText = '',
    bool isPassword = false,
    bool isUrl = false,
  }) {
    return showDialog<String>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => TvKeyboardDialog(
        title: title,
        initialValue: initialValue,
        hintText: hintText,
        isPassword: isPassword,
        isUrl: isUrl,
      ),
    );
  }

  @override
  ConsumerState<TvKeyboardDialog> createState() => _TvKeyboardDialogState();
}

class _TvKeyboardDialogState extends ConsumerState<TvKeyboardDialog> {
  late String _text;
  bool _caps = false;
  bool _symbols = false;

  @override
  void initState() {
    super.initState();
    _text = widget.initialValue;
  }

  void _append(String s) {
    setState(() => _text += s);
  }

  void _backspace() {
    if (_text.isNotEmpty) {
      setState(() => _text = _text.substring(0, _text.length - 1));
    }
  }

  void _clear() {
    setState(() => _text = '');
  }

  void _submit() {
    Navigator.of(context).pop(_text);
  }

  Widget _buildKey(String label, {VoidCallback? onTap, int flex = 1, bool isAction = false, bool autofocus = false}) {
    return Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.all(2.5),
        child: Focus(
          autofocus: autofocus,
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent &&
                (event.logicalKey == LogicalKeyboardKey.select ||
                    event.logicalKey == LogicalKeyboardKey.enter ||
                    event.logicalKey == LogicalKeyboardKey.numpadEnter)) {
              (onTap ?? () => _append(label))();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Builder(
            builder: (ctx) {
              final focused = Focus.of(ctx).hasFocus;
              return InkWell(
                onTap: onTap ?? () => _append(label),
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: focused
                        ? Theme.of(context).colorScheme.primary
                        : (isAction ? Colors.white.withValues(alpha: 0.12) : const Color(0xFF22222E)),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: focused ? Colors.white : Colors.white12,
                      width: focused ? 2 : 1,
                    ),
                    boxShadow: focused
                        ? [
                            BoxShadow(
                              color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.5),
                              blurRadius: 8,
                              spreadRadius: 1,
                            )
                          ]
                        : null,
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: focused || isAction ? FontWeight.bold : FontWeight.w500,
                      color: focused ? Colors.white : (isAction ? Colors.amberAccent : Colors.white),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lettersRow1 = _caps ? ['Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P'] : ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'];
    final lettersRow2 = _caps ? ['A', 'S', 'D', 'F', 'G', 'H', 'J', 'K', 'L'] : ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l'];
    final lettersRow3 = _caps ? ['Z', 'X', 'C', 'V', 'B', 'N', 'M'] : ['z', 'x', 'c', 'v', 'b', 'n', 'm'];

    final symRow1 = ['!', '@', '#', '\$', '%', '^', '&', '*', '(', ')'];
    final symRow2 = ['~', '`', '+', '=', '{', '}', '[', ']', '|', '\\'];
    final symRow3 = [':', ';', '"', '\'', '<', '>', ',', '?', '/'];

    return KeyboardListener(
      focusNode: FocusNode(),
      autofocus: false,
      onKeyEvent: (event) {
        if (event is KeyDownEvent) {
          if (event.character != null && event.character!.isNotEmpty && event.character!.codeUnitAt(0) >= 32) {
            _append(event.character!);
          } else if (event.logicalKey == LogicalKeyboardKey.backspace) {
            _backspace();
          } else if (event.logicalKey == LogicalKeyboardKey.enter) {
            _submit();
          }
        }
      },
      child: Dialog(
        backgroundColor: const Color(0xFF13131A),
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Title + Controls
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.title,
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.white54),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Display box
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0C0C12),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _text.isEmpty
                                ? (widget.hintText.isNotEmpty ? widget.hintText : tr(ref, 'type_using_remote'))
                                : (widget.isPassword ? '•' * _text.length : _text),
                            style: TextStyle(
                              fontSize: 18,
                              color: _text.isEmpty ? Colors.white38 : Colors.white,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ),
                        if (_text.isNotEmpty)
                          IconButton(
                            icon: const Icon(Icons.backspace, size: 20, color: Colors.white70),
                            tooltip: 'Backspace',
                            onPressed: _backspace,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Quick presets for URL entry
                  if (widget.isUrl) ...[
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _buildChip('https://', () {
                            if (!_text.startsWith('http://') && !_text.startsWith('https://')) {
                              setState(() => _text = 'https://$_text');
                            }
                          }),
                          _buildChip('http://', () {
                            if (!_text.startsWith('http://') && !_text.startsWith('https://')) {
                              setState(() => _text = 'http://$_text');
                            }
                          }),
                          _buildChip('192.168.', () => _append('192.168.')),
                          _buildChip(':8096', () {
                            if (!_text.contains(':8096')) _append(':8096');
                          }),
                          _buildChip('.com', () => _append('.com')),
                          _buildChip('.local', () => _append('.local')),
                          _buildChip(tr(ref, 'clear'), _clear, isDestructive: true),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],

                  // Numbers row
                  Row(
                    children: [
                      for (final num in ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0', '.', ':', '-', '/'])
                        _buildKey(num, autofocus: num == '1' && !widget.isUrl),
                    ],
                  ),

                  // Row 1
                  Row(
                    children: [
                      for (final k in (_symbols ? symRow1 : lettersRow1)) _buildKey(k),
                    ],
                  ),

                  // Row 2
                  Row(
                    children: [
                      for (final k in (_symbols ? symRow2 : lettersRow2)) _buildKey(k),
                      if (!_symbols) _buildKey('@', flex: 1),
                    ],
                  ),

                  // Row 3
                  Row(
                    children: [
                      _buildKey(_caps ? 'CAPS [ON]' : 'caps', onTap: () => setState(() => _caps = !_caps), flex: 2, isAction: true),
                      for (final k in (_symbols ? symRow3 : lettersRow3)) _buildKey(k),
                      _buildKey(_symbols ? 'ABC' : '?123', onTap: () => setState(() => _symbols = !_symbols), flex: 2, isAction: true),
                    ],
                  ),

                  // Row 4 (Space, Actions)
                  Row(
                    children: [
                      _buildKey(tr(ref, 'space'), onTap: () => _append(' '), flex: 4),
                      _buildKey('⌫ ${tr(ref, 'delete')}', onTap: _backspace, flex: 2, isAction: true),
                      _buildKey(tr(ref, 'clear'), onTap: _clear, flex: 2, isAction: true),
                      _buildKey(tr(ref, 'done'), onTap: _submit, flex: 3, isAction: true),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildChip(String label, VoidCallback onTap, {bool isDestructive = false}) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Focus(
        child: Builder(
          builder: (ctx) {
            final f = Focus.of(ctx).hasFocus;
            return ActionChip(
              backgroundColor: f ? Theme.of(context).colorScheme.primary : const Color(0xFF22222E),
              side: BorderSide(color: f ? Colors.white : Colors.white24, width: f ? 2 : 1),
              label: Text(
                label,
                style: TextStyle(
                  color: isDestructive ? Colors.redAccent : Colors.white,
                  fontWeight: f ? FontWeight.bold : FontWeight.normal,
                ),
              ),
              onPressed: onTap,
            );
          },
        ),
      ),
    );
  }
}
