import 'package:flutter_test/flutter_test.dart';
import 'package:jelly_enhanced/core/models.dart';
import 'package:jelly_enhanced/core/syncplay.dart';

void main() {
  group('SyncPlay Models & State', () {
    test('SyncPlayUser parses from string and map', () {
      final u1 = SyncPlayUser.fromJson('Alice');
      expect(u1.userName, 'Alice');
      expect(u1.userId, 'Alice');

      final u2 = SyncPlayUser.fromJson({'UserId': 'u123', 'UserName': 'Bob'});
      expect(u2.userId, 'u123');
      expect(u2.userName, 'Bob');
    });

    test('SyncPlayGroup parses json correctly', () {
      final json = {
        'GroupId': 'g-456',
        'GroupName': 'Friday Night Movie',
        'State': 'Playing',
        'Participants': [
          {'UserId': 'u1', 'UserName': 'David'},
          'Alice',
        ],
        'PlayingItemId': 'item-789',
        'PlayingItemName': 'Inception',
        'PositionTicks': 12340000000,
      };

      final group = SyncPlayGroup.fromJson(json);
      expect(group.groupId, 'g-456');
      expect(group.groupName, 'Friday Night Movie');
      expect(group.state, 'Playing');
      expect(group.participants.length, 2);
      expect(group.participants[0].userName, 'David');
      expect(group.participants[1].userName, 'Alice');
      expect(group.playingItemId, 'item-789');
      expect(group.playingItemName, 'Inception');
      expect(group.positionTicks, 12340000000);
    });

    test('SyncPlayCommand parses commands and timestamps', () {
      final cmdJson = {
        'Command': 'Pause',
        'PositionTicks': 50000000,
        'When': '2026-10-11T20:00:00.000Z',
        'PlaylistItemId': 'queue-item-guid',
        'ItemId': 'media-item-guid',
      };

      final cmd = SyncPlayCommand.fromJson(cmdJson);
      expect(cmd.command, 'Pause');
      expect(cmd.positionTicks, 50000000);
      expect(cmd.playlistItemId, 'queue-item-guid');
      expect(cmd.mediaItemId, 'media-item-guid');
      expect(cmd.when.isUtc, true);
    });

    test('SyncPlayCommand normalizes integer enums and lowercase strings', () {
      expect(SyncPlayCommand.fromJson({'Command': 0}).command, 'Unpause');
      expect(SyncPlayCommand.fromJson({'Command': '0'}).command, 'Unpause');
      expect(SyncPlayCommand.fromJson({'Command': 'unpause'}).command, 'Unpause');
      expect(SyncPlayCommand.fromJson({'Command': 1}).command, 'Pause');
      expect(SyncPlayCommand.fromJson({'Command': 'pause'}).command, 'Pause');
      expect(SyncPlayCommand.fromJson({'Command': 2}).command, 'Stop');
      expect(SyncPlayCommand.fromJson({'Command': 3}).command, 'Seek');
      expect(SyncPlayCommand.fromJson({'Command': 'seek'}).command, 'Seek');
    });

    test('SyncPlayState handles active group and copyWith', () {
      const state1 = SyncPlayState();
      expect(state1.isInGroup, false);
      expect(state1.activeGroupId, null);

      final group = SyncPlayGroup(groupId: 'grp-1', groupName: 'Test Room');
      final state2 = state1.copyWith(
        activeGroup: () => group,
        isConnected: true,
      );

      expect(state2.isInGroup, true);
      expect(state2.activeGroupId, 'grp-1');
      expect(state2.isConnected, true);

      final state3 = state2.copyWith(activeGroup: () => null);
      expect(state3.isInGroup, false);
      expect(state3.activeGroupId, null);
    });
  });
}
