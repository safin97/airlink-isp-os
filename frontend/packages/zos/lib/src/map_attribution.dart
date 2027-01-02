import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'theme.dart';

/// Visible map credit, with access to the data licence on every Transport map.
class ZosMapAttribution extends StatelessWidget {
  const ZosMapAttribution({
    super.key,
    this.label = '© OpenStreetMap contributors',
  });
  final String label;

  @override
  Widget build(BuildContext context) => Material(
    color: context.zosSurface,
    borderRadius: BorderRadius.circular(6),
    child: InkWell(
      onTap: () => launchUrl(
        Uri.parse('https://www.openstreetmap.org/copyright'),
        mode: LaunchMode.externalApplication,
      ),
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        child: Text(
          label,
          textDirection: TextDirection.ltr,
          style: TextStyle(fontSize: 12, color: context.zosMuted),
        ),
      ),
    ),
  );
}
