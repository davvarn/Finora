import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'demo_mode.dart';
import 'jellyfin_client.dart';
import 'models.dart';
import 'pro_service.dart';
import 'server_config.dart';

/// Static environment initialised in main() before runApp.
class AppEnv {
  final SharedPreferences prefs;
  final String deviceId;
  final String deviceName;
  final String appVersion;
  final bool isTv;
  AppEnv({
    required this.prefs,
    required this.deviceId,
    required this.deviceName,
    required this.appVersion,
    required this.isTv,
  });
}

final appEnvProvider = Provider<AppEnv>((ref) => throw UnimplementedError('override in main'));

/// Reactive provider tracking whether first-time onboarding has been completed.
class OnboardingCompletedNotifier extends Notifier<bool> {
  @override
  bool build() {
    final prefs = ref.watch(appEnvProvider).prefs;
    return prefs.getBool('has_completed_onboarding') ?? false;
  }

  Future<void> complete() async {
    await ref.read(appEnvProvider).prefs.setBool('has_completed_onboarding', true);
    state = true;
  }
}

final onboardingCompletedProvider =
    NotifierProvider<OnboardingCompletedNotifier, bool>(OnboardingCompletedNotifier.new);

// ------------------------------------------------------------------ Session

// ------------------------------------------------------------------ Profiles & Session

class SavedProfile {
  final String id;
  final String name;
  final String? token;
  final String? primaryImageTag;
  final bool hasPassword;
  final bool isGuest;
  final String? hostUserId;
  final String? pin;

  const SavedProfile({
    required this.id,
    required this.name,
    this.token,
    this.primaryImageTag,
    this.hasPassword = true,
    this.isGuest = false,
    this.hostUserId,
    this.pin,
  });

  bool get hasToken => token != null && token!.isNotEmpty;
  bool get hasPin => pin != null && pin!.trim().length == 4;

  SavedProfile copyWith({
    String? id,
    String? name,
    String? token,
    String? primaryImageTag,
    bool? hasPassword,
    bool? isGuest,
    String? hostUserId,
    String? pin,
    bool clearPin = false,
  }) =>
      SavedProfile(
        id: id ?? this.id,
        name: name ?? this.name,
        token: token ?? this.token,
        primaryImageTag: primaryImageTag ?? this.primaryImageTag,
        hasPassword: hasPassword ?? this.hasPassword,
        isGuest: isGuest ?? this.isGuest,
        hostUserId: hostUserId ?? this.hostUserId,
        pin: clearPin ? null : (pin ?? this.pin),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'token': token,
        'primaryImageTag': primaryImageTag,
        'hasPassword': hasPassword,
        'isGuest': isGuest,
        'hostUserId': hostUserId,
        'pin': pin,
      };

  factory SavedProfile.fromJson(Map<String, dynamic> j) => SavedProfile(
        id: j['id'] ?? '',
        name: j['name'] ?? '',
        token: j['token'],
        primaryImageTag: j['primaryImageTag'],
        hasPassword: j['hasPassword'] != false,
        isGuest: j['isGuest'] == true,
        hostUserId: j['hostUserId'],
        pin: j['pin'] is String && (j['pin'] as String).trim().isNotEmpty
            ? (j['pin'] as String).trim()
            : null,
      );
}

class SessionState {
  final String? serverUrl;
  final String? serverName;
  final String? token;
  final String? userId;
  final String? userName;
  final String? userImageTag;
  final List<SavedProfile> savedProfiles;
  final String? autoLoginUserId;
  final String? activeProfileId;
  final bool askProfileOnStart;
  final bool inProfilePicker;

  const SessionState({
    this.serverUrl,
    this.serverName,
    this.token,
    this.userId,
    this.userName,
    this.userImageTag,
    this.savedProfiles = const [],
    this.autoLoginUserId,
    this.activeProfileId,
    this.askProfileOnStart = false,
    this.inProfilePicker = false,
  });

  bool get hasServer => serverUrl != null && serverUrl!.isNotEmpty;
  bool get isLoggedIn => hasServer && token != null && userId != null && !inProfilePicker;
  bool get isGuest => activeProfile?.isGuest == true;
  bool get isDemoMode => kDebugMode && serverUrl == kDemoServerUrl;

  SavedProfile? get activeProfile =>
      savedProfiles.where((p) => p.id == (activeProfileId ?? userId)).firstOrNull;

  SavedProfile? get autoLoginProfile =>
      savedProfiles.where((p) => p.id == autoLoginUserId).firstOrNull;

  Map<String, dynamic> toJson() => {
        'serverUrl': serverUrl,
        'serverName': serverName,
        'token': token,
        'userId': userId,
        'userName': userName,
        'userImageTag': userImageTag,
        'savedProfiles': savedProfiles.map((p) => p.toJson()).toList(),
        'autoLoginUserId': autoLoginUserId,
        'activeProfileId': activeProfileId,
        'askProfileOnStart': askProfileOnStart,
      };

  factory SessionState.fromJson(Map<String, dynamic> j) {
    final list = ((j['savedProfiles'] as List?) ?? [])
        .map((e) => SavedProfile.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final askStart = j['askProfileOnStart'] == true;
    final autoId = j['autoLoginUserId'] as String?;
    final actId = j['activeProfileId'] as String?;

    // Determine initial inProfilePicker state on load
    final shouldShowPicker = askStart || (autoId == null && (j['token'] == null));

    return SessionState(
      serverUrl: j['serverUrl'],
      serverName: j['serverName'],
      token: j['token'],
      userId: j['userId'],
      userName: j['userName'],
      userImageTag: j['userImageTag'],
      savedProfiles: list,
      autoLoginUserId: autoId,
      activeProfileId: actId,
      askProfileOnStart: askStart,
      inProfilePicker: shouldShowPicker && list.isNotEmpty,
    );
  }

  SessionState copyWith({
    String? serverUrl,
    String? serverName,
    String? token,
    String? userId,
    String? userName,
    String? userImageTag,
    List<SavedProfile>? savedProfiles,
    String? autoLoginUserId,
    String? activeProfileId,
    bool? askProfileOnStart,
    bool? inProfilePicker,
    bool clearAutoLogin = false,
  }) =>
      SessionState(
        serverUrl: serverUrl ?? this.serverUrl,
        serverName: serverName ?? this.serverName,
        token: token ?? this.token,
        userId: userId ?? this.userId,
        userName: userName ?? this.userName,
        userImageTag: userImageTag ?? this.userImageTag,
        savedProfiles: savedProfiles ?? this.savedProfiles,
        autoLoginUserId: clearAutoLogin ? null : (autoLoginUserId ?? this.autoLoginUserId),
        activeProfileId: activeProfileId ?? this.activeProfileId,
        askProfileOnStart: askProfileOnStart ?? this.askProfileOnStart,
        inProfilePicker: inProfilePicker ?? this.inProfilePicker,
      );
}

class SessionNotifier extends Notifier<SessionState> {
  static const _key = 'session.v2';

  @override
  SessionState build() {
    var raw = ref.read(appEnvProvider).prefs.getString(_key);
    if (raw == null) {
      raw = ref.read(appEnvProvider).prefs.getString('session');
      if (raw != null) {
        ref.read(appEnvProvider).prefs.setString(_key, raw);
      }
    }
    if (raw == null) return const SessionState();
    try {
      final s = SessionState.fromJson(jsonDecode(raw));
      // Never allow Demo Mode session state in non-debug builds.
      if (!kDebugMode && s.serverUrl == kDemoServerUrl) {
        return const SessionState();
      }
      // If auto-login is configured and not asking on start, make sure active profile matches
      if (!s.askProfileOnStart && s.autoLoginUserId != null) {
        final autoP = s.savedProfiles.where((p) => p.id == s.autoLoginUserId && p.hasToken).firstOrNull;
        if (autoP != null && !autoP.hasPin) {
          return s.copyWith(
            userId: autoP.id,
            userName: autoP.name,
            token: autoP.token,
            userImageTag: autoP.primaryImageTag,
            inProfilePicker: false,
          );
        }
      }
      return s;
    } catch (_) {
      return const SessionState();
    }
  }

  void _save(SessionState s) {
    state = s;
    ref.read(appEnvProvider).prefs.setString(_key, jsonEncode(s.toJson()));
  }

  void setServer(String url, String? name) => _save(state.copyWith(
        serverUrl: url,
        serverName: name,
        inProfilePicker: false,
      ));

  void setUser({
    required String token,
    required String userId,
    required String userName,
    String? imageTag,
    bool hasPassword = true,
    bool rememberToken = true,
  }) {
    final existingProfile = state.savedProfiles.where((p) => p.id == userId).firstOrNull;
    final existing = state.savedProfiles.where((p) => p.id != userId).toList();
    final updatedProfile = SavedProfile(
      id: userId,
      name: userName,
      token: rememberToken ? token : null,
      primaryImageTag: imageTag,
      hasPassword: hasPassword,
      pin: existingProfile?.pin,
    );
    existing.insert(0, updatedProfile);

    _save(state.copyWith(
      token: token,
      userId: userId,
      userName: userName,
      userImageTag: imageTag,
      activeProfileId: userId,
      savedProfiles: existing,
      inProfilePicker: false,
    ));
  }

  void setProfilePin(String profileId, String? pin) {
    final cleanPin = pin?.trim();
    final updated = state.savedProfiles.map((p) {
      if (p.id == profileId) {
        return p.copyWith(pin: cleanPin, clearPin: cleanPin == null || cleanPin.isEmpty);
      }
      return p;
    }).toList();
    _save(state.copyWith(savedProfiles: updated));
  }

  void updateSavedProfiles(List<SavedProfile> profiles) {
    _save(state.copyWith(savedProfiles: profiles));
  }

  /// Switch to a profile that has a saved token instantly
  bool selectProfile(SavedProfile profile) {
    if (profile.hasToken) {
      final effectiveUserId = (profile.isGuest && (profile.hostUserId != null && profile.hostUserId!.isNotEmpty))
          ? profile.hostUserId!
          : profile.id;
      _save(state.copyWith(
        token: profile.token,
        userId: effectiveUserId,
        userName: profile.name,
        userImageTag: profile.primaryImageTag,
        activeProfileId: profile.id,
        inProfilePicker: false,
      ));
      return true;
    }
    return false;
  }

  SavedProfile addServerProfile({
    required String id,
    required String name,
    required String token,
    bool isGuest = true,
  }) {
    final p = SavedProfile(
      id: id,
      name: name,
      token: token,
      hasPassword: false,
      isGuest: isGuest,
    );
    final list = [...state.savedProfiles.where((x) => x.id != id), p];
    _save(state.copyWith(savedProfiles: list));
    return p;
  }

  SavedProfile addGuestProfile({String name = 'Guest'}) {
    final guestId = 'guest_${DateTime.now().millisecondsSinceEpoch}';
    final token = state.token ?? '';
    final hostUserId = state.userId ?? '';
    final p = SavedProfile(
      id: guestId,
      name: name,
      token: token,
      hostUserId: hostUserId,
      hasPassword: false,
      isGuest: true,
    );
    final list = [...state.savedProfiles, p];
    _save(state.copyWith(savedProfiles: list));
    return p;
  }

  /// Open "Who's Watching?" profile screen
  void openProfilePicker() {
    _save(state.copyWith(inProfilePicker: true));
  }

  void closeProfilePicker() {
    if (state.token != null && state.userId != null) {
      _save(state.copyWith(inProfilePicker: false));
    }
  }

  void setAutoLogin(String? userId) {
    _save(state.copyWith(
      autoLoginUserId: userId,
      clearAutoLogin: userId == null,
    ));
  }

  void setAskProfileOnStart(bool ask) {
    _save(state.copyWith(askProfileOnStart: ask));
  }

  void removeSavedProfile(String userId) {
    final filtered = state.savedProfiles.where((p) => p.id != userId).toList();
    final autoId = state.autoLoginUserId == userId ? null : state.autoLoginUserId;
    final clearActive = state.userId == userId;

    _save(state.copyWith(
      savedProfiles: filtered,
      autoLoginUserId: autoId,
      clearAutoLogin: state.autoLoginUserId == userId,
      token: clearActive ? null : state.token,
      userId: clearActive ? null : state.userId,
      userName: clearActive ? null : state.userName,
      inProfilePicker: true,
    ));
  }

  /// Sign out current profile
  void signOut() {
    _save(state.copyWith(
      token: null,
      userId: null,
      userName: null,
      inProfilePicker: true,
    ));
  }

  /// Forget the server completely
  void changeServer() => _save(const SessionState());

  /// Enter built-in offline/mock Demo Mode (debug builds only).
  void enterDemoMode() {
    if (!kDebugMode) return;
    FinoraDemoBackend.instance.reset();
    ref.read(appEnvProvider).prefs.setBool('has_completed_onboarding', true);
    const profiles = [
      SavedProfile(
        id: kDemoUserId,
        name: 'Demo Admin',
        token: kDemoToken,
        hasPassword: false,
      ),
      SavedProfile(
        id: kDemoKidsUserId,
        name: 'Family / Kids',
        token: kDemoToken,
        hasPassword: false,
      ),
    ];
    _save(const SessionState(
      serverUrl: kDemoServerUrl,
      serverName: kDemoServerName,
      token: kDemoToken,
      userId: kDemoUserId,
      userName: 'Demo Admin',
      activeProfileId: kDemoUserId,
      autoLoginUserId: kDemoUserId,
      savedProfiles: profiles,
      askProfileOnStart: false,
      inProfilePicker: false,
    ));
  }
}

final sessionProvider = NotifierProvider<SessionNotifier, SessionState>(SessionNotifier.new);

/// Client for the current server (may be unauthenticated during login).
final clientProvider = Provider<JellyfinClient?>((ref) {
  final s = ref.watch(sessionProvider);
  if (!s.hasServer) return null;
  final env = ref.watch(appEnvProvider);
  return JellyfinClient(
    baseUrl: s.serverUrl!,
    deviceId: env.deviceId,
    deviceName: env.deviceName,
    appVersion: env.appVersion,
    token: s.token,
    userId: s.userId,
    clientName: JellyfinClient.defaultClientName,
  );
});

/// Authenticated client – only read this below the logged-in shell.
final apiProvider = Provider<JellyfinClient>((ref) => ref.watch(clientProvider)!);

// ------------------------------------------------------------------ Server-driven config

class EnhancedConfigNotifier extends AsyncNotifier<EnhancedConfig> {
  String get _cacheKey => 'enhancedConfig.${ref.read(sessionProvider).serverUrl}';

  @override
  Future<EnhancedConfig> build() async {
    final isPro = ref.watch(isFinoraProProvider);
    final api = ref.watch(clientProvider);
    final prefs = ref.read(appEnvProvider).prefs;
    if (!isPro || api == null || api.token == null) return const EnhancedConfig();

    // Serve the cached copy immediately, then refresh from the server.
    final cached = prefs.getString(_cacheKey);
    if (cached != null) {
      Future.microtask(refresh);
      try {
        final conf = EnhancedConfig.fromJson(jsonDecode(cached));
        if (conf.branding.appName.isNotEmpty) {
          if (api.clientName == JellyfinClient.defaultClientName) {
            api.clientName = conf.branding.appName;
          }
          syncLauncherName(conf.branding.appName);
        }
        return conf;
      } catch (_) {}
    }
    return _fetch();
  }

  Future<EnhancedConfig> _fetch() async {
    if (!ref.read(isFinoraProProvider)) return const EnhancedConfig();
    final api = ref.read(clientProvider);
    if (api == null) return const EnhancedConfig();
    try {
      final json = await api.enhancedConfig();
      if (json == null) {
        await ref.read(appEnvProvider).prefs.remove(_cacheKey);
        return const EnhancedConfig();
      }
      await ref.read(appEnvProvider).prefs.setString(_cacheKey, jsonEncode(json));
      final conf = EnhancedConfig.fromJson(json);
      if (conf.branding.appName.isNotEmpty) {
        if (api.clientName == JellyfinClient.defaultClientName) {
          api.clientName = conf.branding.appName;
        }
        syncLauncherName(conf.branding.appName);
      }
      return conf;
    } catch (_) {
      return state.value ?? const EnhancedConfig();
    }
  }

  /// Re-fetch (called on app resume / pull to refresh). Only updates state
  /// when the admin actually changed something.
  Future<void> refresh() async {
    final next = await _fetch();
    final cur = state.value;
    if (cur == null || cur.revision != next.revision || cur.fromServer != next.fromServer) {
      state = AsyncData(next);
    }
  }

  /// Updates branding configuration on the server plugin and notifies listeners.
  /// Requires administrator privileges on the Jellyfin server.
  Future<bool> updateBranding({
    String? appName,
    String? accentColor,
    String? logoUrl,
  }) async {
    if (!ref.read(isFinoraProProvider)) return false;
    final api = ref.read(clientProvider);
    if (api == null) return false;
    final current = state.value ?? const EnhancedConfig();
    final updatedBranding = current.branding.copyWith(
      appName: appName,
      accentColor: accentColor,
      logoUrl: logoUrl,
    );
    final nextConfig = EnhancedConfig(
      fromServer: true,
      revision: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      branding: updatedBranding,
      home: current.home,
      playback: current.playback,
      features: current.features,
      announcement: current.announcement,
    );

    try {
      final updatedJson = await api.updateEnhancedConfig(nextConfig.toJson());
      if (updatedJson != null) {
        final saved = EnhancedConfig.fromJson(updatedJson);
        await ref.read(appEnvProvider).prefs.setString(_cacheKey, jsonEncode(updatedJson));
        state = AsyncData(saved);
        if (appName != null && appName.isNotEmpty) {
          api.clientName = appName;
          syncLauncherName(appName);
        }
        return true;
      }
    } catch (e) {
      debugPrint('Failed to update server config: $e');
    }
    return false;
  }
}

final enhancedConfigProvider =
    AsyncNotifierProvider<EnhancedConfigNotifier, EnhancedConfig>(EnhancedConfigNotifier.new);

/// Synchronous accessor with defaults while loading.
final configProvider = Provider<EnhancedConfig>(
    (ref) => ref.watch(enhancedConfigProvider).value ?? const EnhancedConfig());

// ------------------------------------------------------------------ Local (per-device) settings

class LocalSettings {
  final String? customAppName;
  final List<String>? customLibraryOrder;
  final String? subtitleMode;
  final String? preferredAudioLanguage;
  final String? preferredSubtitleLanguage;
  final bool? autoPlayNextEpisode;
  final int? maxStreamingBitrateMbps;
  final double subtitleScale;
  final bool subtitleBackground;
  final String? accentOverride;
  final Set<String> seenAnnouncements;
  final bool showTimelinePreview;
  final bool doubleBackToExit;
  final int defaultItemsPerRow;
  final Map<String, int> libraryItemsPerRow;
  final bool playThemeSongs;
  final bool ambientBackdrop;
  final String bookcaseScope; // 'off' | 'all' | 'per_library'
  final Set<String> bookcaseLibraryKeys;

  const LocalSettings({
    this.customAppName,
    this.customLibraryOrder,
    this.subtitleMode,
    this.preferredAudioLanguage,
    this.preferredSubtitleLanguage,
    this.autoPlayNextEpisode,
    this.maxStreamingBitrateMbps,
    this.subtitleScale = 1.0,
    this.subtitleBackground = true,
    this.accentOverride,
    this.seenAnnouncements = const {},
    this.showTimelinePreview = true,
    this.doubleBackToExit = true,
    this.defaultItemsPerRow = 7,
    this.libraryItemsPerRow = const {},
    this.playThemeSongs = true,
    this.ambientBackdrop = false,
    this.bookcaseScope = 'off',
    this.bookcaseLibraryKeys = const {},
  });

  bool isBookcaseEnabledFor(String libraryKey) {
    if (bookcaseScope == 'all') return true;
    if (bookcaseScope == 'per_library') return bookcaseLibraryKeys.contains(libraryKey);
    return false;
  }

  int itemsPerRowFor(String libraryKey) =>
      (libraryItemsPerRow[libraryKey] ?? defaultItemsPerRow).clamp(4, 10);

  Map<String, dynamic> toJson() => {
        'customAppName': customAppName,
        'customLibraryOrder': customLibraryOrder,
        'subtitleMode': subtitleMode,
        'preferredAudioLanguage': preferredAudioLanguage,
        'preferredSubtitleLanguage': preferredSubtitleLanguage,
        'autoPlayNextEpisode': autoPlayNextEpisode,
        'maxStreamingBitrateMbps': maxStreamingBitrateMbps,
        'subtitleScale': subtitleScale,
        'subtitleBackground': subtitleBackground,
        'accentOverride': accentOverride,
        'seenAnnouncements': seenAnnouncements.toList(),
        'showTimelinePreview': showTimelinePreview,
        'doubleBackToExit': doubleBackToExit,
        'defaultItemsPerRow': defaultItemsPerRow,
        'libraryItemsPerRow': libraryItemsPerRow,
        'playThemeSongs': playThemeSongs,
        'ambientBackdrop': ambientBackdrop,
        'bookcaseScope': bookcaseScope,
        'bookcaseLibraryKeys': bookcaseLibraryKeys.toList(),
      };

  factory LocalSettings.fromJson(Map<String, dynamic> j) => LocalSettings(
        customAppName: j['customAppName'],
        customLibraryOrder: (j['customLibraryOrder'] as List?)?.cast<String>(),
        subtitleMode: j['subtitleMode'],
        preferredAudioLanguage: j['preferredAudioLanguage'],
        preferredSubtitleLanguage: j['preferredSubtitleLanguage'],
        autoPlayNextEpisode: j['autoPlayNextEpisode'],
        maxStreamingBitrateMbps: j['maxStreamingBitrateMbps'],
        subtitleScale: (j['subtitleScale'] as num?)?.toDouble() ?? 1.0,
        subtitleBackground: j['subtitleBackground'] ?? true,
        accentOverride: j['accentOverride'],
        seenAnnouncements: ((j['seenAnnouncements'] as List?) ?? []).cast<String>().toSet(),
        showTimelinePreview: j['showTimelinePreview'] ?? true,
        doubleBackToExit: j['doubleBackToExit'] as bool? ?? true,
        defaultItemsPerRow: (j['defaultItemsPerRow'] as num?)?.toInt().clamp(4, 10) ?? 7,
        playThemeSongs: j['playThemeSongs'] as bool? ?? true,
        ambientBackdrop: j['ambientBackdrop'] as bool? ?? false,
        bookcaseScope: (j['bookcaseScope'] as String?) ?? 'off',
        bookcaseLibraryKeys: ((j['bookcaseLibraryKeys'] as List?) ?? []).cast<String>().toSet(),
        libraryItemsPerRow: j['libraryItemsPerRow'] is Map
            ? {
                for (final e in (j['libraryItemsPerRow'] as Map).entries)
                  if (e.value is num) e.key.toString(): (e.value as num).toInt().clamp(4, 10),
              }
            : const {},
      );

  LocalSettings copyWith(Map<String, dynamic> changes) =>
      LocalSettings.fromJson({...toJson(), ...changes});
}

String? _lastSyncedLauncherName;

/// Helper to synchronize the Android launcher name and system switcher label
void syncLauncherName(String name) {
  final clean = name.trim();
  if (clean.isEmpty || _lastSyncedLauncherName == clean) return;
  _lastSyncedLauncherName = clean;
  try {
    SystemChrome.setApplicationSwitcherDescription(
      ApplicationSwitcherDescription(label: clean, primaryColor: 0xFFE50914),
    );
  } catch (_) {}
  try {
    const MethodChannel('davvarn.finora/app_launcher').invokeMethod(
      'setLauncherName',
      {'name': clean},
    );
  } catch (_) {}
}

class LocalSettingsNotifier extends Notifier<LocalSettings> {
  static const _key = 'localSettings.v1';

  @override
  LocalSettings build() {
    final raw = ref.read(appEnvProvider).prefs.getString(_key);
    if (raw == null) return const LocalSettings();
    try {
      final s = LocalSettings.fromJson(jsonDecode(raw));
      final custom = s.customAppName?.trim();
      if (custom != null && custom.isNotEmpty) {
        syncLauncherName(custom);
      }
      return s;
    } catch (_) {
      return const LocalSettings();
    }
  }

  void update(Map<String, dynamic> changes) {
    state = state.copyWith(changes);
    ref.read(appEnvProvider).prefs.setString(_key, jsonEncode(state.toJson()));
    if (changes.containsKey('customAppName')) {
      final custom = state.customAppName?.trim();
      final target = (custom != null && custom.isNotEmpty) ? custom : 'Finora';
      syncLauncherName(target);
    }
  }

  void setLibraryItemsPerRow(String libraryKey, int count) {
    final nextMap = {...state.libraryItemsPerRow, libraryKey: count.clamp(4, 10)};
    update({'libraryItemsPerRow': nextMap});
  }

  void toggleBookcaseLibrary(String libraryKey, bool enabled) {
    final next = {...state.bookcaseLibraryKeys};
    if (enabled) {
      next.add(libraryKey);
    } else {
      next.remove(libraryKey);
    }
    update({'bookcaseLibraryKeys': next.toList()});
  }

  void setAmbientBackdrop(bool enabled) => update({'ambientBackdrop': enabled});

  void markAnnouncementSeen(String id) =>
      update({'seenAnnouncements': {...state.seenAnnouncements, id}.toList()});

  void resetOverrides() => update({
        'subtitleMode': null,
        'preferredAudioLanguage': null,
        'preferredSubtitleLanguage': null,
        'autoPlayNextEpisode': null,
        'maxStreamingBitrateMbps': null,
        'accentOverride': null,
      });
}

final localSettingsProvider =
    NotifierProvider<LocalSettingsNotifier, LocalSettings>(LocalSettingsNotifier.new);

/// Always identifies the app as Finora across all screens.
final appDisplayNameProvider = Provider<String>((ref) => 'Finora');

/// Sorts user library views according to the user's custom preference.
List<BaseItem> sortUserViews(List<BaseItem> views, List<String>? order) {
  if (order == null || order.isEmpty) return views;
  final map = {for (final v in views) v.id: v};
  final result = <BaseItem>[];
  for (final id in order) {
    if (map.containsKey(id)) {
      result.add(map.remove(id)!);
    }
  }
  // Append any views that were not explicitly in the custom order list
  result.addAll(map.values);
  return result;
}

/// Version tracker that increments whenever server data changes (UserDataChanged, LibraryChanged)
class DataVersionNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void increment() {
    state = state + 1;
  }
}

final dataVersionProvider = NotifierProvider<DataVersionNotifier, int>(DataVersionNotifier.new);

/// Provides user's libraries sorted according to user preference.
final userViewsProvider = FutureProvider.autoDispose<List<BaseItem>>((ref) async {
  ref.watch(dataVersionProvider);
  final api = ref.watch(apiProvider);
  final views = await api.userViews();
  final order = ref.watch(localSettingsProvider).customLibraryOrder;
  return sortUserViews(views, order);
});

/// Server defaults merged with the user's local overrides (if the admin allows it).
final effectivePlaybackProvider = Provider<PlaybackConfig>((ref) {
  final cfg = ref.watch(configProvider);
  final local = ref.watch(localSettingsProvider);
  if (!cfg.features.allowUserOverrides) return cfg.playback;
  return cfg.playback.copyWith(
    subtitleMode: local.subtitleMode,
    preferredAudioLanguage: local.preferredAudioLanguage,
    preferredSubtitleLanguage: local.preferredSubtitleLanguage,
    autoPlayNextEpisode: local.autoPlayNextEpisode,
    maxStreamingBitrateMbps: local.maxStreamingBitrateMbps,
  );
});

// ------------------------------------------------------------------ Per-series track memory

/// Remembers the audio / subtitle language a user picked for a series so the
/// next episode starts with the same choice (like Plex).
class TrackMemory {
  TrackMemory(this._prefs);
  final SharedPreferences _prefs;

  String _k(String key) => 'trackmem.$key';

  ({String? audioLang, String? subLang, bool subsOff})? get(String key) {
    final raw = _prefs.getString(_k(key));
    if (raw == null) return null;
    final j = jsonDecode(raw);
    return (audioLang: j['a'] as String?, subLang: j['s'] as String?, subsOff: j['off'] == true);
  }

  void set(String key, {String? audioLang, String? subLang, required bool subsOff}) =>
      _prefs.setString(_k(key), jsonEncode({'a': audioLang, 's': subLang, 'off': subsOff}));
}

final trackMemoryProvider = Provider<TrackMemory>((ref) => TrackMemory(ref.watch(appEnvProvider).prefs));

/// Checks if currently authenticated user has administrator privileges on the server.
final isServerAdminProvider = FutureProvider<bool>((ref) async {
  final client = ref.watch(clientProvider);
  if (client == null || client.userId == null) return false;
  return await client.checkIsAdmin();
});
