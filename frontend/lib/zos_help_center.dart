import 'package:flutter/material.dart';
import 'package:url_launcher/link.dart';

import 'app_language.dart';
import 'branding.dart';
import 'workspace_theme.dart';

class ZosHelpButton extends StatelessWidget {
  const ZosHelpButton({
    super.key,
    this.onDark = false,
    this.icon = Icons.mic_rounded,
  });
  final bool onDark;

  /// The KSS home shows headphones; elsewhere the microphone stays.
  final IconData icon;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AppLanguage>(
    valueListenable: appLanguage,
    builder: (context, _, _) {
      void open() => showDialog<void>(
        context: context,
        routeSettings: const RouteSettings(name: 'zos-help-center'),
        builder: (_) => const _HelpCenter(),
      );
      if (MediaQuery.sizeOf(context).width < 900 ||
          MediaQuery.textScalerOf(context).scale(14) > 20) {
        return IconButton(
          key: const ValueKey('zos-help-center'),
          tooltip: tr('Help Center'),
          onPressed: open,
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          color: onDark ? Colors.white : context.workspaceInk,
          icon: Icon(icon, size: 23),
        );
      }
      return TextButton.icon(
        key: const ValueKey('zos-help-center'),
        onPressed: open,
        style: TextButton.styleFrom(
          foregroundColor: onDark ? Colors.white : context.workspaceInk,
          minimumSize: const Size(48, 48),
        ),
        icon: Icon(icon, size: 22),
        label: const AppText('Help Center'),
      );
    },
  );
}

const _topics = [
  (
    id: 'apps',
    icon: Icons.apps_rounded,
    title: 'How do I open an app?',
    answer:
        'Choose an app marked Open app. Use All apps to return to the launcher. Your open app and unfinished form stay in place.',
  ),
  (
    id: 'taxi',
    icon: Icons.local_taxi_outlined,
    title: 'How do I request a taxi?',
    answer:
        'Open Transport, choose Taxi ride and sign in. Select your pickup and destination on the map. Review the route and fare, then confirm your taxi request.',
  ),
  (
    id: 'bus',
    icon: Icons.directions_bus_outlined,
    title: 'Where can I see bus lines and fares?',
    answer:
        'Open Transport and choose Bus ride. Select a line to see its stops, fare when available, and live bus locations. Blue shows the going route; orange shows the return route.',
  ),
  (
    id: 'map',
    icon: Icons.map_outlined,
    title: 'How do I make the taxi map bigger?',
    answer:
        'Drag the Trip details panel down for more map space, or up to review your trip. You can also tap its arrow to expand or collapse it.',
  ),
  (
    id: 'language',
    icon: Icons.language_rounded,
    title: 'How do I change the language?',
    answer:
        'Return to All apps and use the language control at the top to choose English, Kurdish Badini or Arabic. KSS remembers your choice.',
  ),
  (
    id: 'appearance',
    icon: Icons.brightness_6_outlined,
    title: 'How do I switch Day and Night mode?',
    answer:
        'On the KSS home screen, tap the sun or moon beside Language. The launcher, app screens and maps follow your choice, and it is saved for your next visit.',
  ),
  (
    id: 'coming-soon',
    icon: Icons.hourglass_empty_rounded,
    title: 'Why do some apps say Coming soon?',
    answer:
        'These services are not available yet. You can open a service when its card shows Open app.',
  ),
];

String _searchText(String text) => text
    .toLowerCase()
    .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'), '')
    .replaceAll('ي', 'ی')
    .replaceAll('ك', 'ک');

class _HelpCenter extends StatefulWidget {
  const _HelpCenter();

  @override
  State<_HelpCenter> createState() => _HelpCenterState();
}

class _HelpCenterState extends State<_HelpCenter> {
  final search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AppLanguage>(
    valueListenable: appLanguage,
    builder: (context, language, _) {
      final query = _searchText(search.text.trim());
      final shown = _topics.where(
        (topic) => _searchText(
          '${tr(topic.title)} ${tr(topic.answer)} ${topic.title} ${topic.answer}',
        ).contains(query),
      );
      final content = Directionality(
        textDirection: language.rtl ? TextDirection.rtl : TextDirection.ltr,
        child: SafeArea(
          child: Column(
            key: const ValueKey('zos-help-dialog'),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
                child: Row(
                  children: [
                    Icon(
                      Icons.mic_rounded,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: AppText(
                        'Help Center',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('zos-help-close'),
                      tooltip: tr('Close help'),
                      onPressed: () => Navigator.of(context).pop(),
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: TextField(
                  key: const ValueKey('zos-help-search'),
                  controller: search,
                  onChanged: (_) => setState(() {}),
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => FocusScope.of(context).unfocus(),
                  decoration: InputDecoration(
                    labelText: tr('Search help'),
                    prefixIcon: const Icon(Icons.search_rounded),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    suffixIcon: search.text.isEmpty
                        ? null
                        : IconButton(
                            key: const ValueKey('zos-help-clear-search'),
                            tooltip: tr('Clear search'),
                            onPressed: () => setState(search.clear),
                            icon: const Icon(Icons.close_rounded),
                          ),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  key: const PageStorageKey('zos-help-topics'),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    if (query.isEmpty) const _AirLinkSupport(),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: AppText(
                        'Quick answers about using KSS.',
                        style: TextStyle(color: context.workspaceMuted),
                      ),
                    ),
                    if (shown.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: AppText('No matching help. Try another word.'),
                      ),
                    for (final topic in shown)
                      Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        color: context.workspaceSurface,
                        clipBehavior: Clip.antiAlias,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(color: context.workspaceBorder),
                        ),
                        child: ExpansionTile(
                          key: PageStorageKey('zos-help-topic-${topic.id}'),
                          maintainState: true,
                          leading: Icon(topic.icon),
                          title: AppText(
                            topic.title,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          childrenPadding: const EdgeInsets.fromLTRB(
                            16,
                            0,
                            16,
                            18,
                          ),
                          expandedCrossAxisAlignment:
                              CrossAxisAlignment.stretch,
                          children: [
                            AppText(
                              topic.answer,
                              style: const TextStyle(fontSize: 16, height: 1.5),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
      return MediaQuery.sizeOf(context).width < 600
          ? Dialog.fullscreen(
              backgroundColor: context.workspaceHeader,
              child: content,
            )
          : Dialog(
              backgroundColor: context.workspaceHeader,
              constraints: const BoxConstraints(maxWidth: 720, maxHeight: 760),
              insetPadding: const EdgeInsets.all(24),
              child: content,
            );
    },
  );
}

class _AirLinkSupport extends StatelessWidget {
  const _AirLinkSupport();

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('zos-help-airlink-support'),
    margin: const EdgeInsets.only(bottom: 20),
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: context.workspaceSurface,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: context.workspaceBorder),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(child: AirLinkLogo(width: 200)),
        const SizedBox(height: 12),
        AppText(
          'Powered by AirLink Company',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: context.workspaceMuted,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 20),
        const AppText(
          'Support numbers',
          textAlign: TextAlign.center,
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 12,
          runSpacing: 10,
          children: [
            // The same published company lines used by ClientSupport.
            for (final phone in ['07501033002', '07501033004'])
              Link(
                uri: Uri(scheme: 'tel', path: '+964${phone.substring(1)}'),
                builder: (context, followLink) => FilledButton.tonalIcon(
                  key: ValueKey('zos-help-call-$phone'),
                  onPressed: followLink,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    foregroundColor: context.workspaceInk,
                    backgroundColor: context.workspaceHeader,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 12,
                    ),
                  ),
                  icon: const Icon(Icons.call_rounded, size: 20),
                  label: Text(
                    phone,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );
}
