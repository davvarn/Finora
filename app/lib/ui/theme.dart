import 'package:flutter/material.dart';

ThemeData buildTheme(Color accent) {
  const bg = Color(0xFF0B0B0F);
  const surface = Color(0xFF16161D);
  final scheme = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: Brightness.dark,
  ).copyWith(
    primary: accent,
    onPrimary: Colors.white,
    surface: surface,
    surfaceContainerHighest: const Color(0xFF22222B),
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: bg,
  );
  return base.copyWith(
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    textTheme: base.textTheme.apply(bodyColor: Colors.white, displayColor: Colors.white).copyWith(
          titleLarge: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
          headlineMedium: base.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
        ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        padding: WidgetStateProperty.all(const EdgeInsets.symmetric(horizontal: 22, vertical: 14)),
        shape: WidgetStateProperty.resolveWith((states) {
          return RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: states.contains(WidgetState.focused)
                ? const BorderSide(color: Colors.white, width: 2.2)
                : const BorderSide(color: Colors.transparent, width: 2.2),
          );
        }),
        elevation: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.focused) ? 8 : 0;
        }),
        shadowColor: WidgetStateProperty.all(accent.withValues(alpha: 0.75)),
        textStyle: WidgetStateProperty.all(const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        padding: WidgetStateProperty.all(const EdgeInsets.symmetric(horizontal: 18, vertical: 14)),
        foregroundColor: WidgetStateProperty.all(Colors.white),
        shape: WidgetStateProperty.resolveWith((states) {
          return RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: states.contains(WidgetState.focused)
                ? const BorderSide(color: Colors.white, width: 2.0)
                : const BorderSide(color: Colors.white24, width: 2.0),
          );
        }),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.focused)) {
            return accent.withValues(alpha: 0.32);
          }
          return Colors.white.withValues(alpha: 0.04);
        }),
        elevation: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.focused) ? 6 : 0;
        }),
        shadowColor: WidgetStateProperty.all(accent.withValues(alpha: 0.65)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        padding: WidgetStateProperty.all(const EdgeInsets.symmetric(horizontal: 16, vertical: 12)),
        foregroundColor: WidgetStateProperty.all(Colors.white),
        shape: WidgetStateProperty.resolveWith((states) {
          return RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: states.contains(WidgetState.focused)
                ? const BorderSide(color: Colors.white, width: 2.0)
                : const BorderSide(color: Colors.transparent, width: 2.0),
          );
        }),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.focused)) {
            return accent.withValues(alpha: 0.28);
          }
          return Colors.transparent;
        }),
        elevation: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.focused) ? 4 : 0;
        }),
        shadowColor: WidgetStateProperty.all(accent.withValues(alpha: 0.6)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: const Color(0xFF12131C),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
      ),
    ),
    cardTheme: CardThemeData(
      color: const Color(0xFF14151E),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.focused)) {
            return CircleBorder(
              side: BorderSide(color: accent, width: 2.5),
            );
          }
          return const CircleBorder(
            side: BorderSide(color: Colors.transparent, width: 2.5),
          );
        }),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.focused)) {
            return accent.withValues(alpha: 0.45);
          }
          return null;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.focused)) {
            return Colors.white;
          }
          return Colors.white70;
        }),
        elevation: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.focused) ? 4 : 0;
        }),
        shadowColor: WidgetStateProperty.all(accent.withValues(alpha: 0.8)),
      ),
    ),
    listTileTheme: ListTileThemeData(
      textColor: Colors.white,
      iconColor: Colors.white70,
      selectedTileColor: accent.withValues(alpha: 0.25),
      selectedColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStateProperty.resolveWith((states) {
          return RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: states.contains(WidgetState.focused)
                ? BorderSide(color: accent, width: 2.5)
                : const BorderSide(color: Colors.white24, width: 1),
          );
        }),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return accent.withValues(alpha: 0.3);
          }
          return Colors.transparent;
        }),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return Colors.white;
        }
        return Colors.white54;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return accent;
        }
        return Colors.white24;
      }),
      trackOutlineColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.focused)) {
          return accent;
        }
        return Colors.transparent;
      }),
      trackOutlineWidth: WidgetStateProperty.resolveWith((states) {
        return states.contains(WidgetState.focused) ? 2.5 : 1.0;
      }),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0xFF1E1E26),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: accent, width: 2.5),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Color(0xFF16161D),
      showDragHandle: true,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: const Color(0xFF1E1E26),
      contentTextStyle: const TextStyle(
        color: Colors.white,
        fontSize: 14.5,
        fontWeight: FontWeight.w600,
      ),
      actionTextColor: accent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0x33FFFFFF), width: 1.2),
      ),
      behavior: SnackBarBehavior.floating,
      elevation: 8,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: bg.withValues(alpha: 0.95),
      indicatorColor: accent.withValues(alpha: 0.25),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: bg,
      indicatorColor: accent.withValues(alpha: 0.25),
    ),
    focusColor: accent.withValues(alpha: 0.40),
  );
}

/// TV-friendly high-contrast button style for primary white hero/action buttons.
/// When unfocused: Crisp white background with black text.
/// When focused: 3.5px solid vibrant accent border with elevated glowing shadow.
ButtonStyle tvWhiteButtonStyle(Color accent) => ButtonStyle(
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.focused)) {
          return Colors.white;
        }
        return Colors.white.withValues(alpha: 0.95);
      }),
      foregroundColor: WidgetStateProperty.all(Colors.black),
      padding: WidgetStateProperty.all(const EdgeInsets.symmetric(horizontal: 22, vertical: 14)),
      shape: WidgetStateProperty.resolveWith((states) {
        return RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: states.contains(WidgetState.focused)
              ? BorderSide(color: accent, width: 3.5)
              : const BorderSide(color: Colors.transparent, width: 3.5),
        );
      }),
      elevation: WidgetStateProperty.resolveWith((states) {
        return states.contains(WidgetState.focused) ? 10 : 0;
      }),
      shadowColor: WidgetStateProperty.all(accent.withValues(alpha: 0.9)),
    );
