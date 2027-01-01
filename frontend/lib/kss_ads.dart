import 'dart:async';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:zos/zos.dart';
import 'api.dart';
import 'app_language.dart';
import 'airlink_advertisements.dart' show offerLanguages;
import 'airlink_offer.dart';

/// KSS ads ("reklam"): the owner adds them in KSS office → Advertisements →
/// Home & TV ads. They slide on the KSS home pages and play on /KSS?screen.

/// Which KSS app an ad's button opens, as the workspace app id.
const kssAdApps = {'airlink-company': 'airlink-company', 'transport': 'zos'};

class KssAd {
  const KssAd(this.data);
  final Map<String, dynamic> data;
  String get id => '${data['id']}';
  String get title => offerText(data['title']);
  String get text => offerText(data['text']);
  String get image => data['image']?.toString() ?? '';
  String get app => data['app']?.toString() ?? '';
}

/// Reads the public ad list and keeps it fresh.
class KssAdsFeed extends ChangeNotifier {
  KssAdsFeed({Api? api, this.preview}) : api = api ?? Api() {
    if (preview != null) {
      ads = preview!;
    } else {
      load();
      timer = Timer.periodic(const Duration(seconds: 60), (_) => load());
    }
  }
  final Api api;
  final List<KssAd>? preview;
  Timer? timer;
  List<KssAd> ads = const [];
  int secondsPerAd = 8;
  bool loaded = false;
  bool disposed = false;

  Future<void> load() async {
    try {
      final data = await api.request('/zos/kss/ads', retry: false);
      ads = [
        for (final row in data['ads'] as List? ?? const [])
          KssAd(Map<String, dynamic>.from(row)),
      ];
      secondsPerAd = (data['seconds_per_ad'] as num?)?.toInt() ?? 8;
    } catch (_) {
      // Keep showing the last list; ads are never required.
    }
    loaded = true;
    if (!disposed) notifyListeners();
  }

  @override
  void dispose() {
    disposed = true;
    timer?.cancel();
    super.dispose();
  }
}

Widget kssAdPicture(String source, {BoxFit fit = BoxFit.cover}) {
  if (!source.startsWith('/api/zos/airlink/assets/')) {
    return const SizedBox.shrink();
  }
  return Image.network(
    '${Api.base}$source',
    fit: fit,
    cacheWidth: 1600,
    errorBuilder: (_, _, _) => const SizedBox.shrink(),
  );
}

/// Turns pages by itself; [count] can change when the list refreshes.
class _Rotator extends StatefulWidget {
  const _Rotator({
    required this.count,
    required this.seconds,
    required this.builder,
    super.key,
  });
  final int count, seconds;
  final Widget Function(BuildContext, int) builder;
  @override
  State<_Rotator> createState() => _RotatorState();
}

class _RotatorState extends State<_Rotator> {
  final pages = PageController();
  Timer? timer;
  int index = 0;

  @override
  void initState() {
    super.initState();
    restart();
  }

  @override
  void didUpdateWidget(_Rotator old) {
    super.didUpdateWidget(old);
    if (old.seconds != widget.seconds || old.count != widget.count) restart();
  }

  void restart() {
    timer?.cancel();
    if (widget.count < 2) return;
    timer = Timer.periodic(Duration(seconds: widget.seconds), (_) {
      if (!pages.hasClients) return;
      final next = (index + 1) % widget.count;
      if (next == 0) {
        pages.jumpToPage(0);
      } else {
        pages.animateToPage(
          next,
          duration: const Duration(milliseconds: 600),
          curve: Curves.easeInOut,
        );
      }
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      PageView.builder(
        controller: pages,
        itemCount: widget.count,
        onPageChanged: (value) {
          setState(() => index = value);
          restart();
        },
        itemBuilder: widget.builder,
      ),
      if (widget.count > 1)
        Positioned(
          bottom: 12,
          left: 0,
          right: 0,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < widget.count; i++)
                GestureDetector(
                  onTap: () => pages.animateToPage(
                    i,
                    duration: const Duration(milliseconds: 400),
                    curve: Curves.easeInOut,
                  ),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == index ? 22 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(
                        alpha: i == index ? 1 : .55,
                      ),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
            ],
          ),
        ),
    ],
  );
}

/// The sliding ad banner at the top of the KSS home pages.
/// It takes no space when there are no ads.
class KssAdBanner extends StatefulWidget {
  const KssAdBanner({super.key, required this.onOpenApp, this.feed});
  final ValueChanged<String> onOpenApp;
  final KssAdsFeed? feed;
  @override
  State<KssAdBanner> createState() => _KssAdBannerState();
}

class _KssAdBannerState extends State<KssAdBanner> {
  late final feed = widget.feed ?? KssAdsFeed();

  @override
  void dispose() {
    if (widget.feed == null) feed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([feed, appLanguage]),
    builder: (context, _) {
      if (feed.ads.isEmpty) return const SizedBox.shrink();
      final phone = MediaQuery.sizeOf(context).width < 600;
      return Padding(
        padding: EdgeInsets.only(bottom: phone ? 20 : 32),
        child: ClipRRect(
          key: const ValueKey('kss-ad-banner'),
          borderRadius: BorderRadius.circular(phone ? 18 : 24),
          child: SizedBox(
            height: phone ? 190 : 280,
            child: _Rotator(
              count: feed.ads.length,
              seconds: feed.secondsPerAd,
              builder: (context, i) {
                final ad = feed.ads[i];
                final target =
                    kssAdApps[ad.app] ?? (ad.app.isEmpty ? null : ad.app);
                return _AdSlide(
                  ad: ad,
                  phone: phone,
                  onOpen: target == null
                      ? null
                      : () => widget.onOpenApp(target),
                );
              },
            ),
          ),
        ),
      );
    },
  );
}

class _AdSlide extends StatelessWidget {
  const _AdSlide({required this.ad, required this.phone, this.onOpen});
  final KssAd ad;
  final bool phone;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xff182239),
    child: InkWell(
      key: ValueKey('kss-ad-${ad.id}'),
      onTap: onOpen,
      child: Stack(
        fit: StackFit.expand,
        children: [
          kssAdPicture(ad.image),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: AlignmentDirectional.centerStart,
                end: AlignmentDirectional.centerEnd,
                colors: [Color(0xe6101828), Color(0x33101828)],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              phone ? 20 : 36,
              phone ? 18 : 32,
              phone ? 20 : 36,
              34,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  ad.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: phone ? 22 : 34,
                    height: 1.15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (ad.text.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Text(
                      ad.text,
                      maxLines: phone ? 2 : 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: .88),
                        fontSize: phone ? 14 : 17,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
                if (onOpen != null) ...[
                  SizedBox(height: phone ? 12 : 18),
                  FilledButton.icon(
                    onPressed: onOpen,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xffffc21a),
                      foregroundColor: const Color(0xff14181b),
                    ),
                    icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                    label: Text(tr('Open app')),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// /KSS?screen: plays the ads full screen on a TV, with no buttons.
class KssAdScreen extends StatefulWidget {
  const KssAdScreen({super.key, this.feed});
  final KssAdsFeed? feed;
  @override
  State<KssAdScreen> createState() => _KssAdScreenState();
}

class _KssAdScreenState extends State<KssAdScreen> {
  late final feed = widget.feed ?? KssAdsFeed();

  @override
  void dispose() {
    if (widget.feed == null) feed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AppLanguage>(
    valueListenable: appLanguage,
    builder: (context, language, _) => MaterialApp(
      title: 'KSS',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
      builder: (context, child) => Directionality(
        textDirection: language.rtl ? TextDirection.rtl : TextDirection.ltr,
        child: child!,
      ),
      home: Scaffold(
        backgroundColor: Colors.black,
        body: ListenableBuilder(
          listenable: feed,
          builder: (context, _) {
            if (feed.ads.isEmpty) {
              return Center(
                key: const ValueKey('kss-screen-empty'),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 96,
                      height: 96,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: const Color(0xffffd66b),
                        borderRadius: BorderRadius.circular(28),
                      ),
                      child: const Text(
                        'K',
                        style: TextStyle(
                          fontSize: 60,
                          fontWeight: FontWeight.w900,
                          color: Color(0xff182239),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      tr('Kurdistan Smart Services'),
                      style: const TextStyle(fontSize: 28, color: Colors.white),
                    ),
                    if (feed.loaded) ...[
                      const SizedBox(height: 8),
                      Text(
                        tr('No ads to show yet.'),
                        style: const TextStyle(color: Colors.white54),
                      ),
                    ],
                  ],
                ),
              );
            }
            return _Rotator(
              key: const ValueKey('kss-screen'),
              count: feed.ads.length,
              seconds: feed.secondsPerAd,
              builder: (context, i) => _ScreenSlide(ad: feed.ads[i]),
            );
          },
        ),
      ),
    ),
  );
}

class _ScreenSlide extends StatelessWidget {
  const _ScreenSlide({required this.ad});
  final KssAd ad;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = box.maxWidth.clamp(320.0, 3840.0);
      return Stack(
        fit: StackFit.expand,
        children: [
          kssAdPicture(ad.image, fit: BoxFit.contain),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.center,
                colors: [Color(0xee000000), Color(0x00000000)],
              ),
            ),
          ),
          Positioned(
            left: size * .05,
            right: size * .05,
            bottom: size * .045,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  ad.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: size * .045,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (ad.text.isNotEmpty) ...[
                  SizedBox(height: size * .01),
                  Text(
                    ad.text,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: .88),
                      fontSize: size * .022,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    },
  );
}

/// KSS office → Advertisements → Home & TV ads (owner only).
class KssAdsAdmin extends StatefulWidget {
  const KssAdsAdmin({super.key, required this.client});
  final ZosClient client;
  @override
  State<KssAdsAdmin> createState() => _KssAdsAdminState();
}

class _KssAdsAdminState extends State<KssAdsAdmin> with LanguageRebuild {
  bool busy = true;
  String? error, saved;
  int version = 0, seconds = 8;
  List<Map<String, dynamic>> ads = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = await widget.client.call('/zos/kss/ads/manage');
      if (!mounted) return;
      setState(() {
        ads = [
          for (final row in data['ads'] as List) Map<String, dynamic>.from(row),
        ];
        version = (data['version'] as num).toInt();
        seconds = (data['seconds_per_ad'] as num).toInt();
      });
    } catch (_) {
      if (mounted) setState(() => error = tr('The ads could not be loaded.'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> save(List<Map<String, dynamic>> next, int nextSeconds) async {
    setState(() {
      busy = true;
      error = null;
      saved = null;
    });
    try {
      final data = await widget.client.call(
        '/zos/kss/ads/manage',
        method: 'PUT',
        body: {'ads': next, 'seconds_per_ad': nextSeconds, 'version': version},
      );
      if (!mounted) return true;
      setState(() {
        ads = [
          for (final row in data['ads'] as List) Map<String, dynamic>.from(row),
        ];
        version = (data['version'] as num).toInt();
        seconds = (data['seconds_per_ad'] as num).toInt();
        saved = tr('Saved. Screens update within a minute.');
      });
      return true;
    } catch (e) {
      if (mounted) {
        setState(
          () => error = tr(
            e is ZosError && e.status == 409
                ? 'The ads changed. Refresh and try again.'
                : 'The ads could not be saved. Check the fields and try again.',
          ),
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit([int? index]) async {
    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (_) => KssAdEditor(
          client: widget.client,
          ad: index == null ? null : ads[index],
        ),
      ),
    );
    if (result == null || !mounted) return;
    final next = [...ads];
    index == null ? next.add(result) : next[index] = result;
    await save(next, seconds);
  }

  Future<void> remove(int index) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Delete this ad?')),
        content: Text(
          tr('It disappears from the home page and the TV screen.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Delete')),
          ),
        ],
      ),
    );
    if (yes == true && mounted) {
      await save([...ads]..removeAt(index), seconds);
    }
  }

  void move(int index, int by) {
    final next = [...ads];
    final item = next.removeAt(index);
    next.insert(index + by, item);
    save(next, seconds);
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(24),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Home & TV ads'),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 6),
            Text(
              tr(
                'Ads slide on the KSS home pages and play on the TV screen page.',
              ),
            ),
            const SizedBox(height: 4),
            SelectableText(
              '${tr('TV screen address')}: ${_origin()}/KSS?screen',
              key: const ValueKey('kss-ads-screen-address'),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  key: const ValueKey('kss-ads-add'),
                  onPressed: busy ? null : () => edit(),
                  icon: const Icon(Icons.add),
                  label: Text(tr('Add ad')),
                ),
                Text(tr('Seconds per ad')),
                DropdownButton<int>(
                  key: const ValueKey('kss-ads-seconds'),
                  value: seconds,
                  onChanged: busy
                      ? null
                      : (value) => value == null ? null : save(ads, value),
                  items: [
                    for (final value in {4, 6, 8, 10, 15, 20, 30, 60, seconds})
                      DropdownMenuItem(value: value, child: Text('$value')),
                  ],
                ),
                IconButton(
                  tooltip: tr('Refresh'),
                  onPressed: busy ? null : load,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            if (busy) const LinearProgressIndicator(),
            if (error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (saved != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(saved!),
              ),
            const SizedBox(height: 12),
            if (ads.isEmpty && !busy)
              Text(tr('No ads yet. Press Add ad to make the first one.')),
            for (var i = 0; i < ads.length; i++)
              Card(
                key: ValueKey('kss-ads-row-$i'),
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  leading: SizedBox(
                    width: 72,
                    height: 48,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: ColoredBox(
                        color: const Color(0xff182239),
                        child: kssAdPicture('${ads[i]['image'] ?? ''}'),
                      ),
                    ),
                  ),
                  title: Text(offerText(ads[i]['title'])),
                  subtitle: Text(_status(ads[i])),
                  trailing: Wrap(
                    children: [
                      IconButton(
                        tooltip: tr('Move up'),
                        onPressed: busy || i == 0 ? null : () => move(i, -1),
                        icon: const Icon(Icons.arrow_upward),
                      ),
                      IconButton(
                        tooltip: tr('Move down'),
                        onPressed: busy || i == ads.length - 1
                            ? null
                            : () => move(i, 1),
                        icon: const Icon(Icons.arrow_downward),
                      ),
                      IconButton(
                        key: ValueKey('kss-ads-edit-$i'),
                        tooltip: tr('Edit'),
                        onPressed: busy ? null : () => edit(i),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                      IconButton(
                        key: ValueKey('kss-ads-delete-$i'),
                        tooltip: tr('Delete'),
                        onPressed: busy ? null : () => remove(i),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );

  String _status(Map<String, dynamic> ad) {
    final parts = <String>[tr(ad['enabled'] == true ? 'Showing' : 'Hidden')];
    final start = DateTime.tryParse('${ad['starts_at']}');
    final end = DateTime.tryParse('${ad['expires_at']}');
    if (start != null) parts.add('${tr('From')} ${_date(start)}');
    if (end != null) parts.add('${tr('Until')} ${_date(end)}');
    return parts.join(' · ');
  }
}

/// This site's address, such as http://kss.airlinkcom.online.
String _origin() {
  final base = Uri.base;
  return base.isScheme('http') || base.isScheme('https') ? base.origin : '';
}

String _date(DateTime value) {
  final local = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}

/// Adds or changes one ad; returns it to the list, which saves everything.
class KssAdEditor extends StatefulWidget {
  const KssAdEditor({super.key, required this.client, this.ad});
  final ZosClient client;
  final Map<String, dynamic>? ad;
  @override
  State<KssAdEditor> createState() => _KssAdEditorState();
}

class _KssAdEditorState extends State<KssAdEditor> with LanguageRebuild {
  late final ad = widget.ad ?? const <String, dynamic>{};
  late final titles = {
    for (final code in offerLanguages.keys)
      code: TextEditingController(text: '${(ad['title'] ?? {})[code] ?? ''}'),
  };
  late final texts = {
    for (final code in offerLanguages.keys)
      code: TextEditingController(text: '${(ad['text'] ?? {})[code] ?? ''}'),
  };
  late final starts = TextEditingController(text: _when(ad['starts_at']));
  late final ends = TextEditingController(text: _when(ad['expires_at']));
  late String image = '${ad['image'] ?? ''}';
  late String app = '${ad['app'] ?? ''}';
  late bool enabled = ad['enabled'] != false;
  bool busy = false;
  String? error;

  List<Map<String, dynamic>> targets = [];
  @override
  void initState() {
    super.initState();
    widget.client
        .call('/zos/kss/apps/manage')
        .then((data) {
          if (mounted) {
            setState(
              () => targets = [
                for (final row in data['apps'] as List? ?? [])
                  if (row['mode'] != 'section' &&
                      !const ['zos', 'airlink-company'].contains(row['id']))
                    Map<String, dynamic>.from(row),
              ],
            );
          }
        })
        .catchError((Object _) {});
  }

  static String _when(Object? raw) {
    final value = DateTime.tryParse('${raw ?? ''}');
    return value == null ? '' : _date(value);
  }

  @override
  void dispose() {
    for (final c in [...titles.values, ...texts.values, starts, ends]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> upload() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
      );
      if (files.isEmpty || !mounted) return;
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in files.first.readAsByteStream()) {
        bytes.add(chunk);
        if (bytes.length > 8 * 1024 * 1024) {
          throw const FormatException('Image too large');
        }
      }
      final data = await widget.client.upload('/zos/airlink/assets', [
        (name: files.first.name, bytes: bytes.takeBytes()),
      ]);
      if (mounted) setState(() => image = data['image']);
    } catch (_) {
      if (mounted) setState(() => error = tr('PNG, JPEG or WebP. Up to 8 MB.'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String? moment(TextEditingController c) {
    final raw = c.text.trim();
    if (raw.isEmpty) return null;
    final match = RegExp(
      r'^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2})$',
    ).firstMatch(raw);
    if (match == null) throw const FormatException();
    final parts = [for (var i = 1; i <= 5; i++) int.parse(match[i]!)];
    final local = DateTime(parts[0], parts[1], parts[2], parts[3], parts[4]);
    if (local.month != parts[1] || local.day != parts[2]) {
      throw const FormatException();
    }
    return local.toUtc().toIso8601String();
  }

  void done() {
    if (titles['en']!.text.trim().isEmpty) {
      setState(() => error = tr('Write the English title.'));
      return;
    }
    String? start, end;
    try {
      start = moment(starts);
      end = moment(ends);
    } on FormatException {
      setState(() => error = tr('Write dates like 2027-01-31 18:00.'));
      return;
    }
    if (start != null &&
        end != null &&
        !DateTime.parse(end).isAfter(DateTime.parse(start))) {
      setState(() => error = tr('The end date must be after the start date.'));
      return;
    }
    Navigator.pop(context, {
      if (ad['id'] != null) 'id': ad['id'],
      'title': {for (final e in titles.entries) e.key: e.value.text.trim()},
      'text': {for (final e in texts.entries) e.key: e.value.text.trim()},
      'image': image,
      'app': app,
      'enabled': enabled,
      'starts_at': start,
      'expires_at': end,
    });
  }

  Widget field(TextEditingController c, String label, {int lines = 1}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: c,
          minLines: lines,
          maxLines: lines,
          maxLength: 400,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(tr(widget.ad == null ? 'Add ad' : 'Edit ad')),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: FilledButton(
            key: const ValueKey('kss-ad-done'),
            onPressed: busy ? null : done,
            child: Text(tr('Save')),
          ),
        ),
      ],
    ),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (busy) const LinearProgressIndicator(),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    error!,
                    key: const ValueKey('kss-ad-error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  height: 220,
                  width: double.infinity,
                  color: const Color(0xff182239),
                  alignment: Alignment.center,
                  child: image.isEmpty
                      ? Text(
                          tr('No picture'),
                          style: const TextStyle(color: Colors.white70),
                        )
                      : kssAdPicture(image),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('kss-ad-picture'),
                    onPressed: busy ? null : upload,
                    icon: const Icon(Icons.upload),
                    label: Text(tr('Choose picture')),
                  ),
                  if (image.isNotEmpty)
                    TextButton(
                      onPressed: busy ? null : () => setState(() => image = ''),
                      child: Text(tr('Remove picture')),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                tr('PNG, JPEG or WebP. Up to 8 MB.'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 20),
              SwitchListTile(
                key: const ValueKey('kss-ad-enabled'),
                contentPadding: EdgeInsets.zero,
                value: enabled,
                onChanged: (value) => setState(() => enabled = value),
                title: Text(tr('Show this ad')),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                key: const ValueKey('kss-ad-app'),
                isExpanded: true,
                initialValue: app,
                decoration: InputDecoration(
                  labelText: tr('Button on the home page'),
                  border: const OutlineInputBorder(),
                ),
                items: [
                  DropdownMenuItem(value: '', child: Text(tr('No button'))),
                  DropdownMenuItem(
                    value: 'airlink-company',
                    child: Text(tr('Open AirLink Company')),
                  ),
                  DropdownMenuItem(
                    value: 'transport',
                    child: Text(tr('Open Transport')),
                  ),
                  for (final target in targets)
                    DropdownMenuItem(
                      value: '${target['id']}',
                      child: Text(
                        offerText(target['name']).isEmpty
                            ? '${target['id']}'
                            : offerText(target['name']),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  if (app.isNotEmpty &&
                      !const ['transport', 'airlink-company'].contains(app) &&
                      !targets.any((t) => t['id'] == app))
                    DropdownMenuItem(value: app, child: Text(app)),
                ],
                onChanged: (value) => setState(() => app = value ?? ''),
              ),
              const SizedBox(height: 20),
              for (final entry in offerLanguages.entries) ...[
                Text(
                  entry.value,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                field(
                  titles[entry.key]!,
                  tr(entry.key == 'en' ? 'Title (required)' : 'Title'),
                ),
                field(texts[entry.key]!, tr('Text'), lines: 3),
              ],
              Text(
                tr('Leave a language empty to show the English text.'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(child: field(starts, tr('Start (optional)'))),
                  const SizedBox(width: 12),
                  Expanded(child: field(ends, tr('End (optional)'))),
                ],
              ),
              Text(
                tr('Write dates like 2027-01-31 18:00.'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
