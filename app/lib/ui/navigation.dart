import 'dart:async';

import 'package:flutter/material.dart';

import '../core/media_kit_init.dart';
import '../core/models.dart';
import 'screens/details_screen.dart';
import 'screens/library_screen.dart';
import 'screens/music_player_screen.dart';
import 'screens/person_screen.dart';
import 'screens/player_screen.dart';

Route<T> _route<T>(Widget w) => PageRouteBuilder<T>(
      pageBuilder: (_, _, _) => w,
      transitionDuration: const Duration(milliseconds: 250),
      transitionsBuilder: (_, a, _, child) => FadeTransition(
        opacity: a,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.03), end: Offset.zero)
              .animate(CurvedAnimation(parent: a, curve: Curves.easeOut)),
          child: child,
        ),
      ),
    );

void openItem(BuildContext context, BaseItem item) {
  final nav = Navigator.of(context);
  if (item.isAudio) {
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(builder: (_) => MusicPlayerScreen(item: item)),
    );
  } else if (item.isCollectionFolder ||
      item.type == 'BoxSet' ||
      item.type == 'Folder' ||
      item.type == 'Playlist' ||
      item.type == 'MusicAlbum' ||
      item.type == 'MusicArtist') {
    nav.push(_route(LibraryScreen(parentId: item.id, title: item.name, collectionType: item.collectionType)));
  } else if (item.type == 'Person') {
    nav.push(_route(PersonScreen(
      personId: item.id,
      personName: item.name,
      primaryImageTag: item.imageTags['Primary'],
    )));
  } else if (item.isSeason && item.seriesId != null) {
    nav.push(_route(DetailsScreen(itemId: item.seriesId!, initialSeasonId: item.id)));
  } else {
    nav.push(_route(DetailsScreen(itemId: item.id)));
  }
}

void openPerson(
  BuildContext context, {
  required String personId,
  required String personName,
  String? primaryImageTag,
}) {
  Navigator.of(context).push(_route(PersonScreen(
    personId: personId,
    personName: personName,
    primaryImageTag: primaryImageTag,
  )));
}

void openLibrary(
  BuildContext context, {
  String? parentId,
  required String title,
  String? genre,
  String? collectionType,
  String? includeItemTypes,
}) {
  Navigator.of(context).push(_route(LibraryScreen(
    parentId: parentId,
    title: title,
    genre: genre,
    collectionType: collectionType,
    includeItemTypes: includeItemTypes,
  )));
}

Future<int?> openPlayer(
  BuildContext context, {
  required BaseItem item,
  String? mediaSourceId,
  int? audioIndex,
  int? subtitleIndex,
  int? startTicks,
}) async {
  await ensureMediaKitReady();
  if (!context.mounted) return null;

  if (item.isAudio) {
    unawaited(Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(builder: (_) => MusicPlayerScreen(item: item)),
    ));
    return null;
  }
  return Navigator.of(context, rootNavigator: true).push<int>(MaterialPageRoute(
    builder: (_) => PlayerScreen(
      item: item,
      mediaSourceId: mediaSourceId,
      audioIndex: audioIndex,
      subtitleIndex: subtitleIndex,
      startTicks: startTicks,
    ),
  ));
}
