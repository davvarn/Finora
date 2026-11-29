import 'package:flutter_test/flutter_test.dart';
import 'package:jelly_enhanced/core/server_config.dart';

void main() {
  test('Branding and configuration parsing works with defaults', () {
    const config = EnhancedConfig();
    expect(config.branding.appName, 'JellyEnhanced for Jellyfin');
    expect(config.branding.accentColor, '#E50914');
    expect(config.home.rows.length, 3);
    expect(config.playback.subtitleMode, 'default');
    expect(config.features.allowUserOverrides, true);
  });
}
