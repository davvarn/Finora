import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import 'session.dart';

/// Google Play / App Store one-time non-consumable product identifier.
const String kFinoraProProductId = 'finora_pro';

/// True when built with `--dart-define=PLAY_STORE=true` for Google Play release.
const bool kIsPlayStoreBuild = bool.fromEnvironment('PLAY_STORE', defaultValue: false);

/// Developer's Ko-fi sponsorship link.
const String kKofiUrl = 'https://ko-fi.com/davvarn';

enum ProUnlockSource {
  none,
  playStore,
  licenseKey,
  debugOverride,
}

class FinoraProState {
  final bool hasStorePurchase;
  final String? licenseKey;
  final bool? debugOverride; // Only honored in kDebugMode
  final bool storeAvailable;
  final bool isLoading;
  final ProductDetails? productDetails;
  final String? errorMessage;

  const FinoraProState({
    this.hasStorePurchase = false,
    this.licenseKey,
    this.debugOverride,
    this.storeAvailable = false,
    this.isLoading = false,
    this.productDetails,
    this.errorMessage,
  });

  bool get isUnlocked {
    if (kDebugMode && debugOverride != null) {
      return debugOverride!;
    }
    return hasStorePurchase || (licenseKey != null && licenseKey!.isNotEmpty);
  }

  ProUnlockSource get unlockSource {
    if (kDebugMode && debugOverride != null) {
      return debugOverride! ? ProUnlockSource.debugOverride : ProUnlockSource.none;
    }
    if (hasStorePurchase) return ProUnlockSource.playStore;
    if (licenseKey != null && licenseKey!.isNotEmpty) return ProUnlockSource.licenseKey;
    return ProUnlockSource.none;
  }

  /// Formatted store price (e.g. "49,00 kr" or "$4.99"), or null if store isn't queried yet.
  String? get formattedPrice => productDetails?.price;

  FinoraProState copyWith({
    bool? hasStorePurchase,
    String? licenseKey,
    bool clearLicense = false,
    bool? debugOverride,
    bool clearDebugOverride = false,
    bool? storeAvailable,
    bool? isLoading,
    ProductDetails? productDetails,
    String? errorMessage,
    bool clearError = false,
  }) {
    return FinoraProState(
      hasStorePurchase: hasStorePurchase ?? this.hasStorePurchase,
      licenseKey: clearLicense ? null : (licenseKey ?? this.licenseKey),
      debugOverride: clearDebugOverride ? null : (debugOverride ?? this.debugOverride),
      storeAvailable: storeAvailable ?? this.storeAvailable,
      isLoading: isLoading ?? this.isLoading,
      productDetails: productDetails ?? this.productDetails,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class FinoraProNotifier extends Notifier<FinoraProState> {
  static const _prefStorePurchased = 'finora_pro.store_purchased.v1';
  static const _prefLicenseKey = 'finora_pro.license_key.v1';
  static const _licenseSalt = 'FinoraPro::davvarn.finora::2026';

  StreamSubscription<List<PurchaseDetails>>? _purchaseSub;

  bool get _isBillingPlatformSupported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS);

  @override
  FinoraProState build() {
    final prefs = ref.read(appEnvProvider).prefs;
    final savedPurchased = prefs.getBool(_prefStorePurchased) ?? false;
    final savedLicense = prefs.getString(_prefLicenseKey);
    final validSavedLicense =
        (savedLicense != null && verifyLicenseKey(savedLicense)) ? savedLicense : null;

    ref.onDispose(() {
      _purchaseSub?.cancel();
      _purchaseSub = null;
    });

    Future.microtask(_initStore);

    return FinoraProState(
      hasStorePurchase: savedPurchased,
      licenseKey: validSavedLicense,
    );
  }

  Future<void> _initStore() async {
    if (!_isBillingPlatformSupported) return;
    try {
      final iap = InAppPurchase.instance;
      final available = await iap.isAvailable();
      if (!available) {
        state = state.copyWith(storeAvailable: false);
        return;
      }

      _purchaseSub?.cancel();
      _purchaseSub = iap.purchaseStream.listen(
        _onPurchaseUpdated,
        onError: (Object err) {
          state = state.copyWith(
            isLoading: false,
            errorMessage: err.toString(),
          );
        },
      );

      final response = await iap.queryProductDetails({kFinoraProProductId});
      final details = response.productDetails
          .where((p) => p.id == kFinoraProProductId)
          .firstOrNull;

      state = state.copyWith(
        storeAvailable: true,
        productDetails: details,
      );
    } catch (e) {
      debugPrint('[FinoraPro] Billing init skipped/unavailable: $e');
      state = state.copyWith(storeAvailable: false);
    }
  }

  Future<void> _onPurchaseUpdated(List<PurchaseDetails> purchases) async {
    for (final purchase in purchases) {
      if (purchase.productID != kFinoraProProductId) continue;

      switch (purchase.status) {
        case PurchaseStatus.pending:
          state = state.copyWith(isLoading: true, clearError: true);
          break;
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          await ref.read(appEnvProvider).prefs.setBool(_prefStorePurchased, true);
          state = state.copyWith(
            hasStorePurchase: true,
            isLoading: false,
            clearError: true,
            clearDebugOverride: true,
          );
          break;
        case PurchaseStatus.error:
          state = state.copyWith(
            isLoading: false,
            errorMessage: purchase.error?.message ?? 'Purchase failed',
          );
          break;
        case PurchaseStatus.canceled:
          state = state.copyWith(isLoading: false, clearError: true);
          break;
      }

      if (purchase.pendingCompletePurchase) {
        try {
          await InAppPurchase.instance.completePurchase(purchase);
        } catch (_) {}
      }
    }
  }

  /// Initiates the one-time Google Play / App Store non-consumable purchase.
  Future<bool> buyPro() async {
    state = state.copyWith(isLoading: true, clearError: true);
    if (!_isBillingPlatformSupported) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Google Play Billing is only available on Android/iOS devices.',
      );
      return false;
    }

    try {
      final iap = InAppPurchase.instance;
      final available = await iap.isAvailable();
      if (!available) {
        state = state.copyWith(
          isLoading: false,
          storeAvailable: false,
          errorMessage: 'Google Play Store is not available on this device. Use a license key instead.',
        );
        return false;
      }

      var details = state.productDetails;
      if (details == null) {
        final response = await iap.queryProductDetails({kFinoraProProductId});
        details = response.productDetails
            .where((p) => p.id == kFinoraProProductId)
            .firstOrNull;
        if (details == null) {
          state = state.copyWith(
            isLoading: false,
            errorMessage:
                'Product "$kFinoraProProductId" is not yet active in Google Play Console.',
          );
          return false;
        }
        state = state.copyWith(productDetails: details);
      }

      final param = PurchaseParam(productDetails: details);
      final started = await iap.buyNonConsumable(purchaseParam: param);
      if (!started) {
        state = state.copyWith(isLoading: false);
      }
      return started;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: e.toString(),
      );
      return false;
    }
  }

  /// Restores previous one-time purchases from Google Play / App Store.
  Future<void> restorePurchases() async {
    if (!_isBillingPlatformSupported) {
      state = state.copyWith(
        errorMessage: 'Google Play Billing is not available on this platform.',
      );
      return;
    }
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      await InAppPurchase.instance.restorePurchases();
      // Give the purchaseStream a brief moment if nothing was restored
      Future.delayed(const Duration(seconds: 2), () {
        if (state.isLoading) {
          state = state.copyWith(isLoading: false);
        }
      });
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: e.toString(),
      );
    }
  }

  /// Activates Finora Pro via a deterministic license key (`FINORA-XXXX-XXXX-XXXX`).
  Future<bool> activateLicenseKey(String rawKey) async {
    final normalized = rawKey.trim().toUpperCase();
    if (!verifyLicenseKey(normalized)) {
      return false;
    }
    await ref.read(appEnvProvider).prefs.setString(_prefLicenseKey, normalized);
    state = state.copyWith(
      licenseKey: normalized,
      clearError: true,
      clearDebugOverride: true,
    );
    return true;
  }

  Future<void> removeLicenseKey() async {
    await ref.read(appEnvProvider).prefs.remove(_prefLicenseKey);
    state = state.copyWith(clearLicense: true);
  }

  /// Debug-only helper to test both Free and Pro states in Android Studio.
  void setDebugProOverride(bool? overrideValue) {
    if (!kDebugMode) return;
    if (overrideValue == null) {
      state = state.copyWith(clearDebugOverride: true);
    } else {
      state = state.copyWith(debugOverride: overrideValue, clearError: true);
    }
  }

  void clearError() {
    if (state.errorMessage != null) {
      state = state.copyWith(clearError: true);
    }
  }

  /// Verifies offline Finora Pro license keys of format `FINORA-AAAA-BBBB-CCCC`
  /// where `CCCC` matches the 4-char checksum of `AAAA-BBBB`.
  /// In [kDebugMode], `FINORA-DEV` is also accepted for quick testing.
  static bool verifyLicenseKey(String input) {
    final clean = input.trim().toUpperCase();
    if (kDebugMode && clean == 'FINORA-DEV') return true;

    final match = RegExp(r'^FINORA-([A-Z0-9]{4})-([A-Z0-9]{4})-([A-Z0-9]{4})$')
        .firstMatch(clean);
    if (match == null) return false;

    final block1 = match.group(1)!;
    final block2 = match.group(2)!;
    final providedSig = match.group(3)!;
    final expectedSig = _computeSignature('$block1-$block2');
    return providedSig == expectedSig;
  }

  /// Deterministic FNV-1a 32-bit signature encoded to 4 alphanumeric chars.
  /// (To generate keys for Ko-fi / TV buyers, compute `_computeSignature("XXXX-YYYY")`.)
  static String _computeSignature(String payload) {
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final bytes = utf8.encode('$_licenseSalt::$payload');
    var hash = 0x811c9dc5;
    for (final b in bytes) {
      hash ^= b;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    final chars = List<String>.generate(4, (i) {
      final idx = ((hash >> (i * 7)) ^ (hash >> 19)) & 0x1F;
      return alphabet[idx % alphabet.length];
    });
    return chars.join();
  }
}

final finoraProProvider =
    NotifierProvider<FinoraProNotifier, FinoraProState>(FinoraProNotifier.new);

/// Convenience boolean provider watched by server-sync features.
final isFinoraProProvider = Provider<bool>((ref) {
  return ref.watch(finoraProProvider).isUnlocked;
});
