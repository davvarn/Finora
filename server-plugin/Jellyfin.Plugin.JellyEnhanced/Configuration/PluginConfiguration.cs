using System;
using System.Collections.Generic;
using System.Text.Json.Serialization;
using MediaBrowser.Model.Plugins;

namespace Jellyfin.Plugin.JellyEnhanced.Configuration
{
    public class BrandingConfig
    {
        [JsonPropertyName("appName")]
        public string AppName { get; set; } = "JellyEnhanced";

        [JsonPropertyName("accentColor")]
        public string AccentColor { get; set; } = "#E50914";

        [JsonPropertyName("logoUrl")]
        public string LogoUrl { get; set; } = "";

        [JsonPropertyName("loginBackdropUrl")]
        public string LoginBackdropUrl { get; set; } = "";
    }

    public class HomeRowConfig
    {
        [JsonPropertyName("id")]
        public string Id { get; set; } = "";

        [JsonPropertyName("type")]
        public string Type { get; set; } = "";

        [JsonPropertyName("title")]
        public string Title { get; set; } = "";

        [JsonPropertyName("enabled")]
        public bool Enabled { get; set; } = true;

        [JsonPropertyName("libraryId")]
        public string LibraryId { get; set; } = "";

        [JsonPropertyName("collectionId")]
        public string CollectionId { get; set; } = "";

        [JsonPropertyName("genre")]
        public string Genre { get; set; } = "";

        [JsonPropertyName("limit")]
        public int Limit { get; set; } = 20;
    }

    public class HomeConfig
    {
        [JsonPropertyName("showHero")]
        public bool ShowHero { get; set; } = true;

        [JsonPropertyName("heroSource")]
        public string HeroSource { get; set; } = "latest";

        [JsonPropertyName("heroCollectionId")]
        public string HeroCollectionId { get; set; } = "";

        [JsonPropertyName("heroItemCount")]
        public int HeroItemCount { get; set; } = 6;

        [JsonPropertyName("rows")]
        public List<HomeRowConfig> Rows { get; set; } = new();

        public static List<HomeRowConfig> CreateDefaultRows() => new()
        {
            new() { Id = "r1", Type = "continueWatching", Title = "Continue Watching", Enabled = true, Limit = 20 },
            new() { Id = "r2", Type = "nextUp", Title = "Next Up", Enabled = true, Limit = 20 },
            new() { Id = "r3", Type = "libraries", Title = "My Libraries", Enabled = true, Limit = 20 },
            new() { Id = "r4", Type = "latestPerLibrary", Title = "Recently Added", Enabled = true, Limit = 20 }
        };

        public void NormalizeRows()
        {
            if (Rows == null || Rows.Count == 0)
            {
                Rows = CreateDefaultRows();
                return;
            }
            var singletonTypes = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
            {
                "continueWatching", "nextUp", "libraries", "latestPerLibrary", "favorites"
            };
            var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            var clean = new List<HomeRowConfig>();
            foreach (var r in Rows)
            {
                if (r == null || string.IsNullOrWhiteSpace(r.Type)) continue;
                var key = singletonTypes.Contains(r.Type)
                    ? $"s:{r.Type}"
                    : $"r:{r.Type}|{r.LibraryId}|{r.CollectionId}|{r.Genre}|{r.Title}";
                if (seen.Add(key))
                {
                    clean.Add(r);
                }
            }
            Rows = clean.Count > 0 ? clean : CreateDefaultRows();
        }
    }

    public class PlaybackConfig
    {
        [JsonPropertyName("subtitleMode")]
        public string SubtitleMode { get; set; } = "default";

        [JsonPropertyName("preferredAudioLanguage")]
        public string PreferredAudioLanguage { get; set; } = "";

        [JsonPropertyName("preferredSubtitleLanguage")]
        public string PreferredSubtitleLanguage { get; set; } = "";

        [JsonPropertyName("autoPlayNextEpisode")]
        public bool AutoPlayNextEpisode { get; set; } = true;

        [JsonPropertyName("nextEpisodeCountdownSeconds")]
        public int NextEpisodeCountdownSeconds { get; set; } = 10;

        [JsonPropertyName("maxStreamingBitrateMbps")]
        public int MaxStreamingBitrateMbps { get; set; } = 0;

        [JsonPropertyName("showSkipIntro")]
        public bool ShowSkipIntro { get; set; } = true;
    }

    public class FeaturesConfig
    {
        [JsonPropertyName("allowUserOverrides")]
        public bool AllowUserOverrides { get; set; } = true;

        [JsonPropertyName("showRatings")]
        public bool ShowRatings { get; set; } = true;

        [JsonPropertyName("showTrailers")]
        public bool ShowTrailers { get; set; } = true;

        [JsonPropertyName("showCastAndCrew")]
        public bool ShowCastAndCrew { get; set; } = true;
    }

    public class AnnouncementConfig
    {
        [JsonPropertyName("enabled")]
        public bool Enabled { get; set; } = false;

        [JsonPropertyName("id")]
        public string Id { get; set; } = "";

        [JsonPropertyName("title")]
        public string Title { get; set; } = "";

        [JsonPropertyName("message")]
        public string Message { get; set; } = "";

        [JsonPropertyName("imageUrl")]
        public string ImageUrl { get; set; } = "";
    }

    public class PluginConfiguration : BasePluginConfiguration
    {
        [JsonPropertyName("configVersion")]
        public int ConfigVersion { get; set; } = 1;

        [JsonPropertyName("revision")]
        public long Revision { get; set; } = DateTimeOffset.UtcNow.ToUnixTimeSeconds();

        [JsonPropertyName("branding")]
        public BrandingConfig Branding { get; set; } = new();

        [JsonPropertyName("home")]
        public HomeConfig Home { get; set; } = new();

        [JsonPropertyName("playback")]
        public PlaybackConfig Playback { get; set; } = new();

        [JsonPropertyName("features")]
        public FeaturesConfig Features { get; set; } = new();

        [JsonPropertyName("announcement")]
        public AnnouncementConfig Announcement { get; set; } = new();

        public void TouchRevision()
        {
            Revision = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        }
    }
}
