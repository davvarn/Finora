import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'jellyfin_client.dart';
import 'models.dart';
import 'session.dart';

class SyncPlayState {
  final SyncPlayGroup? activeGroup;
  final List<SyncPlayGroup> availableGroups;
  final bool isLoading;
  final String? error;
  final SyncPlayCommand? lastCommand;
  final bool isConnected;

  const SyncPlayState({
    this.activeGroup,
    this.availableGroups = const [],
    this.isLoading = false,
    this.error,
    this.lastCommand,
    this.isConnected = false,
  });

  bool get isInGroup => activeGroup != null;
  String? get activeGroupId => activeGroup?.groupId;

  SyncPlayState copyWith({
    SyncPlayGroup? Function()? activeGroup,
    List<SyncPlayGroup>? availableGroups,
    bool? isLoading,
    String? Function()? error,
    SyncPlayCommand? Function()? lastCommand,
    bool? isConnected,
  }) {
    return SyncPlayState(
      activeGroup: activeGroup != null ? activeGroup() : this.activeGroup,
      availableGroups: availableGroups ?? this.availableGroups,
      isLoading: isLoading ?? this.isLoading,
      error: error != null ? error() : this.error,
      lastCommand: lastCommand != null ? lastCommand() : this.lastCommand,
      isConnected: isConnected ?? this.isConnected,
    );
  }
}

class SyncPlayNotifier extends Notifier<SyncPlayState> {
  WebSocket? _ws;
  Timer? _pollTimer;
  Timer? _reconnectTimer;
  Timer? _keepAliveTimer;
  Timer? _dataRefreshDebounce;
  bool _disposed = false;
  bool _explicitlyLeft = false;
  String? _joinedGroupId;
  final Map<String, String> _playlistToMediaMap = {};
  final Map<String, String> _mediaToPlaylistMap = {};

  JellyfinClient? get _client => ref.read(clientProvider);
  SessionState get _session => ref.read(sessionProvider);

  @override
  SyncPlayState build() {
    _disposed = false;
    _explicitlyLeft = false;
    _joinedGroupId = null;
    ref.onDispose(() {
      _disposed = true;
      _cleanup();
    });

    // Automatically manage connection when session changes
    ref.listen<SessionState>(sessionProvider, (prev, next) {
      if (!next.isLoggedIn) {
        _cleanup();
        _explicitlyLeft = false;
        _joinedGroupId = null;
        state = const SyncPlayState();
      } else if (prev?.token != next.token || prev?.serverUrl != next.serverUrl) {
        _explicitlyLeft = false;
        _joinedGroupId = null;
        _init();
      }
    });

    if (_session.isLoggedIn) {
      Future.microtask(_init);
    }

    return const SyncPlayState();
  }

  void _init() {
    _cleanup();
    if (_client?.isDemoMode == true) return;
    _connectWebSocket();
    _startPolling();
    refreshGroups();
  }

  void _cleanup() {
    _pollTimer?.cancel();
    _reconnectTimer?.cancel();
    _keepAliveTimer?.cancel();
    _dataRefreshDebounce?.cancel();
    try {
      _ws?.close();
    } catch (_) {}
    _ws = null;
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!_disposed && _session.isLoggedIn) {
        refreshGroups();
      }
    });
  }

  Future<void> _connectWebSocket() async {
    if (_disposed || !_session.isLoggedIn) return;
    final client = _client;
    if (client == null || client.token == null) return;

    try {
      final base = client.baseUrl.trim();
      final isHttps = base.startsWith(RegExp(r'^https://', caseSensitive: false));
      final cleanHost = base.replaceFirst(RegExp(r'^https?://', caseSensitive: false), '');
      final wsScheme = isHttps ? 'wss://' : 'ws://';
      final wsUrl = '$wsScheme$cleanHost/socket?api_key=${client.token}&deviceId=${client.deviceId}';

      final ws = await WebSocket.connect(
        wsUrl,
        headers: client.authHeaders,
      ).timeout(const Duration(seconds: 8));

      if (_disposed) {
        ws.close();
        return;
      }

      _ws = ws;
      state = state.copyWith(isConnected: true, error: () => null);

      _keepAliveTimer?.cancel();
      _keepAliveTimer = Timer.periodic(const Duration(seconds: 25), (_) {
        try {
          _ws?.add(jsonEncode({'MessageType': 'KeepAlive'}));
        } catch (_) {}
      });

      ws.listen(
        (data) => _onWebSocketMessage(data),
        onError: (err) {
          debugPrint('SyncPlay WebSocket error: $err');
          _onWebSocketDisconnected();
        },
        onDone: () {
          debugPrint('SyncPlay WebSocket closed');
          _onWebSocketDisconnected();
        },
        cancelOnError: true,
      );
    } catch (e) {
      debugPrint('SyncPlay WebSocket connection failed (falling back to polling): $e');
      _onWebSocketDisconnected();
    }
  }

  void _onWebSocketDisconnected() {
    state = state.copyWith(isConnected: false);
    _ws = null;
    _keepAliveTimer?.cancel();
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_disposed || !_session.isLoggedIn) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 3), () {
      if (!_disposed && _session.isLoggedIn && _ws == null) {
        _connectWebSocket();
      }
    });
  }

  void _debounceDataRefresh() {
    _dataRefreshDebounce?.cancel();
    _dataRefreshDebounce = Timer(const Duration(milliseconds: 600), () {
      if (!_disposed) {
        ref.read(dataVersionProvider.notifier).increment();
      }
    });
  }

  void _onWebSocketMessage(dynamic raw) {
    try {
      final text = raw is String ? raw : utf8.decode(raw as List<int>);
      final msg = jsonDecode(text);
      if (msg is! Map) return;

      final type = msg['MessageType']?.toString();
      final data = msg['Data'];

      if (type == 'UserDataChanged' || type == 'LibraryChanged' || type == 'Playstate') {
        _debounceDataRefresh();
      }

      if (type == 'SyncPlayCommand' && data is Map) {
        final cmd = SyncPlayCommand.fromJson(Map<String, dynamic>.from(data));
        final resolvedMediaId = cmd.mediaItemId ??
            (cmd.playlistItemId != null ? _playlistToMediaMap[cmd.playlistItemId!] : null);
        final fullCmd = SyncPlayCommand(
          id: cmd.id,
          command: cmd.command,
          positionTicks: cmd.positionTicks,
          playlistItemId: cmd.playlistItemId,
          mediaItemId: resolvedMediaId,
          when: cmd.when,
        );
        state = state.copyWith(lastCommand: () => fullCmd);

        // Update active group with playlistItemId and ticks (never overwrite playingItemId with a queue GUID)
        final ag = state.activeGroup;
        if (ag != null) {
          final updated = SyncPlayGroup(
            groupId: ag.groupId,
            groupName: ag.groupName,
            state: ag.state,
            participants: ag.participants,
            playingItemId: resolvedMediaId ?? ag.playingItemId,
            playlistItemId: cmd.playlistItemId ?? ag.playlistItemId,
            playingItemName: ag.playingItemName,
            positionTicks: cmd.positionTicks ?? ag.positionTicks,
          );
          state = state.copyWith(activeGroup: () => updated);
        }
      } else if (type == 'SyncPlayGroupUpdate' && data is Map) {
        final updateType = (data['Type'] ?? '').toString();
        final updateData = data['Data'] is Map ? Map<String, dynamic>.from(data['Data']) : null;
        if (updateData != null) {
          if (updateType == 'StateUpdate' || updateType == 'GroupStateUpdate') {
            final st = (updateData['State'] ?? '').toString();
            if (st.isNotEmpty) {
              final normCmd = st.toLowerCase() == 'playing'
                  ? 'Unpause'
                  : (st.toLowerCase() == 'paused' ? 'Pause' : null);
              if (normCmd != null) {
                final cmd = SyncPlayCommand(command: normCmd);
                state = state.copyWith(lastCommand: () => cmd);
              }
            }
          } else if (updateType == 'PlayQueue' || updateType == 'PlayQueueUpdate') {
            final isPlaying = updateData['IsPlaying'] == true;
            final ticks = updateData['StartPositionTicks'] is num
                ? (updateData['StartPositionTicks'] as num).toInt()
                : null;
            final playlist = updateData['Playlist'] as List?;
            final index = updateData['PlayingItemIndex'] is num
                ? (updateData['PlayingItemIndex'] as num).toInt()
                : 0;
            String? mediaItemId;
            String? playlistItemId;
            if (playlist != null) {
              for (final entry in playlist) {
                if (entry is Map) {
                  final mId = entry['ItemId']?.toString();
                  final pId = entry['PlaylistItemId']?.toString();
                  if (mId != null && pId != null) {
                    _playlistToMediaMap[pId] = mId;
                    _mediaToPlaylistMap[mId] = pId;
                  }
                }
              }
              if (index >= 0 && index < playlist.length) {
                final item = playlist[index] as Map?;
                mediaItemId = item?['ItemId']?.toString();
                playlistItemId = item?['PlaylistItemId']?.toString();
              }
            }
            final cmd = SyncPlayCommand(
              command: isPlaying ? 'Unpause' : 'Pause',
              positionTicks: ticks,
              playlistItemId: playlistItemId,
              mediaItemId: mediaItemId,
            );
            state = state.copyWith(lastCommand: () => cmd);

            final ag = state.activeGroup;
            if (ag != null && (mediaItemId != null || playlistItemId != null)) {
              final updated = SyncPlayGroup(
                groupId: ag.groupId,
                groupName: ag.groupName,
                state: ag.state,
                participants: ag.participants,
                playingItemId: mediaItemId ?? ag.playingItemId,
                playlistItemId: playlistItemId ?? ag.playlistItemId,
                playingItemName: ag.playingItemName,
                positionTicks: ticks ?? ag.positionTicks,
              );
              state = state.copyWith(activeGroup: () => updated);
            }
          }
        }
        refreshGroups();
      } else if (type == 'Playstate' && data is Map) {
        final cmdStr = (data['Command'] ?? '').toString();
        final ticks = data['SeekPositionTicks'] is num ? (data['SeekPositionTicks'] as num).toInt() : null;
        if (cmdStr.isNotEmpty) {
          final cmd = SyncPlayCommand(
            command: cmdStr,
            positionTicks: ticks,
          );
          state = state.copyWith(lastCommand: () => cmd);
        }
        refreshGroups();
      } else if (type == 'Sessions' ||
          type == 'PlaybackStart' ||
          type == 'PlaybackStopped') {
        refreshGroups();
      }
    } catch (e) {
      debugPrint('Error processing SyncPlay message: $e');
    }
  }

  /// Refreshes available SyncPlay groups and determines active group
  Future<void> refreshGroups() async {
    final client = _client;
    if (client == null) return;

    try {
      final groups = await client.syncPlayList();
      final sessions = await client.sessions();
      SyncPlayGroup? currentGroup;

      // Enrich groups with playing media from active sessions
      final enrichedGroups = groups.map((g) {
        Map<String, dynamic>? activeSession;
        for (final s in sessions) {
          final nowPlaying = s['NowPlayingItem'];
          if (nowPlaying == null) continue;

          final sGroupId = (s['SyncPlayGroupId'] ?? '').toString();
          final sUserId = (s['UserId'] ?? '').toString();
          final sUserName = (s['UserName'] ?? '').toString().toLowerCase();
          final isGroupMatch = sGroupId.isNotEmpty && sGroupId.toLowerCase() == g.groupId.toLowerCase();
          final isParticipantMatch = g.participants.any((p) => p.userId.toLowerCase() == sUserId.toLowerCase());
          final isParticipantNameMatch = sUserName.isNotEmpty &&
              g.participants.any((p) => p.userName.toLowerCase() == sUserName);

          if (isGroupMatch || isParticipantMatch || isParticipantNameMatch) {
            activeSession = s;
            break;
          }
        }

        if (activeSession != null) {
          final nowPlaying = activeSession['NowPlayingItem'] as Map?;
          final playState = activeSession['PlayState'] as Map?;
          final itemId = nowPlaying?['Id']?.toString();
          final itemName = nowPlaying?['Name']?.toString();
          final posTicks = playState?['PositionTicks'] is num ? (playState!['PositionTicks'] as num).toInt() : null;

          return SyncPlayGroup(
            groupId: g.groupId,
            groupName: g.groupName,
            state: g.state,
            participants: g.participants,
            playingItemId: itemId ?? g.playingItemId,
            playingItemName: itemName ?? g.playingItemName,
            positionTicks: posTicks ?? g.positionTicks,
          );
        }

        // If no active session found right now, preserve any previously known playing item
        final prev = state.availableGroups.cast<SyncPlayGroup?>().firstWhere(
              (eg) => eg?.groupId == g.groupId,
              orElse: () => null,
            );
        if (prev != null && (prev.playingItemId != null || prev.playingItemName != null)) {
          return SyncPlayGroup(
            groupId: g.groupId,
            groupName: g.groupName,
            state: g.state,
            participants: g.participants,
            playingItemId: prev.playingItemId,
            playingItemName: prev.playingItemName,
            positionTicks: prev.positionTicks,
          );
        }

        return g;
      }).toList();

      // Determine active group for THIS DEVICE
      if (!_explicitlyLeft) {
        // If _joinedGroupId is not set yet, check if THIS DEVICE's session is already registered in a group on the server
        if (_joinedGroupId == null) {
          final thisSession = sessions.cast<Map<String, dynamic>?>().firstWhere(
                (s) => s != null && (s['DeviceId']?.toString() == client.deviceId),
                orElse: () => null,
              );
          final serverGroupId = thisSession?['SyncPlayGroupId']?.toString();
          if (serverGroupId != null && serverGroupId.isNotEmpty) {
            _joinedGroupId = serverGroupId;
          }
        }

        if (_joinedGroupId != null) {
          currentGroup = enrichedGroups.cast<SyncPlayGroup?>().firstWhere(
                (g) => g?.groupId == _joinedGroupId,
                orElse: () => null,
              );
          if (currentGroup == null) {
            // Group no longer exists on server
            _joinedGroupId = null;
          }
        }
      }

      if (_ws == null && currentGroup != null) {
        final prevGroup = state.activeGroup;
        if (prevGroup != null && prevGroup.groupId == currentGroup.groupId) {
          if (currentGroup.state.toLowerCase() != prevGroup.state.toLowerCase()) {
            final isPlaying = currentGroup.state.toLowerCase() == 'playing';
            final cmd = SyncPlayCommand(
              command: isPlaying ? 'Unpause' : 'Pause',
              positionTicks: currentGroup.positionTicks,
              playlistItemId: currentGroup.playingItemId,
            );
            state = state.copyWith(lastCommand: () => cmd);
          } else if (currentGroup.positionTicks != null &&
              prevGroup.positionTicks != null &&
              (currentGroup.positionTicks! - prevGroup.positionTicks!).abs() > 40000000) {
            final cmd = SyncPlayCommand(
              command: 'Seek',
              positionTicks: currentGroup.positionTicks,
              playlistItemId: currentGroup.playingItemId,
            );
            state = state.copyWith(lastCommand: () => cmd);
          }
        }
      }

      state = state.copyWith(
        availableGroups: enrichedGroups,
        activeGroup: () => currentGroup,
      );
    } catch (e) {
      // Don't overwrite existing groups on network glitch
    }
  }

  Future<bool> createGroup(String groupName) async {
    final client = _client;
    if (client == null) return false;

    _explicitlyLeft = false;
    state = state.copyWith(isLoading: true, error: () => null);
    try {
      final newGroup = await client.syncPlayNew(groupName: groupName.trim());
      if (newGroup != null) {
        _joinedGroupId = newGroup.groupId;
      }
      await refreshGroups();
      if (_joinedGroupId == null) {
        final matching = state.availableGroups.cast<SyncPlayGroup?>().firstWhere(
              (g) => g?.groupName.toLowerCase() == groupName.trim().toLowerCase(),
              orElse: () => null,
            );
        if (matching != null) {
          _joinedGroupId = matching.groupId;
          state = state.copyWith(activeGroup: () => matching);
        }
      }
      state = state.copyWith(isLoading: false);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: () => 'Failed to create group: $e');
      return false;
    }
  }

  Future<bool> joinGroup(String groupId) async {
    final client = _client;
    if (client == null) return false;

    _explicitlyLeft = false;
    _joinedGroupId = groupId;
    state = state.copyWith(isLoading: true, error: () => null);
    try {
      await client.syncPlayJoin(groupId);
      await refreshGroups();
      state = state.copyWith(isLoading: false);
      return true;
    } catch (e) {
      _joinedGroupId = null;
      state = state.copyWith(isLoading: false, error: () => 'Failed to join group: $e');
      return false;
    }
  }

  Future<void> leaveGroup() async {
    final client = _client;
    if (client == null) return;

    _explicitlyLeft = true;
    _joinedGroupId = null;
    state = state.copyWith(
      isLoading: true,
      activeGroup: () => null,
      lastCommand: () => null,
    );

    try {
      await client.syncPlayLeave();
    } catch (e) {
      debugPrint('Error leaving group: $e');
    }

    await refreshGroups();
    state = state.copyWith(
      isLoading: false,
      activeGroup: () => null,
      lastCommand: () => null,
    );
  }

  Future<void> sendPlay() async {
    final client = _client;
    if (client == null || !state.isInGroup) return;
    await client.syncPlayUnpause();
  }

  Future<void> sendPause() async {
    final client = _client;
    if (client == null || !state.isInGroup) return;
    await client.syncPlayPause();
  }

  Future<void> sendSeek(Duration position) async {
    final client = _client;
    if (client == null || !state.isInGroup) return;
    final ticks = position.inMicroseconds * 10;
    await client.syncPlaySeek(ticks);
  }

  Future<void> sendBuffering(String itemId, Duration position, bool isPlaying) async {
    final client = _client;
    if (client == null || !state.isInGroup) return;
    final ticks = position.inMicroseconds * 10;
    final pId = _mediaToPlaylistMap[itemId] ??
        state.activeGroup?.playlistItemId ??
        '00000000-0000-0000-0000-000000000000';
    await client.syncPlayBuffering(pId, ticks, isPlaying);
  }

  Future<void> sendReady(Duration position, bool isPlaying, {String? itemId}) async {
    final client = _client;
    if (client == null || !state.isInGroup) return;
    final ticks = position.inMicroseconds * 10;
    final pId = (itemId != null ? _mediaToPlaylistMap[itemId] : null) ??
        state.activeGroup?.playlistItemId ??
        '00000000-0000-0000-0000-000000000000';
    await client.syncPlayReady(ticks, isPlaying, playlistItemId: pId);
  }

  Future<void> sendPing([int? pingMs]) async {
    final client = _client;
    if (client == null || !state.isInGroup) return;
    try {
      await client.syncPlayPing(pingMs ?? 50);
    } catch (_) {}
  }

  Future<void> setPlaylistItem(String itemId, {Duration start = Duration.zero}) async {
    final client = _client;
    if (client == null || !state.isInGroup) return;
    final ticks = start.inMicroseconds * 10;
    // Broadcast new queue to server so browser/web/mobile/TV clients start streaming if not already playing!
    if (state.activeGroup?.playingItemId != itemId) {
      try {
        await client.syncPlaySetNewQueue([itemId], startPositionTicks: ticks);
      } catch (e) {
        debugPrint('SyncPlay SetNewQueue notice: $e');
      }
    }
    // Optimistically update activeGroup with this media itemId so UI and playback stay coordinated
    final ag = state.activeGroup;
    if (ag != null && ag.playingItemId != itemId) {
      state = state.copyWith(
        activeGroup: () => SyncPlayGroup(
          groupId: ag.groupId,
          groupName: ag.groupName,
          state: ag.state,
          participants: ag.participants,
          playingItemId: itemId,
          playlistItemId: ag.playlistItemId,
          playingItemName: ag.playingItemName,
          positionTicks: ticks,
        ),
      );
    }
  }
}

final syncPlayProvider = NotifierProvider<SyncPlayNotifier, SyncPlayState>(SyncPlayNotifier.new);
