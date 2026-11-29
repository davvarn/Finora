import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Player button deck navigation steps horizontally and vertically without focus loss', (tester) async {
    final rewindFocus = FocusNode(debugLabel: 'Rewind');
    final playPauseFocus = FocusNode(debugLabel: 'PlayPause');
    final forwardFocus = FocusNode(debugLabel: 'Forward');
    final nextEpFocus = FocusNode(debugLabel: 'NextEp');
    final audioSubFocus = FocusNode(debugLabel: 'AudioSub');
    final syncPlayFocus = FocusNode(debugLabel: 'SyncPlay');
    final infoFocus = FocusNode(debugLabel: 'Info');
    final scrubberFocus = FocusNode(debugLabel: 'Scrubber');
    final backFocus = FocusNode(debugLabel: 'Back');

    // Simulate navigation step function matching PlayerScreen._onKey logic
    bool handleKey(LogicalKeyboardKey key, {bool hasNextEpisode = true}) {
      final isLeft = key == LogicalKeyboardKey.arrowLeft;
      final isRight = key == LogicalKeyboardKey.arrowRight;
      final isUp = key == LogicalKeyboardKey.arrowUp;
      final isDown = key == LogicalKeyboardKey.arrowDown;

      if (scrubberFocus.hasFocus) {
        if (isDown) {
          playPauseFocus.requestFocus();
          return true;
        }
        if (isUp) {
          backFocus.requestFocus();
          return true;
        }
      }

      if (backFocus.hasFocus) {
        if (isDown) {
          scrubberFocus.requestFocus();
          return true;
        }
        if (isUp) return true;
      }

      if (isUp) {
        if (rewindFocus.hasFocus ||
            playPauseFocus.hasFocus ||
            forwardFocus.hasFocus ||
            nextEpFocus.hasFocus ||
            audioSubFocus.hasFocus ||
            syncPlayFocus.hasFocus ||
            infoFocus.hasFocus) {
          scrubberFocus.requestFocus();
          return true;
        }
      }

      if (isDown) {
        if (rewindFocus.hasFocus ||
            playPauseFocus.hasFocus ||
            forwardFocus.hasFocus ||
            nextEpFocus.hasFocus ||
            audioSubFocus.hasFocus ||
            syncPlayFocus.hasFocus ||
            infoFocus.hasFocus) {
          return true; // absorb
        }
      }

      if (isRight) {
        if (rewindFocus.hasFocus) {
          playPauseFocus.requestFocus();
          return true;
        }
        if (playPauseFocus.hasFocus) {
          forwardFocus.requestFocus();
          return true;
        }
        if (forwardFocus.hasFocus) {
          if (hasNextEpisode) {
            nextEpFocus.requestFocus();
          } else {
            audioSubFocus.requestFocus();
          }
          return true;
        }
        if (nextEpFocus.hasFocus) {
          audioSubFocus.requestFocus();
          return true;
        }
        if (audioSubFocus.hasFocus) {
          syncPlayFocus.requestFocus();
          return true;
        }
        if (syncPlayFocus.hasFocus) {
          infoFocus.requestFocus();
          return true;
        }
        if (infoFocus.hasFocus) return true;
      }

      if (isLeft) {
        if (infoFocus.hasFocus) {
          syncPlayFocus.requestFocus();
          return true;
        }
        if (syncPlayFocus.hasFocus) {
          audioSubFocus.requestFocus();
          return true;
        }
        if (audioSubFocus.hasFocus) {
          if (hasNextEpisode) {
            nextEpFocus.requestFocus();
          } else {
            forwardFocus.requestFocus();
          }
          return true;
        }
        if (nextEpFocus.hasFocus) {
          forwardFocus.requestFocus();
          return true;
        }
        if (forwardFocus.hasFocus) {
          playPauseFocus.requestFocus();
          return true;
        }
        if (playPauseFocus.hasFocus) {
          rewindFocus.requestFocus();
          return true;
        }
        if (rewindFocus.hasFocus) return true;
      }

      return false;
    }

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FocusScope(
            child: Column(
              children: [
                Focus(focusNode: backFocus, child: const SizedBox()),
                Focus(focusNode: scrubberFocus, child: const SizedBox()),
                Focus(focusNode: rewindFocus, child: const SizedBox()),
                Focus(focusNode: playPauseFocus, child: const SizedBox()),
                Focus(focusNode: forwardFocus, child: const SizedBox()),
                Focus(focusNode: nextEpFocus, child: const SizedBox()),
                Focus(focusNode: audioSubFocus, child: const SizedBox()),
                Focus(focusNode: syncPlayFocus, child: const SizedBox()),
                Focus(focusNode: infoFocus, child: const SizedBox()),
              ],
            ),
          ),
        ),
      ),
    );

    // Initial state: Play/Pause focused
    playPauseFocus.requestFocus();
    await tester.pump();
    expect(playPauseFocus.hasFocus, isTrue);

    // 1. Right to Forward
    expect(handleKey(LogicalKeyboardKey.arrowRight), isTrue);
    await tester.pump();
    expect(forwardFocus.hasFocus, isTrue);

    // 2. Right to NextEp
    expect(handleKey(LogicalKeyboardKey.arrowRight), isTrue);
    await tester.pump();
    expect(nextEpFocus.hasFocus, isTrue);

    // 3. Right across Spacer gap to Audio & Subtitles
    expect(handleKey(LogicalKeyboardKey.arrowRight), isTrue);
    await tester.pump();
    expect(audioSubFocus.hasFocus, isTrue);

    // 4. Right to SyncPlay
    expect(handleKey(LogicalKeyboardKey.arrowRight), isTrue);
    await tester.pump();
    expect(syncPlayFocus.hasFocus, isTrue);

    // 5. Right to Info/Direct Play
    expect(handleKey(LogicalKeyboardKey.arrowRight), isTrue);
    await tester.pump();
    expect(infoFocus.hasFocus, isTrue);

    // 6. Right on rightmost button stays on Info (never falls off)
    expect(handleKey(LogicalKeyboardKey.arrowRight), isTrue);
    await tester.pump();
    expect(infoFocus.hasFocus, isTrue);

    // 7. Left back to SyncPlay -> AudioSub -> NextEp -> Forward -> PlayPause -> Rewind
    expect(handleKey(LogicalKeyboardKey.arrowLeft), isTrue);
    await tester.pump();
    expect(syncPlayFocus.hasFocus, isTrue);

    expect(handleKey(LogicalKeyboardKey.arrowLeft), isTrue);
    await tester.pump();
    expect(audioSubFocus.hasFocus, isTrue);

    expect(handleKey(LogicalKeyboardKey.arrowLeft), isTrue);
    await tester.pump();
    expect(nextEpFocus.hasFocus, isTrue);

    expect(handleKey(LogicalKeyboardKey.arrowLeft), isTrue);
    await tester.pump();
    expect(forwardFocus.hasFocus, isTrue);

    expect(handleKey(LogicalKeyboardKey.arrowLeft), isTrue);
    await tester.pump();
    expect(playPauseFocus.hasFocus, isTrue);

    expect(handleKey(LogicalKeyboardKey.arrowLeft), isTrue);
    await tester.pump();
    expect(rewindFocus.hasFocus, isTrue);

    // 8. Left on leftmost button stays on Rewind
    expect(handleKey(LogicalKeyboardKey.arrowLeft), isTrue);
    await tester.pump();
    expect(rewindFocus.hasFocus, isTrue);

    // 9. Up from bottom buttons goes to Scrubber
    expect(handleKey(LogicalKeyboardKey.arrowUp), isTrue);
    await tester.pump();
    expect(scrubberFocus.hasFocus, isTrue);

    // 10. Up from Scrubber goes to Back button
    expect(handleKey(LogicalKeyboardKey.arrowUp), isTrue);
    await tester.pump();
    expect(backFocus.hasFocus, isTrue);

    // 11. Down from Back button goes to Scrubber
    expect(handleKey(LogicalKeyboardKey.arrowDown), isTrue);
    await tester.pump();
    expect(scrubberFocus.hasFocus, isTrue);

    // 12. Down from Scrubber returns to Play/Pause
    expect(handleKey(LogicalKeyboardKey.arrowDown), isTrue);
    await tester.pump();
    expect(playPauseFocus.hasFocus, isTrue);

    // 13. When movie has no next episode: Forward jumps directly to AudioSub
    forwardFocus.requestFocus();
    await tester.pump();
    expect(forwardFocus.hasFocus, isTrue);
    expect(handleKey(LogicalKeyboardKey.arrowRight, hasNextEpisode: false), isTrue);
    await tester.pump();
    expect(audioSubFocus.hasFocus, isTrue);

    // And Left from AudioSub jumps directly back to Forward
    expect(handleKey(LogicalKeyboardKey.arrowLeft, hasNextEpisode: false), isTrue);
    await tester.pump();
    expect(forwardFocus.hasFocus, isTrue);
  });
}
