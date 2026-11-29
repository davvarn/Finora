import 'dart:async';
import 'dart:convert';
import 'dart:io';

class DiscoveredServer {
  final String address;
  final String resolvedAddress;
  final String? cloudflareUrl;
  final String rawAddress;
  final String senderIp;
  final String id;
  final String name;

  DiscoveredServer({
    required this.address,
    required this.resolvedAddress,
    this.cloudflareUrl,
    required this.rawAddress,
    required this.senderIp,
    required this.id,
    required this.name,
  });

  List<String> get candidateUrls {
    final list = <String>[];
    if (cloudflareUrl != null && cloudflareUrl!.isNotEmpty) {
      list.add(cloudflareUrl!);
    }
    if (!list.contains(address)) {
      list.add(address);
    }
    if (resolvedAddress.isNotEmpty && !list.contains(resolvedAddress)) {
      list.add(resolvedAddress);
    }
    if (rawAddress.isNotEmpty && !list.contains(rawAddress)) {
      list.add(rawAddress);
    }
    return list;
  }

  factory DiscoveredServer.fromJson(Map<String, dynamic> j, String senderIp) {
    var raw = (j['Address'] ?? '').toString().trim();
    if (raw.isNotEmpty && !raw.startsWith(RegExp(r'https?://', caseSensitive: false))) {
      raw = 'http://$raw';
    }

    int port = 8096;
    String host = '';
    try {
      final parsed = Uri.tryParse(raw);
      if (parsed != null) {
        host = parsed.host;
        if (parsed.hasPort && parsed.port > 0) {
          port = parsed.port;
        }
      }
    } catch (_) {}

    final localLanAddress = 'http://$senderIp:$port';

    String? cf;
    final isIp = RegExp(r'^\d+\.\d+\.\d+\.\d+$').hasMatch(host);
    if (!isIp && host.isNotEmpty && host != 'localhost') {
      cf = 'https://$host';
    }

    return DiscoveredServer(
      address: localLanAddress,
      resolvedAddress: localLanAddress,
      cloudflareUrl: cf,
      rawAddress: raw,
      senderIp: senderIp,
      id: (j['Id'] ?? '').toString().trim(),
      name: (j['Name'] ?? 'Jellyfin Server').toString().trim(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DiscoveredServer &&
          runtimeType == other.runtimeType &&
          ((id.isNotEmpty && other.id.isNotEmpty && id == other.id) ||
              address == other.address ||
              resolvedAddress == other.resolvedAddress ||
              senderIp == other.senderIp);

  @override
  int get hashCode => (id.isNotEmpty ? id : address).hashCode;
}

class JellyfinDiscovery {
  /// Sends UDP broadcast request "who is JellyfinServer?" to port 7359
  /// and listens for responses.
  static Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 4),
    void Function(DiscoveredServer server)? onFound,
  }) async {
    final servers = <DiscoveredServer>{};
    RawDatagramSocket? socket;

    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;

      final msg = utf8.encode('who is JellyfinServer?');

      // Send to global broadcast
      socket.send(msg, InternetAddress('255.255.255.255'), 7359);

      // Also send to interface-specific broadcast addresses if available
      try {
        final interfaces = await NetworkInterface.list(
          type: InternetAddressType.IPv4,
          includeLinkLocal: false,
          includeLoopback: false,
        );
        for (final iface in interfaces) {
          for (final addr in iface.addresses) {
            final parts = addr.address.split('.');
            if (parts.length == 4) {
              final subnetBroadcast = '${parts[0]}.${parts[1]}.${parts[2]}.255';
              try {
                socket.send(msg, InternetAddress(subnetBroadcast), 7359);
              } catch (_) {}
            }
          }
        }
      } catch (_) {}

      final completer = Completer<List<DiscoveredServer>>();

      final sub = socket.listen((event) {
        if (event == RawSocketEvent.read) {
          while (true) {
            final dg = socket?.receive();
            if (dg == null) break;
            try {
              final text = utf8.decode(dg.data);
              final json = jsonDecode(text);
              if (json is Map) {
                final s = DiscoveredServer.fromJson(Map<String, dynamic>.from(json), dg.address.address);
                if (s.address.isNotEmpty && servers.add(s)) {
                  onFound?.call(s);
                }
              }
            } catch (_) {}
          }
        }
      });

      Timer(timeout, () {
        sub.cancel();
        socket?.close();
        if (!completer.isCompleted) {
          completer.complete(servers.toList());
        }
      });

      return await completer.future;
    } catch (_) {
      socket?.close();
      return servers.toList();
    }
  }
}
