# JellyEnhanced Jellyfin Server Plugin

This companion plugin enables server-driven configuration, customization, and subtitle synchronization for **JellyEnhanced** (Android & Android TV client).

## Features
- **Dynamic Netflix/Plex Styling**: Admin can set client app title, custom header logo, and branding accent color.
- **Configurable Home Rows**: Define billboard hero items, order, limit, and content row types (Continue Watching, Next Up, Per-Library Recent, Favorites, Top Rated, Random).
- **Plex-style Subtitle Profiles**: Server-wide subtitle defaults (`default`, `always`, `smart`, `onlyForced`, `none`) and language preferences synced directly to all clients.
- **Netflix-Style "What's New" Announcements**: Broadcast popup announcements to all connected users.
- **Admin Lock & Policies**: Toggle whether users can override server playback defaults or must strictly follow admin policy.

## Building and Installing

### 1. Build
From the `server-plugin/Jellyfin.Plugin.JellyEnhanced` directory:
```bash
dotnet publish -c Release -f net8.0
```

### 2. Install to Jellyfin
Copy the published DLL and dependencies from:
`bin/Release/net8.0/publish/`

into your Jellyfin plugins directory:
- **Linux / Docker**: `/config/plugins/JellyEnhanced/`
- **Windows**: `%ProgramData%\Jellyfin\Server\plugins\JellyEnhanced\`

Then restart your Jellyfin server.

### 3. Configure
Navigate to **Jellyfin Dashboard** → **Plugins** → **JellyEnhanced**.
From here you can customize all branding colors, rows, subtitle policies, and broadcast announcements.
