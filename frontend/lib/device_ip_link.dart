import 'package:flutter/material.dart';
import 'package:url_launcher/link.dart';

import 'app_language.dart';

/// Web address of a device, or null when [address] is not a plain IP address.
Uri? deviceWebUri(Object? address) {
  final value = '${address ?? ''}'.trim();
  try {
    Uri.parseIPv4Address(value);
    return Uri(scheme: 'http', host: value);
  } on FormatException {
    // Not IPv4; try IPv6 below.
  }
  try {
    Uri.parseIPv6Address(value);
    return Uri(scheme: 'http', host: value);
  } on FormatException {
    return null;
  }
}

/// IP address that opens the device's own web page in a new browser tab.
/// [onLogin] adds an icon beside it for logging in to the device in AirLink.
class DeviceIpLink extends StatelessWidget {
  final Object? address;
  final VoidCallback? onLogin;
  const DeviceIpLink(this.address, {super.key, this.onLogin});

  @override
  Widget build(BuildContext context) {
    final value = '${address ?? ''}'.trim();
    final uri = deviceWebUri(value);
    if (uri == null) return SelectableText(value.isEmpty ? '—' : value);
    final color = Theme.of(context).colorScheme.primary;
    final label = Text(
      value,
      textDirection: TextDirection.ltr,
      style: TextStyle(
        color: color,
        decoration: TextDecoration.underline,
        decorationColor: color,
      ),
    );
    final icon = Icon(Icons.open_in_new, size: 14, color: color);
    Widget action(String message, VoidCallback? onTap, Widget child) => Tooltip(
      message: tr(message),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: child,
      ),
    );
    Widget webLink(Widget child) => Link(
      uri: uri,
      target: LinkTarget.blank,
      builder: (context, followLink) =>
          action('Open device in a new tab', followLink, child),
    );
    final link = webLink(
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: label),
            const SizedBox(width: 4),
            icon,
          ],
        ),
      ),
    );
    if (onLogin == null) return link;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: link),
        const SizedBox(width: 4),
        action(
          'Log in to device',
          onLogin,
          Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(Icons.login, size: 16, color: color),
          ),
        ),
      ],
    );
  }
}
