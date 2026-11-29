import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/localization.dart';
import '../../core/session.dart';
import '../widgets/finora_logo.dart';

/// TV-first First-Time Setup & Onboarding Wizard.
/// Shown ONLY on fresh installs before server setup.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final PageController _pageController = PageController();
  int _currentStep = 0;

  static const List<({String name, Color color, String hex})> _presetColors = [
    (name: 'Sunny Gold', color: Color(0xFFFFD600), hex: '#FFD600'),
    (name: 'Crimson Red', color: Color(0xFFE50914), hex: '#E50914'),
    (name: 'Neon Cyan', color: Color(0xFF00E5FF), hex: '#00E5FF'),
    (name: 'Emerald Green', color: Color(0xFF00E676), hex: '#00E676'),
    (name: 'Sunset Orange', color: Color(0xFFFF6D00), hex: '#FF6D00'),
    (name: 'Hot Pink', color: Color(0xFFFF1744), hex: '#FF1744'),
    (name: 'Royal Indigo', color: Color(0xFF651FFF), hex: '#651FFF'),
  ];

  Future<void> _completeOnboarding() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('has_completed_onboarding', true);
    if (!mounted) return;
    // Trigger FinoraApp._resolveHome rebuild cleanly without stacking duplicate routes.
    ref.invalidate(sessionProvider);
  }

  void _nextStep() {
    if (_currentStep < 3) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOutCubic,
      );
    } else {
      _completeOnboarding();
    }
  }

  void _prevStep() {
    if (_currentStep > 0) {
      _pageController.previousPage(
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOutCubic,
      );
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final appName = ref.watch(appDisplayNameProvider);
    final size = MediaQuery.sizeOf(context);
    final isWide = size.width > 600;

    return Scaffold(
      backgroundColor: const Color(0xFF090A0F),
      body: SafeArea(
        child: Column(
          children: [
            // Top Indicator
            Padding(
              padding: EdgeInsets.symmetric(horizontal: isWide ? 40 : 18, vertical: isWide ? 24 : 14),
              child: Row(
                children: [
                  // App icon & title
                  Expanded(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FinoraLogo(
                          size: isWide ? 38 : 32,
                          glowColor: accent.withValues(alpha: 0.45),
                          glowRadius: 14,
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            appName.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: isWide ? 18 : 14,
                              fontWeight: FontWeight.w900,
                              letterSpacing: isWide ? 1.5 : 0.8,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (kDebugMode) ...[
                    TextButton.icon(
                      onPressed: () => ref.read(sessionProvider.notifier).enterDemoMode(),
                      icon: const Icon(Icons.play_circle_outline_rounded, size: 18, color: Colors.amberAccent),
                      label: Text(
                        tr(ref, 'demo_mode_badge'),
                        style: const TextStyle(
                          color: Colors.amberAccent,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.0,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  // Step dots
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: List.generate(4, (i) {
                      final active = i == _currentStep;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: active ? (isWide ? 28 : 20) : 8,
                        height: 7,
                        decoration: BoxDecoration(
                          color: active ? accent : Colors.white24,
                          borderRadius: BorderRadius.circular(4),
                          boxShadow: active
                              ? [BoxShadow(color: accent.withValues(alpha: 0.6), blurRadius: 8)]
                              : null,
                        ),
                      );
                    }),
                  ),
                ],
              ),
            ),

            // Step Content
            Expanded(
              child: PageView(
                controller: _pageController,
                physics: const NeverScrollableScrollPhysics(),
                onPageChanged: (i) => setState(() => _currentStep = i),
                children: [
                  _buildWelcomeStep(context, accent),
                  _buildLanguageStep(context, accent),
                  _buildAccentStep(context, accent),
                  _buildReadyStep(context, accent),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // 1. Welcome Step
  Widget _buildWelcomeStep(BuildContext context, Color accent) {
    final isTv = ref.watch(appEnvProvider).isTv;
    final appName = ref.watch(appDisplayNameProvider);

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FinoraLogo(
                size: 112,
                glowColor: accent.withValues(alpha: 0.35),
                glowRadius: 32,
              ),
              const SizedBox(height: 24),
              Text(
                '${tr(ref, 'onboarding_welcome')} $appName',
                style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, letterSpacing: -0.5),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                isTv ? tr(ref, 'onboarding_tagline') : tr(ref, 'onboarding_tagline_mobile'),
                style: const TextStyle(fontSize: 15, color: Colors.white70),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 36),
              FilledButton.icon(
                autofocus: true,
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _nextStep,
                icon: const Icon(Icons.arrow_forward_rounded, size: 20),
                label: Text(
                  tr(ref, 'onboarding_get_started'),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // 2. Language Step
  Widget _buildLanguageStep(BuildContext context, Color accent) {
    final currentLang = ref.watch(appLocaleProvider);
    final isTv = ref.watch(appEnvProvider).isTv;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                tr(ref, 'onboarding_choose_lang'),
                style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              const Text(
                'Välj vilket språk du vill använda i appen / Select your preferred language',
                style: TextStyle(fontSize: 13, color: Colors.white60),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 32),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Expanded(
                    child: _OnboardingLanguageCard(
                      title: 'Svenska',
                      subtitle: 'Swedish',
                      flag: '🇸🇪',
                      selected: currentLang == 'sv',
                      accent: accent,
                      autofocus: isTv && currentLang == 'sv',
                      onTap: () {
                        ref.read(appLocaleProvider.notifier).setLocale('sv');
                      },
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _OnboardingLanguageCard(
                      title: 'English',
                      subtitle: 'Engelska',
                      flag: '🇺🇸',
                      selected: currentLang == 'en',
                      accent: accent,
                      autofocus: isTv && currentLang == 'en',
                      onTap: () {
                        ref.read(appLocaleProvider.notifier).setLocale('en');
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 36),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton(
                    onPressed: _prevStep,
                    child: Text(tr(ref, 'back')),
                  ),
                  const SizedBox(width: 16),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                    ),
                    onPressed: _nextStep,
                    child: Text(tr(ref, 'onboarding_continue'), style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // 3. Accent Color Step
  Widget _buildAccentStep(BuildContext context, Color accent) {
    final local = ref.watch(localSettingsProvider);

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                tr(ref, 'onboarding_choose_accent'),
                style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              Text(
                tr(ref, 'accent_color_desc'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: Colors.white.withValues(alpha: 0.65)),
              ),
              const SizedBox(height: 30),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                alignment: WrapAlignment.center,
                children: _presetColors.map((c) {
                  final isSelected = (local.accentOverride != null)
                      ? local.accentOverride!.toUpperCase() == c.hex.toUpperCase()
                      : accent.toARGB32() == c.color.toARGB32();
                  return _OnboardingAccentChip(
                    name: c.name,
                    color: c.color,
                    selected: isSelected,
                    onTap: () {
                      ref.read(localSettingsProvider.notifier).update({'accentOverride': c.hex});
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 36),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton(
                    onPressed: _prevStep,
                    child: Text(tr(ref, 'back')),
                  ),
                  const SizedBox(width: 16),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                    ),
                    onPressed: _nextStep,
                    child: Text(tr(ref, 'onboarding_continue'), style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // 4. Ready to Connect Step
  Widget _buildReadyStep(BuildContext context, Color accent) {
    final isTv = ref.watch(appEnvProvider).isTv;
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.tealAccent.withValues(alpha: 0.15),
                  border: Border.all(color: Colors.tealAccent.withValues(alpha: 0.4), width: 2),
                  boxShadow: [
                    BoxShadow(color: Colors.tealAccent.withValues(alpha: 0.4), blurRadius: 28),
                  ],
                ),
                child: const Icon(Icons.check_circle_rounded, size: 60, color: Colors.tealAccent),
              ),
              const SizedBox(height: 24),
              Text(
                tr(ref, 'onboarding_ready_title'),
                style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                tr(ref, 'onboarding_ready_desc'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14, color: Colors.white70),
              ),
              const SizedBox(height: 36),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton(
                    onPressed: _prevStep,
                    child: Text(tr(ref, 'back')),
                  ),
                  const SizedBox(width: 16),
                  FilledButton.icon(
                    autofocus: isTv,
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _completeOnboarding,
                    icon: const Icon(Icons.dns_rounded, size: 20),
                    label: Text(
                      tr(ref, 'onboarding_connect_server'),
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OnboardingLanguageCard extends StatefulWidget {
  const _OnboardingLanguageCard({
    required this.title,
    required this.subtitle,
    required this.flag,
    required this.selected,
    required this.accent,
    required this.onTap,
    this.autofocus = false,
  });

  final String title;
  final String subtitle;
  final String flag;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;
  final bool autofocus;

  @override
  State<_OnboardingLanguageCard> createState() => _OnboardingLanguageCardState();
}

class _OnboardingLanguageCardState extends State<_OnboardingLanguageCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final isKeyboardFocus = _focused &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

    return AnimatedScale(
      scale: isKeyboardFocus ? 1.03 : 1.0,
      duration: const Duration(milliseconds: 150),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          autofocus: widget.autofocus,
          onFocusChange: (f) {
            if (mounted && _focused != f) setState(() => _focused = f);
          },
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(14),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
            decoration: BoxDecoration(
              // ONLY the actually selected language gets the accent background tint!
              color: widget.selected
                  ? widget.accent.withValues(alpha: 0.20)
                  : (isKeyboardFocus
                      ? Colors.white.withValues(alpha: 0.08)
                      : const Color(0xFF14151E)),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isKeyboardFocus
                    ? Colors.white
                    : (widget.selected ? widget.accent : Colors.white12),
                width: isKeyboardFocus ? 2.5 : (widget.selected ? 2.2 : 1.0),
              ),
              boxShadow: widget.selected
                  ? [BoxShadow(color: widget.accent.withValues(alpha: 0.28), blurRadius: 14)]
                  : null,
            ),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Align(
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(widget.flag, style: const TextStyle(fontSize: 38)),
                      const SizedBox(height: 10),
                      Text(
                        widget.title,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: widget.selected ? Colors.white : Colors.white.withValues(alpha: 0.88),
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        widget.subtitle,
                        style: const TextStyle(fontSize: 12, color: Colors.white60),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
                if (widget.selected)
                  Positioned(
                    top: -8,
                    right: -2,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: widget.accent,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.check_rounded, size: 14, color: Colors.black),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OnboardingAccentChip extends StatefulWidget {
  const _OnboardingAccentChip({
    required this.name,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_OnboardingAccentChip> createState() => _OnboardingAccentChipState();
}

class _OnboardingAccentChipState extends State<_OnboardingAccentChip> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final isKeyboardFocus = _focused &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onFocusChange: (f) {
          if (mounted && _focused != f) setState(() => _focused = f);
        },
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: widget.selected
                ? widget.color.withValues(alpha: 0.18)
                : const Color(0xFF14151E),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isKeyboardFocus
                  ? Colors.white
                  : (widget.selected ? widget.color : Colors.white12),
              width: isKeyboardFocus ? 2.5 : (widget.selected ? 2.0 : 1.0),
            ),
            boxShadow: widget.selected
                ? [BoxShadow(color: widget.color.withValues(alpha: 0.35), blurRadius: 12)]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: widget.color,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(color: widget.color.withValues(alpha: 0.6), blurRadius: 8),
                  ],
                ),
                child: widget.selected
                    ? const Icon(Icons.check_rounded, size: 14, color: Colors.black)
                    : null,
              ),
              const SizedBox(width: 10),
              Text(
                widget.name,
                style: TextStyle(
                  fontWeight: widget.selected ? FontWeight.w800 : FontWeight.w600,
                  color: widget.selected ? Colors.white : Colors.white70,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
