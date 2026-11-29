import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/discovery.dart';
import '../../core/jellyfin_client.dart';
import '../../core/localization.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../widgets/cards.dart';
import '../widgets/finora_logo.dart';
import '../widgets/images.dart';
import '../widgets/tv_keyboard.dart';

class _AuthScaffold extends StatelessWidget {
  const _AuthScaffold({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1B0B12), Color(0xFF0B0B0F), Color(0xFF0B1220)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 520), child: child),
            ),
          ),
        ),
      ),
    );
  }
}

class _Logo extends ConsumerWidget {
  const _Logo();
  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(children: [
        FinoraLogo(
          size: 88,
          glowColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.35),
          glowRadius: 28,
        ),
        const SizedBox(height: 14),
        Text(ref.watch(appDisplayNameProvider),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w900)),
        const SizedBox(height: 28),
      ]);
}

// ---------------------------------------------------------------- Server

class ConnectScreen extends ConsumerStatefulWidget {
  const ConnectScreen({super.key});
  @override
  ConsumerState<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends ConsumerState<ConnectScreen> {
  final _ctrl = TextEditingController();
  final _focusNode = FocusNode();
  bool _busy = false;
  String? _error;

  bool _discovering = true;
  List<DiscoveredServer> _discoveredServers = [];

  @override
  void initState() {
    super.initState();
    _startDiscovery();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _startDiscovery() async {
    setState(() {
      _discovering = true;
      _error = null;
    });

    final found = await JellyfinDiscovery.discover(
      timeout: const Duration(seconds: 4),
      onFound: (server) {
        if (mounted) {
          setState(() {
            if (!_discoveredServers.contains(server)) {
              _discoveredServers.add(server);
              if (_ctrl.text.isEmpty) {
                _ctrl.text = server.address;
              }
            }
          });
        }
      },
    );
    if (mounted) {
      setState(() {
        _discoveredServers = found;
        _discovering = false;
        if (found.isNotEmpty && _ctrl.text.isEmpty) {
          _ctrl.text = found.first.address;
        }
      });
    }
  }

  Future<void> _connectTo(String rawUrl, {List<String>? candidates}) async {
    final candidateSet = <String>{};
    void addCandidate(String? u) {
      if (u == null) return;
      final t = u.trim();
      if (t.isEmpty) return;
      final n = JellyfinClient.normalizeUrl(t);
      if (n.isNotEmpty) candidateSet.add(n);

      try {
        final parsed = Uri.parse(n);
        final host = parsed.host;
        final hasPort = parsed.hasPort;
        final isIp = RegExp(r'^\d+\.\d+\.\d+\.\d+$').hasMatch(host);

        // If domain has 8096, also try standard https without port for Cloudflare
        if (!isIp && host != 'localhost' && hasPort && (parsed.port == 8096 || parsed.port == 8920)) {
          candidateSet.add('https://$host');
          candidateSet.add('http://$host');
        }

        // Add alternate scheme
        if (parsed.scheme == 'http') {
          candidateSet.add('https://$host${hasPort ? ':${parsed.port}' : ''}');
        } else if (parsed.scheme == 'https') {
          candidateSet.add('http://$host${hasPort ? ':${parsed.port}' : ''}');
        }
      } catch (_) {}
    }

    addCandidate(rawUrl);
    if (candidates != null) {
      for (final c in candidates) {
        addCandidate(c);
      }
    }

    if (candidateSet.isEmpty) {
      if (mounted) {
        setState(() {
          _error = 'Please enter a Jellyfin server address (e.g. http://192.168.1.100:8096)';
        });
      }
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    final env = ref.read(appEnvProvider);
    final urls = candidateSet.toList();

    // Fast parallel probe: test all candidates concurrently
    final completer = Completer<({String url, Map<String, dynamic> info})>();
    var pending = urls.length;

    for (final testUrl in urls) {
      final c = JellyfinClient(
        baseUrl: testUrl,
        deviceId: env.deviceId,
        deviceName: env.deviceName,
        appVersion: env.appVersion,
      );
      c.publicSystemInfo(timeout: const Duration(seconds: 3)).then((info) {
        if (!completer.isCompleted) {
          completer.complete((url: testUrl, info: info));
        }
      }).catchError((_) {
        pending--;
        if (pending == 0 && !completer.isCompleted) {
          completer.completeError('All failed');
        }
      });
    }

    try {
      final winner = await completer.future;
      if (mounted) {
        setState(() => _busy = false);
        ref.read(sessionProvider.notifier).setServer(winner.url, winner.info['ServerName'] as String?);
      }
      return;
    } catch (_) {}

    // Fallback sequential
    String? lastError;
    for (final testUrl in urls) {
      final c = JellyfinClient(
        baseUrl: testUrl,
        deviceId: env.deviceId,
        deviceName: env.deviceName,
        appVersion: env.appVersion,
      );
      try {
        final info = await c.publicSystemInfo(timeout: const Duration(seconds: 4));
        if (mounted) {
          setState(() => _busy = false);
          ref.read(sessionProvider.notifier).setServer(testUrl, info['ServerName'] as String?);
        }
        return;
      } catch (e) {
        lastError = '$testUrl (${serverErrorMessage(e)})';
      }
    }

    if (mounted) {
      setState(() {
        _busy = false;
        _error = 'Could not reach server.\nTried: ${urls.join(", ")}\n$lastError';
      });
    }
  }

  Future<void> _showVirtualKeypad() async {
    final res = await TvKeyboardDialog.show(
      context,
      title: 'Enter Server Address',
      initialValue: _ctrl.text,
      hintText: 'https://jellyfin.example.com or 192.168.1.100:8096',
      isUrl: true,
    );
    if (res != null && res.trim().isNotEmpty) {
      _ctrl.text = res.trim();
      _connectTo(_ctrl.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final isTv = ref.watch(appEnvProvider).isTv;

    return _AuthScaffold(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const _Logo(),
        Text(
          'Connect to Jellyfin',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        const Text(
          'Select a local server or enter address manually',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white60, fontSize: 14),
        ),
        const SizedBox(height: 24),

        // ---------------- Local Server Discovery
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF16161D),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.wifi_tethering, color: accent, size: 20),
                  const SizedBox(width: 8),
                  const Text('Local Servers', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                  const Spacer(),
                  if (_discovering)
                    const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  else
                    IconButton(
                      icon: const Icon(Icons.refresh, size: 20),
                      tooltip: 'Scan for servers',
                      onPressed: _startDiscovery,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (_discovering && _discoveredServers.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: Text('Scanning local network for Jellyfin servers...',
                        style: TextStyle(color: Colors.white54, fontSize: 13)),
                  ),
                )
              else if (_discoveredServers.isNotEmpty)
                Column(
                  children: [
                    for (var i = 0; i < _discoveredServers.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: FocusableCard(
                          autofocus: i == 0,
                          borderRadius: 8,
                          onTap: _busy
                              ? null
                              : () => _connectTo(
                                    _discoveredServers[i].candidateUrls.first,
                                    candidates: _discoveredServers[i].candidateUrls,
                                  ),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.04),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.tv, color: accent, size: 24),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(_discoveredServers[i].name,
                                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                                      Text(
                                        _discoveredServers[i].cloudflareUrl != null
                                            ? '${_discoveredServers[i].address}  •  ${_discoveredServers[i].cloudflareUrl}'
                                            : _discoveredServers[i].address,
                                        style: const TextStyle(color: Colors.white60, fontSize: 13),
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(Icons.arrow_forward_ios, size: 14, color: Colors.white54),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                )
              else
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text('No local servers responded. Enter address below.',
                      style: TextStyle(color: Colors.white54, fontSize: 13)),
                ),
            ],
          ),
        ),

        const SizedBox(height: 20),
        const Center(child: Text('— OR ENTER MANUALLY —', style: TextStyle(color: Colors.white38, fontSize: 11, letterSpacing: 1.2))),
        const SizedBox(height: 16),

        // ---------------- Manual Entry Field
        TvNavigableField(
          focusNode: _focusNode,
          onEnterPressed: _showVirtualKeypad,
          child: TextField(
            controller: _ctrl,
            focusNode: _focusNode,
            keyboardType: TextInputType.text,
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => _connectTo(_ctrl.text),
            decoration: InputDecoration(
              labelText: 'Server address',
              hintText: 'http://192.168.1.100:8096',
              prefixIcon: const Icon(Icons.dns_outlined),
              suffixIcon: isTv
                  ? IconButton(
                      focusNode: FocusNode(skipTraversal: true, canRequestFocus: false),
                      icon: const Icon(Icons.keyboard),
                      tooltip: 'Open TV Keyboard',
                      onPressed: _showVirtualKeypad,
                    )
                  : null,
            ),
          ),
        ),

        if (isTv) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _showVirtualKeypad,
            icon: const Icon(Icons.keyboard_alt_outlined),
            label: const Text('Open On-Screen TV Keyboard'),
          ),
        ],

        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],

        const SizedBox(height: 20),
        FilledButton(
          onPressed: _busy ? null : () => _connectTo(_ctrl.text),
          child: _busy
              ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Connect'),
        ),

        if (kDebugMode) ...[
          const SizedBox(height: 20),
          _DebugDemoModeCard(
            onActivate: () {
              ref.read(sessionProvider.notifier).enterDemoMode();
              if (Navigator.of(context).canPop()) {
                Navigator.of(context).popUntil((r) => r.isFirst);
              }
            },
          ),
        ],
      ]),
    );
  }
}

// ---------------------------------------------------------------- Login

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _user = TextEditingController();
  final _pass = TextEditingController();
  final _userFocus = FocusNode();
  final _passFocus = FocusNode();
  bool _busy = false;
  String? _error;
  List<PublicUser> _users = [];
  bool _qcEnabled = false;
  String? _qcCode;
  Timer? _qcTimer;

  @override
  void initState() {
    super.initState();
    final c = ref.read(clientProvider)!;
    c.publicUsers().then((u) => mounted ? setState(() => _users = u) : null).catchError((_) => null);
    c.quickConnectEnabled().then((v) => mounted ? setState(() => _qcEnabled = v) : null);
  }

  @override
  void dispose() {
    _qcTimer?.cancel();
    _user.dispose();
    _pass.dispose();
    _userFocus.dispose();
    _passFocus.dispose();
    super.dispose();
  }

  Future<void> _finish(JellyfinClient c) async {
    final me = await c.currentUser();
    ref.read(sessionProvider.notifier).setUser(
      token: c.token!,
      userId: c.userId!,
      userName: me['Name'] ?? '',
      imageTag: me['PrimaryImageTag'] as String?,
      hasPassword: me['HasPassword'] != false,
    );
    if (mounted && Navigator.canPop(context)) {
      Navigator.pop(context);
    }
  }

  Future<void> _login() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final c = ref.read(clientProvider)!;
    try {
      await c.authenticate(_user.text.trim(), _pass.text);
      await _finish(c);
    } catch (e) {
      if (mounted) {
        setState(() => _error = isServerOffline(e)
            ? 'Server is offline or unreachable'
            : 'Wrong username or password');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _quickConnect() async {
    final c = ref.read(clientProvider)!;
    try {
      final r = await c.quickConnectInitiate();
      final secret = r['Secret'] as String;
      setState(() => _qcCode = r['Code'] as String?);
      _qcTimer?.cancel();
      _qcTimer = Timer.periodic(const Duration(seconds: 3), (t) async {
        try {
          if (await c.quickConnectPoll(secret)) {
            t.cancel();
            await c.quickConnectAuthenticate(secret);
            await _finish(c);
          }
        } catch (_) {}
      });
    } catch (e) {
      setState(() => _error = 'Quick Connect failed');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final c = ref.watch(clientProvider)!;
    final isTv = ref.watch(appEnvProvider).isTv;
    return _AuthScaffold(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const _Logo(),
        Text('Sign in to ${s.serverName ?? s.serverUrl}',
            textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 20),
        if (_users.isNotEmpty) ...[
          SizedBox(
            height: 110,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final u in _users)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: FocusableCard(
                      borderRadius: 12,
                      focusScale: 1.08,
                      onTap: () {
                        _user.text = u.name;
                        if (!u.hasPassword) {
                          _pass.clear();
                          _login();
                        } else {
                          _passFocus.requestFocus();
                          SystemChannels.textInput.invokeMethod('TextInput.show');
                        }
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Column(children: [
                          ClipOval(
                            child: SizedBox(
                              width: 60,
                              height: 60,
                              child: u.primaryImageTag == null
                                  ? Container(
                                      color: Theme.of(context).colorScheme.primary,
                                      alignment: Alignment.center,
                                      child: Text(u.name.isEmpty ? '?' : u.name[0].toUpperCase(),
                                          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
                                    )
                                  : NetImage(c.userImageUrl(u.id, u.primaryImageTag)),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(u.name, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                        ]),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        TvNavigableField(
          focusNode: _userFocus,
          onEnterPressed: () async {
            final val = await TvKeyboardDialog.show(
              context,
              title: 'Enter Username',
              initialValue: _user.text,
            );
            if (val != null) setState(() => _user.text = val);
          },
          child: TextField(
            controller: _user,
            focusNode: _userFocus,
            autofocus: _users.isEmpty,
            keyboardType: TextInputType.text,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: 'Username',
              prefixIcon: const Icon(Icons.person_outline),
              suffixIcon: isTv
                  ? IconButton(
                      focusNode: FocusNode(skipTraversal: true, canRequestFocus: false),
                      icon: const Icon(Icons.keyboard),
                      tooltip: 'Open TV Keyboard',
                      onPressed: () async {
                        final val = await TvKeyboardDialog.show(
                          context,
                          title: 'Enter Username',
                          initialValue: _user.text,
                        );
                        if (val != null) setState(() => _user.text = val);
                      },
                    )
                  : null,
            ),
            onSubmitted: (_) {
              _passFocus.requestFocus();
            },
          ),
        ),
        const SizedBox(height: 12),
        TvNavigableField(
          focusNode: _passFocus,
          onEnterPressed: () async {
            final val = await TvKeyboardDialog.show(
              context,
              title: 'Enter Password',
              initialValue: _pass.text,
              isPassword: true,
            );
            if (val != null) setState(() => _pass.text = val);
          },
          child: TextField(
            controller: _pass,
            focusNode: _passFocus,
            obscureText: true,
            keyboardType: TextInputType.text,
            textInputAction: TextInputAction.go,
            decoration: InputDecoration(
              labelText: 'Password',
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: isTv
                  ? IconButton(
                      focusNode: FocusNode(skipTraversal: true, canRequestFocus: false),
                      icon: const Icon(Icons.keyboard),
                      tooltip: 'Open TV Keyboard',
                      onPressed: () async {
                        final val = await TvKeyboardDialog.show(
                          context,
                          title: 'Enter Password',
                          initialValue: _pass.text,
                          isPassword: true,
                        );
                        if (val != null) setState(() => _pass.text = val);
                      },
                    )
                  : null,
            ),
            onSubmitted: (_) => _login(),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _busy ? null : _login,
          child: _busy
              ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Sign in'),
        ),
        if (_qcEnabled) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _quickConnect,
            icon: const Icon(Icons.qr_code_2),
            label: const Text('Use Quick Connect'),
          ),
          if (_qcCode != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Column(children: [
                const Text('Enter this code in another signed-in Jellyfin app\n(Settings → Quick Connect):',
                    textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
                const SizedBox(height: 8),
                SelectableText(_qcCode!,
                    style: Theme.of(context).textTheme.displaySmall?.copyWith(letterSpacing: 8, fontWeight: FontWeight.w800)),
              ]),
            ),
        ],
        const SizedBox(height: 12),
        TextButton(
          onPressed: () => ref.read(sessionProvider.notifier).changeServer(),
          child: const Text('Change server'),
        ),
        if (kDebugMode) ...[
          const SizedBox(height: 12),
          _DebugDemoModeCard(
            onActivate: () {
              ref.read(sessionProvider.notifier).enterDemoMode();
              if (Navigator.of(context).canPop()) {
                Navigator.of(context).popUntil((r) => r.isFirst);
              }
            },
          ),
        ],
      ]),
    );
  }
}

class _DebugDemoModeCard extends ConsumerWidget {
  const _DebugDemoModeCard({required this.onActivate});

  final VoidCallback onActivate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FocusableCard(
      borderRadius: 12,
      onTap: onActivate,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              Colors.amber.withValues(alpha: 0.14),
              Colors.deepPurple.withValues(alpha: 0.16),
            ],
          ),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.amberAccent.withValues(alpha: 0.45), width: 1.2),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.amberAccent.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.science_rounded, color: Colors.amberAccent, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(ref, 'demo_mode_title'),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                      color: Colors.amberAccent,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tr(ref, 'demo_mode_subtitle'),
                    style: const TextStyle(fontSize: 12, color: Colors.white70),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(Icons.arrow_forward_ios_rounded, size: 15, color: Colors.amberAccent),
          ],
        ),
      ),
    );
  }
}
