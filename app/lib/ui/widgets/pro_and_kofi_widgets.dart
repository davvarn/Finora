import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/localization.dart';
import '../../core/pro_service.dart';
import '../../core/session.dart';
import 'cards.dart';
import 'images.dart';
import 'tv_keyboard.dart';

/// Opens Ko-fi (`https://ko-fi.com/davvarn`) directly in external browser on phone/desktop,
/// or displays a scannable QR code modal on Android TV.
Future<void> openKofiSponsor(BuildContext context, WidgetRef ref) async {
  final isTv = ref.read(appEnvProvider).isTv;
  final uri = Uri.parse(kKofiUrl);

  if (!isTv) {
    try {
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (launched) return;
    } catch (_) {}
  }

  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => _KofiQrDialog(url: kKofiUrl),
  );
}

class _KofiQrDialog extends ConsumerWidget {
  const _KofiQrDialog({required this.url});

  final String url;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final qrImageUrl =
        'https://api.qrserver.com/v1/create-qr-code/?size=280x280&margin=10&data=${Uri.encodeComponent(url)}';

    return AlertDialog(
      backgroundColor: const Color(0xFF151722),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: const Color(0xFFFF5E5B).withValues(alpha: 0.45)),
      ),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFFF5E5B).withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.local_cafe_rounded, color: Color(0xFFFF5E5B), size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              tr(ref, 'kofi_title'),
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              tr(ref, 'kofi_qr_desc'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 13.5),
            ),
            const SizedBox(height: 18),
            Container(
              width: 196,
              height: 196,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
              ),
              child: NetImage(
                qrImageUrl,
                fit: BoxFit.contain,
                fallbackWidget: const Center(
                  child: Icon(Icons.qr_code_2_rounded, size: 96, color: Colors.black87),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.white12),
              ),
              child: const SelectableText(
                'ko-fi.com/davvarn',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                  letterSpacing: 0.4,
                  color: Color(0xFFFF8582),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            try {
              await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
            } catch (_) {}
          },
          child: Text(tr(ref, 'kofi_open_browser')),
        ),
        FilledButton(
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr(ref, 'done')),
        ),
      ],
    );
  }
}

/// Reusable Sponsor on Ko-fi card for Settings.
class KofiSponsorCard extends ConsumerWidget {
  const KofiSponsorCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const kofiCoral = Color(0xFFFF5E5B);

    return FocusableCard(
      borderRadius: 14,
      focusScale: 1.01,
      onTap: () => openKofiSponsor(context, ref),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              kofiCoral.withValues(alpha: 0.16),
              const Color(0xFF191824),
            ],
          ),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: kofiCoral.withValues(alpha: 0.40), width: 1.2),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 520;
            final infoRow = Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: kofiCoral.withValues(alpha: 0.20),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: const Icon(Icons.favorite_rounded, color: kofiCoral, size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(ref, 'kofi_title'),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15.5,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        tr(ref, 'kofi_subtitle'),
                        style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
              ],
            );

            final sponsorBtn = FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: kofiCoral,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () => openKofiSponsor(context, ref),
              icon: const Icon(Icons.local_cafe_rounded, size: 18),
              label: Text(
                tr(ref, 'kofi_btn'),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            );

            if (isWide) {
              return Row(
                children: [
                  Expanded(child: infoRow),
                  const SizedBox(width: 16),
                  sponsorBtn,
                ],
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                infoRow,
                const SizedBox(height: 14),
                sponsorBtn,
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Finora Pro status / upgrade card shown in Settings -> Server & System.
class FinoraProServerSyncCard extends ConsumerWidget {
  const FinoraProServerSyncCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pro = ref.watch(finoraProProvider);
    final isPro = pro.isUnlocked;
    const proGold = Color(0xFFFFC83D);

    if (isPro) {
      final sourceLabel = switch (pro.unlockSource) {
        ProUnlockSource.playStore => 'Google Play',
        ProUnlockSource.licenseKey => tr(ref, 'pro_license_active'),
        ProUnlockSource.debugOverride => 'Debug Mode',
        ProUnlockSource.none => 'Pro',
      };

      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              proGold.withValues(alpha: 0.16),
              Colors.tealAccent.withValues(alpha: 0.08),
            ],
          ),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: proGold.withValues(alpha: 0.45)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: proGold.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.workspace_premium_rounded, color: proGold, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          tr(ref, 'pro_unlocked_title'),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                            color: proGold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: proGold,
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: const Text(
                          'PRO',
                          style: TextStyle(
                            color: Colors.black,
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.7,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${tr(ref, 'pro_unlocked_subtitle')} · $sourceLabel',
                    style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () => FinoraProDialog.show(context),
              child: Text(tr(ref, 'manage')),
            ),
          ],
        ),
      );
    }

    return FocusableCard(
      borderRadius: 14,
      focusScale: 1.01,
      onTap: () => FinoraProDialog.show(context),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              proGold.withValues(alpha: 0.18),
              const Color(0xFF1D1A2E),
              const Color(0xFF14151F),
            ],
          ),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: proGold.withValues(alpha: 0.55), width: 1.4),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: proGold.withValues(alpha: 0.20),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.workspace_premium_rounded, color: proGold, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              tr(ref, 'pro_card_title'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 17,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: proGold,
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              tr(ref, 'pro_one_time_badge'),
                              style: const TextStyle(
                                color: Colors.black,
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        tr(ref, 'pro_card_subtitle'),
                        style: const TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _ProFeatureBullet(text: tr(ref, 'pro_feat_1')),
            const SizedBox(height: 6),
            _ProFeatureBullet(text: tr(ref, 'pro_feat_2')),
            const SizedBox(height: 6),
            _ProFeatureBullet(text: tr(ref, 'pro_feat_3')),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: proGold,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () => FinoraProDialog.show(context),
                  icon: const Icon(Icons.lock_open_rounded, size: 18),
                  label: Text(
                    pro.formattedPrice != null
                        ? '${tr(ref, 'pro_unlock_btn')} · ${pro.formattedPrice}'
                        : tr(ref, 'pro_unlock_btn'),
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
                OutlinedButton(
                  onPressed: () => ref.read(finoraProProvider.notifier).restorePurchases(),
                  child: Text(tr(ref, 'pro_restore_btn')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ProFeatureBullet extends StatelessWidget {
  const _ProFeatureBullet({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 2),
          child: Icon(Icons.check_circle_rounded, size: 16, color: Color(0xFFFFC83D)),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(color: Colors.white, fontSize: 13),
          ),
        ),
      ],
    );
  }
}

/// Full Finora Pro purchase, restore, license-key & debug dialog.
class FinoraProDialog extends ConsumerStatefulWidget {
  const FinoraProDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const FinoraProDialog(),
    );
  }

  @override
  ConsumerState<FinoraProDialog> createState() => _FinoraProDialogState();
}

class _FinoraProDialogState extends ConsumerState<FinoraProDialog> {
  final _licenseCtrl = TextEditingController();
  bool _showLicenseInput = false;
  String? _licenseFeedback;
  bool _licenseSuccess = false;

  @override
  void dispose() {
    _licenseCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitLicense() async {
    final ok = await ref.read(finoraProProvider.notifier).activateLicenseKey(_licenseCtrl.text);
    if (!mounted) return;
    setState(() {
      _licenseSuccess = ok;
      _licenseFeedback = ok ? tr(ref, 'pro_license_valid') : tr(ref, 'pro_license_invalid');
    });
  }

  @override
  Widget build(BuildContext context) {
    final pro = ref.watch(finoraProProvider);
    final notifier = ref.read(finoraProProvider.notifier);
    final isTv = ref.watch(appEnvProvider).isTv;
    const proGold = Color(0xFFFFC83D);

    return AlertDialog(
      backgroundColor: const Color(0xFF151722),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: proGold.withValues(alpha: 0.45), width: 1.3),
      ),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: proGold.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.workspace_premium_rounded, color: proGold, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(ref, 'pro_dialog_title'),
                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 19),
                ),
                Text(
                  tr(ref, 'pro_one_time_subtitle'),
                  style: const TextStyle(color: proGold, fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr(ref, 'pro_dialog_desc'),
                style: const TextStyle(color: Colors.white70, fontSize: 13.5),
              ),
              const SizedBox(height: 14),
              _ProFeatureBullet(text: tr(ref, 'pro_feat_bookcase')),
              const SizedBox(height: 8),
              _ProFeatureBullet(text: tr(ref, 'pro_feat_1')),
              const SizedBox(height: 8),
              _ProFeatureBullet(text: tr(ref, 'pro_feat_2')),
              const SizedBox(height: 8),
              _ProFeatureBullet(text: tr(ref, 'pro_feat_3')),
              const SizedBox(height: 18),

              if (pro.isUnlocked)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.greenAccent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.greenAccent.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.verified_rounded, color: Colors.greenAccent, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          tr(ref, 'pro_unlocked_title'),
                          style: const TextStyle(
                            color: Colors.greenAccent,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else ...[
                FilledButton.icon(
                  autofocus: true,
                  style: FilledButton.styleFrom(
                    backgroundColor: proGold,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: pro.isLoading ? null : () => notifier.buyPro(),
                  icon: pro.isLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                        )
                      : const Icon(Icons.shopping_bag_rounded, size: 20),
                  label: Text(
                    pro.formattedPrice != null
                        ? '${tr(ref, 'pro_buy_btn')} (${pro.formattedPrice})'
                        : tr(ref, 'pro_buy_btn'),
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: pro.isLoading ? null : () => notifier.restorePurchases(),
                        icon: const Icon(Icons.restore_rounded, size: 17),
                        label: Text(
                          tr(ref, 'pro_restore_btn'),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    if (!kIsPlayStoreBuild) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            setState(() => _showLicenseInput = !_showLicenseInput);
                          },
                          icon: const Icon(Icons.vpn_key_rounded, size: 17),
                          label: Text(
                            tr(ref, 'pro_enter_key_btn'),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],

              if (!kIsPlayStoreBuild && _showLicenseInput) ...[
                const SizedBox(height: 14),
                TextField(
                  controller: _licenseCtrl,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    labelText: tr(ref, 'pro_key_label'),
                    hintText: 'FINORA-XXXX-XXXX-XXXX',
                    isDense: true,
                    prefixIcon: const Icon(Icons.key_rounded),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isTv)
                          IconButton(
                            icon: const Icon(Icons.keyboard),
                            onPressed: () async {
                              final typed = await TvKeyboardDialog.show(
                                context,
                                title: tr(ref, 'pro_key_label'),
                                initialValue: _licenseCtrl.text,
                                hintText: 'FINORA-XXXX-XXXX-XXXX',
                              );
                              if (typed != null) {
                                setState(() => _licenseCtrl.text = typed.trim().toUpperCase());
                              }
                            },
                          ),
                        IconButton(
                          icon: const Icon(Icons.check_circle_rounded, color: proGold),
                          onPressed: _submitLicense,
                        ),
                      ],
                    ),
                  ),
                  onSubmitted: (_) => _submitLicense(),
                ),
                if (_licenseFeedback != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _licenseFeedback!,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: _licenseSuccess ? Colors.greenAccent : Colors.redAccent,
                    ),
                  ),
                ],
              ],

              if (pro.errorMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  pro.errorMessage!,
                  style: const TextStyle(color: Colors.orangeAccent, fontSize: 12.5),
                ),
              ],

              if (kDebugMode) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.amberAccent.withValues(alpha: 0.35)),
                  ),
                  child: SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Debug: Simulate Finora Pro',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Colors.amberAccent,
                      ),
                    ),
                    subtitle: const Text(
                      'Debug-only toggle for testing Pro vs Free',
                      style: TextStyle(fontSize: 11, color: Colors.white60),
                    ),
                    value: pro.isUnlocked,
                    onChanged: (v) => notifier.setDebugProOverride(v),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr(ref, 'done')),
        ),
      ],
    );
  }
}
