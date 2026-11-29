import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/session.dart';
import 'images.dart';

/// Prompts the user to enter the 4-digit PIN for a profile.
/// Returns true if correct PIN entered, false if cancelled or dismissed.
Future<bool> promptProfilePin(
  BuildContext context, {
  required SavedProfile profile,
  required WidgetRef ref,
}) async {
  if (!profile.hasPin) return true;

  final res = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _ProfilePinVerifyDialog(profile: profile),
  );

  return res == true;
}

/// Opens dialog to set, change, or remove a 4-digit PIN for a profile.
Future<void> manageProfilePinDialog(
  BuildContext context, {
  required SavedProfile profile,
  required WidgetRef ref,
}) async {
  final hasExisting = profile.hasPin;

  if (hasExisting) {
    // 1. First verify current PIN
    final verified = await promptProfilePin(context, profile: profile, ref: ref);
    if (!verified || !context.mounted) return;

    // 2. Show Action sheet: Change PIN or Remove PIN
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF16161D),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.pin_outlined, color: Colors.white),
                title: Text(tr(ref, 'change_pin'), style: const TextStyle(color: Colors.white)),
                subtitle: Text(tr(ref, 'enter_new_pin')),
                onTap: () => Navigator.pop(ctx, 'change'),
              ),
              ListTile(
                leading: const Icon(Icons.lock_open, color: Colors.redAccent),
                title: Text(tr(ref, 'remove_pin'), style: const TextStyle(color: Colors.redAccent)),
                subtitle: Text(tr(ref, 'pin_unlocked')),
                onTap: () => Navigator.pop(ctx, 'remove'),
              ),
            ],
          ),
        ),
      ),
    );

    if (!context.mounted) return;

    if (action == 'remove') {
      ref.read(sessionProvider.notifier).setProfilePin(profile.id, null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(ref, 'pin_removed'))),
      );
      return;
    } else if (action != 'change') {
      return;
    }
  }

  // Set / Change Flow
  final newPin = await showDialog<String>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _ProfilePinSetupDialog(
      profile: profile,
      isConfirmation: false,
    ),
  );

  if (newPin == null || newPin.length != 4 || !context.mounted) return;

  // Confirm Flow
  final confirmPin = await showDialog<String>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _ProfilePinSetupDialog(
      profile: profile,
      isConfirmation: true,
      expectedPin: newPin,
    ),
  );

  if (confirmPin == newPin && context.mounted) {
    ref.read(sessionProvider.notifier).setProfilePin(profile.id, newPin);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr(ref, 'pin_saved'))),
    );
  }
}

class _ProfilePinVerifyDialog extends ConsumerStatefulWidget {
  const _ProfilePinVerifyDialog({required this.profile});
  final SavedProfile profile;

  @override
  ConsumerState<_ProfilePinVerifyDialog> createState() => _ProfilePinVerifyDialogState();
}

class _ProfilePinVerifyDialogState extends ConsumerState<_ProfilePinVerifyDialog>
    with SingleTickerProviderStateMixin {
  String _entered = '';
  bool _hasError = false;
  late final AnimationController _shakeCtrl;
  late final Animation<double> _shakeAnim;

  @override
  void initState() {
    super.initState();
    _shakeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    );
    _shakeAnim = Tween<double>(begin: 0, end: 12)
        .chain(CurveTween(curve: Curves.elasticIn))
        .animate(_shakeCtrl);
  }

  @override
  void dispose() {
    _shakeCtrl.dispose();
    super.dispose();
  }

  void _onDigit(String d) {
    if (_entered.length >= 4) return;
    setState(() {
      _hasError = false;
      _entered += d;
    });

    if (_entered.length == 4) {
      _verify();
    }
  }

  void _onBackspace() {
    if (_entered.isNotEmpty) {
      setState(() {
        _hasError = false;
        _entered = _entered.substring(0, _entered.length - 1);
      });
    }
  }

  void _onClear() {
    setState(() {
      _hasError = false;
      _entered = '';
    });
  }

  Future<void> _verify() async {
    if (_entered == widget.profile.pin) {
      Navigator.of(context).pop(true);
    } else {
      setState(() => _hasError = true);
      _shakeCtrl.forward(from: 0);
      await Future.delayed(const Duration(milliseconds: 550));
      if (mounted) {
        setState(() {
          _entered = '';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final client = ref.read(clientProvider);
    final accent = Theme.of(context).colorScheme.primary;
    final imgUrl = (client != null && widget.profile.primaryImageTag != null)
        ? client.userImageUrl(widget.profile.id, widget.profile.primaryImageTag)
        : null;

    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent) {
          final k = event.logicalKey;
          if (k == LogicalKeyboardKey.digit0 || k == LogicalKeyboardKey.numpad0) {
            _onDigit('0');
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.digit1 || k == LogicalKeyboardKey.numpad1) {
            _onDigit('1');
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.digit2 || k == LogicalKeyboardKey.numpad2) {
            _onDigit('2');
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.digit3 || k == LogicalKeyboardKey.numpad3) {
            _onDigit('3');
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.digit4 || k == LogicalKeyboardKey.numpad4) {
            _onDigit('4');
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.digit5 || k == LogicalKeyboardKey.numpad5) {
            _onDigit('5');
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.digit6 || k == LogicalKeyboardKey.numpad6) {
            _onDigit('6');
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.digit7 || k == LogicalKeyboardKey.numpad7) {
            _onDigit('7');
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.digit8 || k == LogicalKeyboardKey.numpad8) {
            _onDigit('8');
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.digit9 || k == LogicalKeyboardKey.numpad9) {
            _onDigit('9');
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.backspace || k == LogicalKeyboardKey.delete) {
            _onBackspace();
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.goBack) {
            Navigator.of(context).pop(false);
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: Center(
        child: Material(
          color: Colors.transparent,
          child: Container(
            width: 360,
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 20),
            decoration: BoxDecoration(
              color: const Color(0xFF14151F),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.white.withValues(alpha: 0.12), width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.7),
                  blurRadius: 32,
                  spreadRadius: 8,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Top close button
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const SizedBox(width: 36),
                    // Profile avatar with lock badge
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(32),
                          child: Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [accent.withValues(alpha: 0.8), const Color(0xFF1E1E26)],
                              ),
                            ),
                            child: imgUrl != null
                                ? NetImage(imgUrl, fit: BoxFit.cover)
                                : Center(
                                    child: Text(
                                      widget.profile.name.isNotEmpty
                                          ? widget.profile.name[0].toUpperCase()
                                          : '?',
                                      style: const TextStyle(
                                          fontSize: 28, fontWeight: FontWeight.bold, color: Colors.white),
                                    ),
                                  ),
                          ),
                        ),
                        Positioned(
                          bottom: -2,
                          right: -2,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: const BoxDecoration(
                              color: Color(0xFF14151F),
                              shape: BoxShape.circle,
                            ),
                            child: Container(
                              padding: const EdgeInsets.all(3),
                              decoration: const BoxDecoration(
                                color: Colors.amber,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.lock, size: 12, color: Colors.black),
                            ),
                          ),
                        ),
                      ],
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white54, size: 20),
                      onPressed: () => Navigator.of(context).pop(false),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Name & Prompt
                Text(
                  widget.profile.name,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  tr(ref, 'enter_pin'),
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.white.withValues(alpha: 0.7),
                  ),
                ),
                const SizedBox(height: 18),

                // 4 Digit Boxes
                AnimatedBuilder(
                  animation: _shakeAnim,
                  builder: (context, child) {
                    final offset = _hasError ? math.sin(_shakeCtrl.value * math.pi * 6) * 8 : 0.0;
                    return Transform.translate(
                      offset: Offset(offset, 0),
                      child: child,
                    );
                  },
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(4, (i) {
                      final isFilled = i < _entered.length;
                      final isActive = i == _entered.length && !_hasError;
                      return Container(
                        margin: const EdgeInsets.symmetric(horizontal: 7),
                        width: 46,
                        height: 52,
                        decoration: BoxDecoration(
                          color: const Color(0xFF0A0B10),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: _hasError
                                ? Colors.redAccent
                                : isActive
                                    ? accent
                                    : (isFilled ? Colors.white70 : Colors.white24),
                            width: isActive ? 2.0 : 1.5,
                          ),
                          boxShadow: isActive
                              ? [
                                  BoxShadow(
                                    color: accent.withValues(alpha: 0.4),
                                    blurRadius: 10,
                                    spreadRadius: 1,
                                  ),
                                ]
                              : const [],
                        ),
                        child: Center(
                          child: isFilled
                              ? Container(
                                  width: 14,
                                  height: 14,
                                  decoration: BoxDecoration(
                                    color: _hasError ? Colors.redAccent : Colors.white,
                                    shape: BoxShape.circle,
                                  ),
                                )
                              : null,
                        ),
                      );
                    }),
                  ),
                ),

                // Error text
                SizedBox(
                  height: 24,
                  child: _hasError
                      ? Center(
                          child: Text(
                            tr(ref, 'incorrect_pin'),
                            style: const TextStyle(
                              color: Colors.redAccent,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        )
                      : null,
                ),
                const SizedBox(height: 10),

                // Numeric On-Screen Keypad
                _TvNumpad(
                  onDigit: _onDigit,
                  onBackspace: _onBackspace,
                  onClear: _onClear,
                  accent: accent,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfilePinSetupDialog extends ConsumerStatefulWidget {
  const _ProfilePinSetupDialog({
    required this.profile,
    required this.isConfirmation,
    this.expectedPin,
  });

  final SavedProfile profile;
  final bool isConfirmation;
  final String? expectedPin;

  @override
  ConsumerState<_ProfilePinSetupDialog> createState() => _ProfilePinSetupDialogState();
}

class _ProfilePinSetupDialogState extends ConsumerState<_ProfilePinSetupDialog>
    with SingleTickerProviderStateMixin {
  String _entered = '';
  bool _hasError = false;
  late final AnimationController _shakeCtrl;
  late final Animation<double> _shakeAnim;

  @override
  void initState() {
    super.initState();
    _shakeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    );
    _shakeAnim = Tween<double>(begin: 0, end: 12)
        .chain(CurveTween(curve: Curves.elasticIn))
        .animate(_shakeCtrl);
  }

  @override
  void dispose() {
    _shakeCtrl.dispose();
    super.dispose();
  }

  void _onDigit(String d) {
    if (_entered.length >= 4) return;
    setState(() {
      _hasError = false;
      _entered += d;
    });

    if (_entered.length == 4) {
      if (widget.isConfirmation) {
        if (_entered == widget.expectedPin) {
          Navigator.of(context).pop(_entered);
        } else {
          setState(() => _hasError = true);
          _shakeCtrl.forward(from: 0);
          Future.delayed(const Duration(milliseconds: 600), () {
            if (mounted) setState(() => _entered = '');
          });
        }
      } else {
        Navigator.of(context).pop(_entered);
      }
    }
  }

  void _onBackspace() {
    if (_entered.isNotEmpty) {
      setState(() {
        _hasError = false;
        _entered = _entered.substring(0, _entered.length - 1);
      });
    }
  }

  void _onClear() {
    setState(() {
      _hasError = false;
      _entered = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;

    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent) {
          final k = event.logicalKey;
          if (k == LogicalKeyboardKey.digit0 || k == LogicalKeyboardKey.numpad0) {
            _onDigit('0');
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.digit1 || k == LogicalKeyboardKey.numpad1) {
            _onDigit('1');
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.digit2 || k == LogicalKeyboardKey.numpad2) {
            _onDigit('2');
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.digit3 || k == LogicalKeyboardKey.numpad3) {
            _onDigit('3');
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.digit4 || k == LogicalKeyboardKey.numpad4) {
            _onDigit('4');
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.digit5 || k == LogicalKeyboardKey.numpad5) {
            _onDigit('5');
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.digit6 || k == LogicalKeyboardKey.numpad6) {
            _onDigit('6');
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.digit7 || k == LogicalKeyboardKey.numpad7) {
            _onDigit('7');
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.digit8 || k == LogicalKeyboardKey.numpad8) {
            _onDigit('8');
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.digit9 || k == LogicalKeyboardKey.numpad9) {
            _onDigit('9');
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.backspace || k == LogicalKeyboardKey.delete) {
            _onBackspace();
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.goBack) {
            Navigator.of(context).pop(null);
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: Center(
        child: Material(
          color: Colors.transparent,
          child: Container(
            width: 360,
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 20),
            decoration: BoxDecoration(
              color: const Color(0xFF14151F),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.white.withValues(alpha: 0.12), width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.7),
                  blurRadius: 32,
                  spreadRadius: 8,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Icon(Icons.shield_outlined, color: Colors.amber, size: 28),
                    Text(
                      widget.isConfirmation
                          ? tr(ref, 'confirm_new_pin')
                          : tr(ref, 'enter_new_pin'),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white54, size: 20),
                      onPressed: () => Navigator.of(context).pop(null),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  widget.isConfirmation
                      ? tr(ref, 'enter_pin')
                      : '${widget.profile.name} · ${tr(ref, 'profile_pin_desc')}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.white.withValues(alpha: 0.6),
                  ),
                ),
                const SizedBox(height: 18),

                // 4 Digit Boxes
                AnimatedBuilder(
                  animation: _shakeAnim,
                  builder: (context, child) {
                    final offset = _hasError ? math.sin(_shakeCtrl.value * math.pi * 6) * 8 : 0.0;
                    return Transform.translate(
                      offset: Offset(offset, 0),
                      child: child,
                    );
                  },
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(4, (i) {
                      final isFilled = i < _entered.length;
                      final isActive = i == _entered.length && !_hasError;
                      return Container(
                        margin: const EdgeInsets.symmetric(horizontal: 7),
                        width: 46,
                        height: 52,
                        decoration: BoxDecoration(
                          color: const Color(0xFF0A0B10),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: _hasError
                                ? Colors.redAccent
                                : isActive
                                    ? accent
                                    : (isFilled ? Colors.white70 : Colors.white24),
                            width: isActive ? 2.0 : 1.5,
                          ),
                          boxShadow: isActive
                              ? [
                                  BoxShadow(
                                    color: accent.withValues(alpha: 0.4),
                                    blurRadius: 10,
                                    spreadRadius: 1,
                                  ),
                                ]
                              : const [],
                        ),
                        child: Center(
                          child: isFilled
                              ? Container(
                                  width: 14,
                                  height: 14,
                                  decoration: BoxDecoration(
                                    color: _hasError ? Colors.redAccent : Colors.white,
                                    shape: BoxShape.circle,
                                  ),
                                )
                              : null,
                        ),
                      );
                    }),
                  ),
                ),

                // Error text
                SizedBox(
                  height: 24,
                  child: _hasError
                      ? Center(
                          child: Text(
                            tr(ref, 'pins_dont_match'),
                            style: const TextStyle(
                              color: Colors.redAccent,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        )
                      : null,
                ),
                const SizedBox(height: 10),

                // Numeric Keypad
                _TvNumpad(
                  onDigit: _onDigit,
                  onBackspace: _onBackspace,
                  onClear: _onClear,
                  accent: accent,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TvNumpad extends StatelessWidget {
  const _TvNumpad({
    required this.onDigit,
    required this.onBackspace,
    required this.onClear,
    required this.accent,
  });

  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback onClear;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildRow(['1', '2', '3']),
        const SizedBox(height: 10),
        _buildRow(['4', '5', '6']),
        const SizedBox(height: 10),
        _buildRow(['7', '8', '9']),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _TvKeyButton(
              label: 'C',
              isAction: true,
              onPressed: onClear,
              accent: accent,
            ),
            const SizedBox(width: 12),
            _TvKeyButton(
              label: '0',
              onPressed: () => onDigit('0'),
              accent: accent,
            ),
            const SizedBox(width: 12),
            _TvKeyButton(
              icon: Icons.backspace_outlined,
              isAction: true,
              onPressed: onBackspace,
              accent: accent,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildRow(List<String> digits) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: digits
          .map((d) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: _TvKeyButton(
                  label: d,
                  onPressed: () => onDigit(d),
                  accent: accent,
                ),
              ))
          .toList(),
    );
  }
}

class _TvKeyButton extends StatefulWidget {
  const _TvKeyButton({
    this.label,
    this.icon,
    this.isAction = false,
    required this.onPressed,
    required this.accent,
  });

  final String? label;
  final IconData? icon;
  final bool isAction;
  final VoidCallback onPressed;
  final Color accent;

  @override
  State<_TvKeyButton> createState() => _TvKeyButtonState();
}

class _TvKeyButtonState extends State<_TvKeyButton> {
  bool _isFocused = false;

  @override
  Widget build(BuildContext context) {
    final bg = _isFocused
        ? (widget.isAction ? Colors.white24 : widget.accent)
        : const Color(0xFF1E202C);

    return Focus(
      onFocusChange: (f) => setState(() => _isFocused = f),
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent) {
          final k = event.logicalKey;
          if (k == LogicalKeyboardKey.select ||
              k == LogicalKeyboardKey.enter ||
              k == LogicalKeyboardKey.space ||
              k == LogicalKeyboardKey.gameButtonA) {
            widget.onPressed();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onPressed,
        child: AnimatedScale(
          scale: _isFocused ? 1.15 : 1.0,
          duration: const Duration(milliseconds: 140),
          child: Container(
            width: 72,
            height: 48,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _isFocused ? Colors.white : Colors.white12,
                width: _isFocused ? 2 : 1,
              ),
              boxShadow: _isFocused
                  ? [
                      BoxShadow(
                        color: widget.accent.withValues(alpha: 0.5),
                        blurRadius: 14,
                        spreadRadius: 2,
                      ),
                    ]
                  : const [],
            ),
            child: Center(
              child: widget.icon != null
                  ? Icon(widget.icon, size: 20, color: Colors.white)
                  : Text(
                      widget.label ?? '',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: _isFocused ? Colors.white : Colors.white.withValues(alpha: 0.9),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
