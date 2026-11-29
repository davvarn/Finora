# JellyEnhanced server config contract

The companion Jellyfin plugin exposes:

| Method | Path | Auth | Purpose |
|---|---|---|---|
| GET | `/JellyEnhanced/Config` | any logged-in user (`X-Emby-Token` / `Authorization: MediaBrowser Token="..."`) | App reads the admin-defined config |
| GET | `/JellyEnhanced/Ping` | anonymous | Lets the app detect the plugin is installed (`{"installed":true,"version":"x.y.z"}`) |

The app polls `/JellyEnhanced/Config` on startup and every time it resumes. If the plugin is
missing (404) the app falls back to the built-in defaults below.

## JSON shape (camelCase)

```json
{
  "configVersion": 1,
  "revision": 1739000000,
  "branding": {
    "appName": "JellyEnhanced",
    "accentColor": "#E50914",
    "logoUrl": "",
    "loginBackdropUrl": ""
  },
  "home": {
    "showHero": true,
    "heroSource": "latest",
    "heroCollectionId": "",
    "heroItemCount": 6,
    "rows": [
      { "id": "r1", "type": "continueWatching", "title": "Continue Watching", "enabled": true, "libraryId": "", "collectionId": "", "genre": "", "limit": 20 },
      { "id": "r2", "type": "nextUp",           "title": "Next Up",           "enabled": true, "libraryId": "", "collectionId": "", "genre": "", "limit": 20 },
      { "id": "r3", "type": "libraries",        "title": "My Libraries",      "enabled": true, "libraryId": "", "collectionId": "", "genre": "", "limit": 20 },
      { "id": "r4", "type": "latestPerLibrary", "title": "Recently Added",    "enabled": true, "libraryId": "", "collectionId": "", "genre": "", "limit": 20 }
    ]
  },
  "playback": {
    "subtitleMode": "default",
    "preferredAudioLanguage": "",
    "preferredSubtitleLanguage": "",
    "autoPlayNextEpisode": true,
    "nextEpisodeCountdownSeconds": 10,
    "maxStreamingBitrateMbps": 0,
    "showSkipIntro": true
  },
  "features": {
    "allowUserOverrides": true,
    "showRatings": true,
    "showTrailers": true,
    "showCastAndCrew": true
  },
  "announcement": {
    "enabled": false,
    "id": "",
    "title": "",
    "message": "",
    "imageUrl": ""
  }
}
```

### Enumerations

* `home.heroSource`: `latest` | `resume` | `collection` | `random` | `favorites`
* `home.rows[].type`:
  `continueWatching` | `nextUp` | `libraries` | `latestPerLibrary` | `latest` (needs `libraryId`) |
  `collection` (needs `collectionId`) | `genre` (needs `genre`) | `favorites` | `topRated` | `random`
* `playback.subtitleMode`: `default` | `always` | `onlyForced` | `none` | `smart`
* `maxStreamingBitrateMbps`: `0` = unlimited.

`revision` changes every time the admin saves; the app uses it to know when to refresh and to show
`announcement` once per `announcement.id` (Netflix-style “What's new” sheet).
