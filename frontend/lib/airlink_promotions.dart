import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:url_launcher/link.dart';
import 'api.dart';
import 'app_language.dart';
import 'branding.dart';
import 'client_portal.dart';
import 'airlink_offer.dart';

const promoNavy = Color(0xff06152f);
const promoBlue = Color(0xff2855f5);
const promoCyan = Color(0xff56e5ff);
const promoGold = Color(0xffffd477);

class AirLinkPromotions extends StatefulWidget {
  const AirLinkPromotions({super.key, this.api, this.preview});
  final Api? api;
  final AirLinkOffer? preview;
  @override
  State<AirLinkPromotions> createState() => _AirLinkPromotionsState();
}

class _AirLinkPromotionsState extends State<AirLinkPromotions>
    with
        LanguageRebuild,
        WidgetsBindingObserver,
        SingleTickerProviderStateMixin {
  late final api = widget.api ?? Api();
  late final motion = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  );
  Timer? timer;
  List<AirLinkOffer> offers = [];
  List<AirLinkPackage> packages = [];
  List<dynamic> areas = [];
  dynamic coverageNote;
  Map<String, dynamic> contacts = {};
  bool loading = true, refreshing = false;
  String? error;
  Duration serverOffset = Duration.zero;
  final offersKey = GlobalKey();
  final packageKey = GlobalKey();
  final homeKey = GlobalKey();
  final packagesKey = GlobalKey();
  final coverageKey = GlobalKey();
  final supportKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.preview != null) {
      offers = [widget.preview!];
      loading = false;
    } else {
      refresh();
      timer = Timer.periodic(const Duration(seconds: 15), (_) {
        if (mounted && TickerMode.valuesOf(context).enabled) refresh();
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      motion.stop();
      motion.value = .3;
    } else if (!motion.isAnimating) {
      motion.repeat(reverse: true);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.preview == null) refresh();
  }

  Future<void> refresh() async {
    if (refreshing || widget.preview != null) return;
    refreshing = true;
    try {
      final data = await api.request('/zos/airlink/offers', retry: false);
      if (!mounted) return;
      setState(() {
        offers = (data['offers'] as List)
            .map((e) => AirLinkOffer(Map<String, dynamic>.from(e)))
            .toList();
        packages = [
          for (final row in data['packages'] as List? ?? const [])
            AirLinkPackage(Map<String, dynamic>.from(row)),
        ];
        final coverage = data['coverage'];
        areas = coverage is Map ? coverage['areas'] as List? ?? [] : [];
        coverageNote = coverage is Map ? coverage['note'] : null;
        contacts = Map<String, dynamic>.from(data['contacts']);
        final server = DateTime.tryParse('${data['server_time']}');
        if (server != null) serverOffset = server.difference(DateTime.now());
        error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Offers could not be loaded. Please try again.');
      }
    } finally {
      refreshing = false;
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    motion.dispose();
    WidgetsBinding.instance.removeObserver(this);
    if (widget.api == null) api.client.close();
    super.dispose();
  }

  List<AirLinkOffer> get activeOffers => widget.preview != null
      ? offers
      : offers
            .where((offer) => offer.activeAt(DateTime.now().add(serverOffset)))
            .toList();
  void scrollTo(GlobalKey key) {
    if (key.currentContext != null) {
      Scrollable.ensureVisible(
        key.currentContext!,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 650),
        curve: Curves.easeInOutCubic,
        alignment: .03,
      );
    }
  }

  Uri? whatsapp([AirLinkOffer? offer, AirLinkPackage? package]) {
    final base = Uri.tryParse('${contacts['whatsapp'] ?? ''}');
    if (base == null || base.scheme != 'https' || base.host != 'wa.me') {
      return null;
    }
    if (package != null) {
      return base.replace(
        queryParameters: {
          'text':
              '${tr('I would like to subscribe to')}: ${package.name} — ${package.price} IQD / ${tr('month')}.',
        },
      );
    }
    return offer == null
        ? base
        : base.replace(
            queryParameters: {
              'text':
                  '${tr('I would like to order')}: ${offer.title} — ${offer.price} IQD.\n${offer.items.map(offer.itemLabel).join('\n')}',
            },
          );
  }

  /// The menu: Home, Packages, Offers, Network Coverage, Support.
  List<(String, IconData, GlobalKey)> get sections => [
    ('Home', Icons.home_outlined, homeKey),
    ('Packages', Icons.wifi_rounded, packagesKey),
    ('Offers', Icons.local_offer_outlined, offersKey),
    ('Network Coverage', Icons.cell_tower_rounded, coverageKey),
    ('Support', Icons.support_agent_rounded, supportKey),
  ];

  void menu() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (sheet) => Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (label, icon, key) in sections)
            ListTile(
              key: ValueKey('airlink-menu-$label'),
              leading: Icon(icon),
              title: Text(tr(label)),
              onTap: () {
                Navigator.pop(sheet);
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => scrollTo(key),
                );
              },
            ),
        ],
      ),
    ),
  );

  Widget action(
    String label,
    IconData icon, {
    Uri? uri,
    VoidCallback? onTap,
    bool primary = false,
  }) {
    Widget button(VoidCallback? press) => primary
        ? FilledButton.icon(
            onPressed: press,
            icon: Icon(icon, size: 19),
            label: Text(tr(label)),
            style: FilledButton.styleFrom(
              backgroundColor: promoCyan,
              foregroundColor: promoNavy,
              minimumSize: const Size(48, 52),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
              ),
            ),
          )
        : OutlinedButton.icon(
            onPressed: press,
            icon: Icon(icon, size: 19),
            label: Text(tr(label)),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              disabledForegroundColor: Colors.white38,
              minimumSize: const Size(48, 52),
              side: const BorderSide(color: Colors.white30),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
              ),
            ),
          );
    return uri != null
        ? Link(
            uri: uri,
            target: LinkTarget.blank,
            builder: (_, follow) => button(follow),
          )
        : button(onTap);
  }

  void contact() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (context) => Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(child: AirLinkLogo(width: 170)),
          const SizedBox(height: 20),
          Text(
            tr('Contact AirLink'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          for (
            var i = 0;
            i < (contacts['telephone'] as List? ?? []).length;
            i++
          )
            Link(
              uri: Uri(scheme: 'tel', path: contacts['telephone'][i]),
              builder: (_, follow) => ListTile(
                onTap: follow,
                leading: const Icon(Icons.call_rounded),
                title: Text(
                  '${contacts['phones'][i]}',
                  textDirection: TextDirection.ltr,
                ),
                trailing: const Icon(Icons.arrow_outward),
              ),
            ),
          if (whatsapp() != null)
            Link(
              uri: whatsapp(),
              target: LinkTarget.blank,
              builder: (_, follow) => FilledButton.icon(
                onPressed: follow,
                icon: const Icon(Icons.chat_bubble_outline),
                label: Text(tr('WhatsApp')),
              ),
            ),
        ],
      ),
    ),
  );
  void account() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (context) => Scaffold(
        appBar: AppBar(title: Text(tr('Customer account'))),
        body: const ClientPortal(embedded: true),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final active = activeOffers;
    final offer = active.firstOrNull;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final phone = MediaQuery.sizeOf(context).width < 700;
    return Scaffold(
      key: const ValueKey('airlink-promotional-landing'),
      backgroundColor: dark ? const Color(0xff071426) : const Color(0xfff0f5ff),
      bottomNavigationBar: phone && offer != null && widget.preview == null
          ? Container(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
              color: promoNavy,
              child: SafeArea(
                top: false,
                child: Row(
                  children: [
                    Expanded(
                      flex: 5,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('Complete package'),
                            style: const TextStyle(
                              color: Colors.white60,
                              fontSize: 11,
                            ),
                          ),
                          Text(
                            '${offer.price} IQD',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 20,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      flex: 6,
                      child: action(
                        'Order Now',
                        Icons.arrow_outward_rounded,
                        uri: whatsapp(offer),
                        primary: true,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: refresh,
        child: SingleChildScrollView(
          key: const PageStorageKey('airlink-promo-scroll'),
          physics: const AlwaysScrollableScrollPhysics(),
          child: Column(
            children: [
              _hero(offer),
              if (loading) const LinearProgressIndicator(minHeight: 3),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 16,
                    children: [
                      Text(tr(error!), textAlign: TextAlign.center),
                      TextButton(onPressed: refresh, child: Text(tr('Retry'))),
                    ],
                  ),
                ),
              if (offer != null) _package(offer, dark, key: packageKey),
              _packages(dark),
              _allOffers(active, dark),
              _coverage(dark),
              Container(
                key: supportKey,
                color: promoNavy,
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 40,
                ),
                child: Column(
                  children: [
                    const AirLinkLogo(width: 165),
                    const SizedBox(height: 22),
                    Text(
                      tr('Your home. Your work. Your connection.'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        action(
                          'Contact AirLink',
                          Icons.headset_mic_outlined,
                          onTap: contacts.isEmpty ? null : contact,
                        ),
                        action(
                          'WhatsApp',
                          Icons.chat_bubble_outline,
                          uri: whatsapp(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 26),
                    if (widget.preview == null)
                      TextButton.icon(
                        onPressed: account,
                        icon: const Icon(Icons.person_outline, size: 18),
                        label: Text(tr('Customer account')),
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white60,
                        ),
                      ),
                    const SizedBox(height: 14),
                    const Text(
                      'AirLink Company · KSS',
                      style: TextStyle(color: Colors.white38, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _hero(AirLinkOffer? offer) => Container(
    width: double.infinity,
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xff0a1c42), Color(0xff082653), Color(0xff061329)],
      ),
    ),
    child: Stack(
      children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: motion,
              builder: (_, _) =>
                  CustomPaint(painter: _NetworkLandscape(motion.value)),
            ),
          ),
        ),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1320),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                MediaQuery.sizeOf(context).width < 700 ? 22 : 52,
                28,
                MediaQuery.sizeOf(context).width < 700 ? 22 : 52,
                48,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    key: homeKey,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const AirLinkLogo(width: 150),
                      const SizedBox(width: 16),
                      Expanded(
                        child: MediaQuery.sizeOf(context).width >= 1000
                            ? Wrap(
                                alignment: WrapAlignment.end,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 2,
                                runSpacing: 4,
                                children: [
                                  for (final (label, _, key) in sections)
                                    TextButton(
                                      key: ValueKey('airlink-nav-$label'),
                                      onPressed: () => scrollTo(key),
                                      style: TextButton.styleFrom(
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 14,
                                        ),
                                      ),
                                      child: Text(tr(label)),
                                    ),
                                  Padding(
                                    padding: const EdgeInsetsDirectional.only(
                                      start: 8,
                                    ),
                                    child: FilledButton.icon(
                                      key: const ValueKey(
                                        'airlink-nav-contact',
                                      ),
                                      onPressed: contacts.isEmpty
                                          ? null
                                          : contact,
                                      icon: const Icon(
                                        Icons.headset_mic_outlined,
                                        size: 18,
                                      ),
                                      label: Text(tr('Contact AirLink')),
                                      style: FilledButton.styleFrom(
                                        backgroundColor: Colors.white
                                            .withValues(alpha: .12),
                                        foregroundColor: Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            : Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: IconButton(
                                  key: const ValueKey('airlink-menu'),
                                  tooltip: tr('Menu'),
                                  onPressed: menu,
                                  color: Colors.white,
                                  icon: const Icon(Icons.menu_rounded),
                                ),
                              ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 38),
                  LayoutBuilder(
                    builder: (context, size) {
                      final wide = size.maxWidth >= 820;
                      final copy = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _eyebrow('CONNECTED TO YOUR WORLD'),
                          const SizedBox(height: 22),
                          Text(
                            tr('Fast & Reliable Internet for Home & Business'),
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: wide ? 52 : 36,
                              fontWeight: FontWeight.w800,
                              height: 1.17,
                              letterSpacing: appLanguage.value.rtl ? 0 : -1.7,
                            ),
                          ),
                          const SizedBox(height: 22),
                          Text(
                            tr(
                              'Discover AirLink internet and find the package for your everyday life.',
                            ),
                            style: const TextStyle(
                              color: Color(0xffb7c8e8),
                              fontSize: 16,
                              height: 1.65,
                            ),
                          ),
                          const SizedBox(height: 28),
                          Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: [
                              action(
                                'Order Now',
                                Icons.arrow_outward_rounded,
                                uri: offer == null
                                    ? whatsapp()
                                    : whatsapp(offer),
                                primary: true,
                              ),
                              action(
                                'View More Offers',
                                Icons.arrow_downward_rounded,
                                onTap: () => scrollTo(offersKey),
                              ),
                            ],
                          ),
                        ],
                      );
                      final stage = ProductStage(
                        offer: offer,
                        animation: motion,
                      );
                      return wide
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(flex: 10, child: copy),
                                const SizedBox(width: 24),
                                Expanded(flex: 11, child: stage),
                              ],
                            )
                          : Column(
                              children: [
                                copy,
                                const SizedBox(height: 24),
                                stage,
                              ],
                            );
                    },
                  ),
                  const SizedBox(height: 26),
                  LayoutBuilder(
                    builder: (context, size) {
                      final width =
                          (size.maxWidth - (size.maxWidth >= 800 ? 36 : 12)) /
                          (size.maxWidth >= 800 ? 4 : 2);
                      return Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          for (final feature in [
                            (Icons.bolt_rounded, 'High-Speed Internet'),
                            (Icons.all_inclusive_rounded, 'Unlimited Plans'),
                            (Icons.verified_outlined, 'Stable Network'),
                            (
                              Icons.support_agent_rounded,
                              '24/7 Technical Support',
                            ),
                          ])
                            SizedBox(
                              width: width,
                              child: Container(
                                padding: const EdgeInsets.all(17),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: .055),
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: .11),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(
                                      feature.$1,
                                      color: promoCyan,
                                      size: 26,
                                    ),
                                    const SizedBox(height: 14),
                                    Text(
                                      tr(feature.$2),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 14,
                                        height: 1.45,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );
  Widget _eyebrow(String text) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 6,
        height: 6,
        decoration: const BoxDecoration(
          color: promoCyan,
          shape: BoxShape.circle,
        ),
      ),
      const SizedBox(width: 10),
      Flexible(
        child: Text(
          tr(text),
          style: const TextStyle(
            color: promoCyan,
            fontSize: 11,
            letterSpacing: 1.8,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ],
  );

  Widget _package(AirLinkOffer offer, bool dark, {Key? key}) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1240),
      child: Padding(
        key: key,
        padding: const EdgeInsets.fromLTRB(22, 52, 22, 0),
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: dark ? const Color(0xff102745) : Colors.white,
            borderRadius: BorderRadius.circular(30),
            border: Border.all(
              color: dark ? Colors.white12 : const Color(0xffd7e4ff),
            ),
            boxShadow: [
              BoxShadow(
                color: promoBlue.withValues(alpha: .09),
                blurRadius: 40,
                offset: const Offset(0, 15),
              ),
            ],
          ),
          child: LayoutBuilder(
            builder: (context, size) {
              final items = Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Special offer'),
                      style: TextStyle(
                        color: dark ? promoCyan : promoBlue,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.4,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      offer.title,
                      style: TextStyle(
                        fontSize: 30,
                        color: dark ? Colors.white : promoNavy,
                        fontWeight: FontWeight.w800,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (offer.description.isNotEmpty)
                      Text(
                        offer.description,
                        style: TextStyle(
                          height: 1.6,
                          color: dark
                              ? Colors.white70
                              : const Color(0xff56708f),
                        ),
                      ),
                    const SizedBox(height: 24),
                    for (var i = 0; i < offer.items.length; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        child: Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: promoBlue.withValues(alpha: .1),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                switch (offer.items[i]['unit']) {
                                  'm' => Icons.cable,
                                  'month' => Icons.calendar_month_outlined,
                                  _ =>
                                    i == 0
                                        ? Icons.cell_tower_rounded
                                        : Icons.router_outlined,
                                },
                                color: dark ? promoCyan : promoBlue,
                                size: 21,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(
                                offer.itemLabel(offer.items[i]),
                                style: TextStyle(
                                  fontSize: 16,
                                  height: 1.45,
                                  fontWeight: FontWeight.w500,
                                  color: dark ? Colors.white : promoNavy,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.check_circle,
                              color: Color(0xff20bd9e),
                              size: 18,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              );
              final price = Container(
                padding: const EdgeInsets.all(30),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xff153db5), Color(0xff081e53)],
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: SpecialOfferBadge(animation: motion),
                    ),
                    const SizedBox(height: 32),
                    Text(
                      tr('ONLY'),
                      style: const TextStyle(
                        color: promoGold,
                        letterSpacing: 3,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        offer.price,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 65,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -2,
                        ),
                      ),
                    ),
                    const Text(
                      'IQD',
                      style: TextStyle(
                        color: Color(0xffa4c4ff),
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 28),
                    action(
                      'Order Now',
                      Icons.arrow_outward_rounded,
                      uri: whatsapp(offer),
                      primary: true,
                    ),
                    const SizedBox(height: 12),
                    action(
                      'WhatsApp',
                      Icons.chat_bubble_outline,
                      uri: whatsapp(),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      tr(
                        'Confirm availability and installation details with AirLink when ordering.',
                      ),
                      style: const TextStyle(
                        color: Colors.white60,
                        height: 1.5,
                        fontSize: 12,
                      ),
                    ),
                    if (offer.data['expires_at'] != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        '${tr('Offer ends')}: ${DateTime.parse(offer.data['expires_at']).toLocal().toString().substring(0, 16)}',
                        style: const TextStyle(color: promoGold, fontSize: 12),
                      ),
                    ],
                  ],
                ),
              );
              return size.maxWidth >= 800
                  ? IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(flex: 6, child: items),
                          Expanded(flex: 4, child: price),
                        ],
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [items, price],
                    );
            },
          ),
        ),
      ),
    ),
  );

  Widget _heading(String eyebrow, String title, bool dark) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        tr(eyebrow),
        style: TextStyle(
          color: dark ? promoCyan : promoBlue,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.4,
        ),
      ),
      const SizedBox(height: 12),
      Text(
        tr(title),
        style: TextStyle(
          color: dark ? Colors.white : promoNavy,
          fontSize: 28,
          fontWeight: FontWeight.w800,
          height: 1.3,
        ),
      ),
      const SizedBox(height: 26),
    ],
  );

  Widget _packages(bool dark) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1240),
      child: Padding(
        key: packagesKey,
        padding: const EdgeInsets.fromLTRB(22, 56, 22, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _heading('Monthly internet packages', 'Choose your package', dark),
            if (!loading && packages.isEmpty && error == null)
              Text(tr('Contact AirLink for current packages.')),
            LayoutBuilder(
              builder: (context, size) {
                final columns = size.maxWidth >= 1100
                    ? 5
                    : size.maxWidth >= 860
                    ? 3
                    : size.maxWidth >= 520
                    ? 2
                    : 1;
                final width =
                    (size.maxWidth - 16 * (columns - 1)) / columns - .01;
                return Wrap(
                  spacing: 16,
                  runSpacing: 22,
                  children: [
                    for (final package in packages)
                      SizedBox(
                        width: width,
                        child: PackageCard(
                          package: package,
                          dark: dark,
                          animation: motion,
                          subscribe: whatsapp(null, package),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    ),
  );

  Widget _coverage(bool dark) {
    final note = offerText(coverageNote);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1240),
        child: Padding(
          key: coverageKey,
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 56),
          child: Container(
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xff0a1c42), Color(0xff0b3a7a)],
              ),
              borderRadius: BorderRadius.circular(28),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.cell_tower_rounded,
                      color: promoCyan,
                      size: 30,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        tr('Network Coverage'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                if (areas.isNotEmpty) ...[
                  Text(
                    tr('AirLink covers these areas:'),
                    style: const TextStyle(color: Color(0xffb7c8e8)),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    key: const ValueKey('airlink-coverage-areas'),
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final area in areas)
                        Chip(
                          avatar: const Icon(
                            Icons.location_on_rounded,
                            size: 18,
                            color: promoCyan,
                          ),
                          label: Text(offerText(area)),
                          labelStyle: const TextStyle(color: Colors.white),
                          backgroundColor: Colors.white.withValues(alpha: .08),
                          side: BorderSide(
                            color: Colors.white.withValues(alpha: .18),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
                if (note.isNotEmpty) ...[
                  Text(
                    note,
                    style: const TextStyle(color: Colors.white70, height: 1.5),
                  ),
                  const SizedBox(height: 16),
                ],
                Text(
                  tr('Ask AirLink if your home is covered.'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    action(
                      'WhatsApp',
                      Icons.chat_bubble_outline,
                      uri: whatsapp(),
                      primary: true,
                    ),
                    action(
                      'Contact AirLink',
                      Icons.headset_mic_outlined,
                      onTap: contacts.isEmpty ? null : contact,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _allOffers(List<AirLinkOffer> active, bool dark) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1240),
      child: Padding(
        key: offersKey,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 52),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Current offers'),
              style: TextStyle(
                color: dark ? promoCyan : promoBlue,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              tr('Find your next connection.'),
              style: TextStyle(
                color: dark ? Colors.white : promoNavy,
                fontSize: 28,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 26),
            if (!loading && active.isEmpty && error == null)
              Text(
                tr(
                  'No offers are available right now. Contact AirLink for current packages.',
                ),
              ),
            for (final offer in active)
              Card.outlined(
                margin: const EdgeInsets.only(bottom: 14),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.wifi_rounded,
                        color: promoBlue,
                        size: 30,
                      ),
                      const SizedBox(width: 18),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              offer.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 18,
                                height: 1.4,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${offer.price} IQD',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: tr('View offer'),
                        onPressed: () {
                          if (offer.id == active.first.id) {
                            scrollTo(packageKey);
                          } else {
                            showModalBottomSheet<void>(
                              context: context,
                              isScrollControlled: true,
                              useSafeArea: true,
                              showDragHandle: true,
                              builder: (_) => FractionallySizedBox(
                                heightFactor: .9,
                                child: SingleChildScrollView(
                                  child: _package(offer, dark),
                                ),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.arrow_outward_rounded),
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
}

const packageColors = {
  'blue': Color(0xff2563eb),
  'green': Color(0xff16a34a),
  'orange': Color(0xffea580c),
  'purple': Color(0xff7c3aed),
  'navy': Color(0xff1e3a8a),
};

/// The AirLink OS client card colours (client_plan_card.dart).
const clientCardColors = {
  'AirLink Basic': [Color(0xff163456), Color(0xff235a82)],
  'AirLink Plus': [Color(0xff11434c), Color(0xff167a79)],
  'AirLink Pro': [Color(0xff292b66), Color(0xff5251a2)],
  'AirLink Ultra': [Color(0xff432651), Color(0xff7d3d7f)],
  'AirLink Max': [Color(0xff423621), Color(0xff786039)],
};
const packageIcons = {
  'wifi': Icons.wifi_rounded,
  'router': Icons.router_rounded,
  'tower': Icons.cell_tower_rounded,
  'home': Icons.home_rounded,
  'business': Icons.business_rounded,
  'bolt': Icons.bolt_rounded,
};

/// One monthly package: name, Wi-Fi icon, price, the owner's benefits and
/// Subscribe Now. The featured one is raised and glows.
class PackageCard extends StatelessWidget {
  const PackageCard({
    super.key,
    required this.package,
    required this.dark,
    required this.animation,
    this.subscribe,
  });
  final AirLinkPackage package;
  final bool dark;
  final Animation<double> animation;
  final Uri? subscribe;

  AirLinkPackage get data => package;

  Widget subscribeButton(Color color) => SizedBox(
    width: double.infinity,
    child: Link(
      uri: subscribe,
      target: LinkTarget.blank,
      builder: (_, follow) => FilledButton(
        key: ValueKey('airlink-subscribe-${package.id}'),
        onPressed: subscribe == null ? null : follow,
        style: FilledButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: const Color(0xff0b2540),
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        child: Text(
          tr('Subscribe Now'),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final color = packageColors[package.color] ?? promoBlue;
    final featured = package.featured && package.badge.isNotEmpty;
    // Exactly the AirLink OS client card ("Our Cards" in the subscriber
    // app): its colours for Basic, Plus, Pro, Ultra and Max, and the chosen
    // colour for any other package.
    final card = Container(
      key: ValueKey('airlink-package-${package.id}'),
      constraints: const BoxConstraints(minHeight: 190),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors:
              clientCardColors['AirLink ${data.name}'] ??
              clientCardColors[data.name] ??
              [
                Color.lerp(color, const Color(0xff050b16), .55)!,
                Color.lerp(color, const Color(0xff050b16), .25)!,
              ],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: featured ? promoGold : Colors.white24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Flexible(child: AirLinkLogo(width: 112)),
              const Spacer(),
              Icon(
                packageIcons[package.icon] ?? Icons.wifi_rounded,
                color: Colors.white70,
                size: 26,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            package.name,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: subscribeButton(color),
            ),
          ),
          const SizedBox(height: 12),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              '${package.price} IQD',
              textDirection: TextDirection.ltr,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            tr('per month'),
            style: const TextStyle(color: Colors.white70, fontSize: 14),
          ),
          const SizedBox(height: 12),
          // Bottom corner, as on the AirLink OS client card.
          Align(
            alignment: AlignmentDirectional.bottomEnd,
            child: Text(
              tr('Unlimited'),
              key: ValueKey('airlink-unlimited-${package.id}'),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (package.description.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              package.description,
              style: const TextStyle(color: Colors.white70, height: 1.45),
            ),
          ],
          if (package.benefits.isNotEmpty) const SizedBox(height: 10),
          for (final benefit in package.benefits)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.check_circle_rounded,
                    size: 18,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      benefit,
                      style: const TextStyle(color: Colors.white, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    if (!featured) {
      return Padding(padding: const EdgeInsets.only(top: 14), child: card);
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Padding(padding: const EdgeInsets.only(top: 14), child: card),
        PositionedDirectional(
          top: 0,
          end: 18,
          child: AnimatedBuilder(
            animation: animation,
            builder: (_, child) => Container(
              key: ValueKey('airlink-featured-${package.id}'),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: promoGold,
                borderRadius: BorderRadius.circular(30),
                boxShadow: [
                  BoxShadow(
                    color: promoGold.withValues(
                      alpha: .25 + animation.value * .35,
                    ),
                    blurRadius: 10 + animation.value * 10,
                  ),
                ],
              ),
              child: child,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.star_rounded, size: 16, color: promoNavy),
                const SizedBox(width: 4),
                Text(
                  package.badge,
                  style: const TextStyle(
                    color: promoNavy,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class SpecialOfferBadge extends StatelessWidget {
  const SpecialOfferBadge({super.key, required this.animation});
  final Animation<double> animation;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    builder: (_, _) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xffe14250), Color(0xffa51b40)],
        ),
        borderRadius: BorderRadius.circular(50),
        border: Border.all(color: promoGold.withValues(alpha: .65)),
        boxShadow: [
          BoxShadow(
            color: const Color(
              0xffe14250,
            ).withValues(alpha: .18 + animation.value * .14),
            blurRadius: 12 + animation.value * 12,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.auto_awesome, color: promoGold, size: 17),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              tr('Special Offer'),
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class OfferProductImage extends StatelessWidget {
  const OfferProductImage({
    super.key,
    required this.source,
    this.label = '',
    this.fit = BoxFit.contain,
  });
  final String source, label;
  final BoxFit fit;
  @override
  Widget build(BuildContext context) {
    Widget fallback(BuildContext context, Object error, StackTrace? stack) =>
        Icon(
          Icons.router_outlined,
          size: 72,
          color: promoCyan,
          semanticLabel: label,
        );
    if (source == 'asset:tenda-f3.png') {
      // Frame the product inside the transparent margins of its original
      // manufacturer photograph without modifying the source image.
      return FittedBox(
        fit: fit,
        child: SizedBox(
          width: 3000,
          height: 3000,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned(
                left: -2000,
                top: -620,
                width: 7000,
                height: 3996,
                child: Image.asset(
                  'assets/promotions/tenda-f3.png',
                  fit: BoxFit.fill,
                  cacheWidth: 1600,
                  semanticLabel: label,
                  errorBuilder: fallback,
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (source.startsWith('asset:')) {
      return Image.asset(
        'assets/promotions/${source.substring(6)}',
        cacheWidth: 1000,
        fit: fit,
        semanticLabel: label,
        errorBuilder: fallback,
      );
    }
    if (source.startsWith('/api/zos/airlink/assets/')) {
      return Image.network(
        '${Api.base}$source',
        cacheWidth: 1000,
        fit: fit,
        semanticLabel: label,
        errorBuilder: fallback,
      );
    }
    return fallback(context, '', null);
  }
}

class ProductStage extends StatelessWidget {
  const ProductStage({super.key, required this.offer, required this.animation});
  final AirLinkOffer? offer;
  final Animation<double> animation;
  @override
  Widget build(BuildContext context) {
    // Items with a photo, and the cable (drawn when it has no photo).
    final products =
        offer?.items
            .where(
              (item) =>
                  '${item['image'] ?? ''}'.isNotEmpty || item['unit'] == 'm',
            )
            .take(3)
            .toList() ??
        [];
    Widget picture(Map<String, dynamic> item) =>
        '${item['image'] ?? ''}'.isEmpty
        ? CablePicture(label: offerText(item['name']))
        : OfferProductImage(
            source: item['image'],
            label: offerText(item['name']),
          );
    return AspectRatio(
      aspectRatio: 1.18,
      child: LayoutBuilder(
        builder: (context, size) => Stack(
          textDirection: TextDirection.ltr,
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(child: CustomPaint(painter: _PlatformPainter())),
            if (products.isNotEmpty)
              Positioned(
                left: size.maxWidth * .07,
                top: size.maxHeight * .05,
                width: size.maxWidth * .62,
                height: size.maxHeight * .68,
                child: picture(products[0]),
              ),
            if (products.length > 1)
              Positioned(
                right: size.maxWidth * .01,
                top: size.maxHeight * .4,
                width: size.maxWidth * .48,
                height: size.maxHeight * .36,
                child: picture(products[1]),
              ),
            if (products.length > 2)
              Positioned(
                left: size.maxWidth * -.02,
                top: size.maxHeight * .5,
                width: size.maxWidth * .34,
                height: size.maxHeight * .3,
                child: picture(products[2]),
              ),
            if (offer != null)
              Positioned(
                right: 0,
                top: 0,
                child: SpecialOfferBadge(animation: animation),
              ),
            if (offer != null)
              Positioned(
                left: size.maxWidth * .15,
                right: size.maxWidth * .15,
                bottom: size.maxHeight * .01,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 9, sigmaY: 9),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 16,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xff123676).withValues(alpha: .7),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Column(
                        children: [
                          Text(
                            tr('Complete package'),
                            style: const TextStyle(
                              color: Colors.white60,
                              fontSize: 11,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            '${tr('ONLY')} ${offer!.price} IQD',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 22,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A coiled blue network cable with two plugs, for a cable item with no photo.
class CablePicture extends StatelessWidget {
  const CablePicture({super.key, required this.label});
  final String label;
  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: label,
    child: const CustomPaint(painter: _CablePainter(), size: Size.infinite),
  );
}

class _CablePainter extends CustomPainter {
  const _CablePainter();
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final thick = w * .045;
    final center = Offset(w * .46, h * .5);
    final shadow = Paint()
      ..color = const Color(0x66000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
    canvas.drawOval(
      Rect.fromCenter(
        center: center.translate(0, h * .3),
        width: w * .7,
        height: h * .12,
      ),
      shadow,
    );
    Paint cable(Rect area) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = thick
      ..strokeCap = StrokeCap.round
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xff7fd3ff), Color(0xff1f7ae0), Color(0xff0b3f8f)],
      ).createShader(area);
    // The coil: loops stacked a little apart, back to front.
    for (var i = 0; i < 6; i++) {
      final loop = Rect.fromCenter(
        center: center.translate((i - 2.5) * w * .022, (i - 2.5) * h * .012),
        width: w * .58,
        height: h * .66,
      );
      canvas.drawOval(loop, cable(loop));
      canvas.drawOval(
        loop.deflate(thick * .3),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = thick * .18
          ..color = Colors.white.withValues(alpha: .18),
      );
    }
    // Two ends leaving the coil, each with a clear plug and gold pins.
    void end(Offset from, Offset to, double angle) {
      final area = Rect.fromPoints(from, to).inflate(thick);
      canvas.drawPath(
        Path()
          ..moveTo(from.dx, from.dy)
          ..quadraticBezierTo((from.dx + to.dx) / 2, from.dy, to.dx, to.dy),
        cable(area),
      );
      canvas.save();
      canvas.translate(to.dx, to.dy);
      canvas.rotate(angle);
      final boot = Rect.fromLTWH(
        -thick * .2,
        -thick * .75,
        thick * 1.4,
        thick * 1.5,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(boot, Radius.circular(thick * .3)),
        Paint()..color = const Color(0xff1f7ae0),
      );
      final plug = Rect.fromLTWH(
        thick * 1.1,
        -thick * .9,
        thick * 2.2,
        thick * 1.8,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(plug, Radius.circular(thick * .25)),
        Paint()..color = const Color(0xd9e8f1ff),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(plug, Radius.circular(thick * .25)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = Colors.white,
      );
      final pin = Paint()..color = const Color(0xffe0b43c);
      for (var i = 0; i < 4; i++) {
        canvas.drawRect(
          Rect.fromLTWH(
            plug.right - thick * .55,
            plug.top + thick * (.25 + i * .36),
            thick * .4,
            thick * .16,
          ),
          pin,
        );
      }
      canvas.restore();
    }

    end(center.translate(w * .27, h * .05), Offset(w * .8, h * .78), .5);
    end(center.translate(-w * .27, h * .1), Offset(w * .08, h * .86), 2.4);
  }

  @override
  bool shouldRepaint(_CablePainter old) => false;
}

class _PlatformPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCenter(
      center: Offset(size.width * .5, size.height * .76),
      width: size.width * .87,
      height: size.height * .19,
    );
    canvas.drawOval(
      rect.inflate(18),
      Paint()
        ..color = promoCyan.withValues(alpha: .12)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 28),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(rect.left, rect.center.dy, rect.width, size.height * .06),
        const Radius.circular(15),
      ),
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xff193267), Color(0xff0a1532)],
        ).createShader(rect),
    );
    canvas.drawOval(
      rect.shift(Offset(0, size.height * .04)),
      Paint()..color = const Color(0xff0a1736),
    );
    canvas.drawOval(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff4a75d4), Color(0xff1a366d), Color(0xff092246)],
        ).createShader(rect),
    );
    canvas.drawOval(
      rect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = promoCyan.withValues(alpha: .65),
    );
  }

  @override
  bool shouldRepaint(_PlatformPainter old) => false;
}

class _NetworkLandscape extends CustomPainter {
  _NetworkLandscape(this.progress);
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.drawCircle(
      Offset(w * .77, h * .38),
      w * .28,
      Paint()
        ..color = promoBlue.withValues(alpha: .11)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 70),
    );
    for (var layer = 0; layer < 3; layer++) {
      final path = Path()..moveTo(0, h);
      for (var i = 0; i <= 16; i++) {
        final x = i * w / 16;
        final y = h * (.56 + layer * .1) - math.sin(i * 2.7 + layer) * h * .075;
        path.lineTo(x, y);
      }
      path
        ..lineTo(w, h)
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..color = [
            const Color(0xff1f4580),
            const Color(0xff153468),
            const Color(0xff0a2249),
          ][layer].withValues(alpha: .27),
      );
    }
    final random = math.Random(28);
    for (var i = 0; i < 80; i++) {
      final x = w * random.nextDouble(),
          building = 8 + random.nextDouble() * 65;
      final base = h * .93;
      canvas.drawRect(
        Rect.fromLTWH(
          x,
          base - building,
          8 + random.nextDouble() * 13,
          building,
        ),
        Paint()..color = const Color(0xff102547),
      );
      for (var j = 0; j < 3; j++) {
        canvas.drawCircle(
          Offset(x + 4, base - random.nextDouble() * building),
          1,
          Paint()
            ..color = (i % 3 == 0 ? promoGold : promoCyan).withValues(
              alpha: .24,
            ),
        );
      }
    }
    final points = [
      Offset(w * .08, h * .77),
      Offset(w * .34, h * .66),
      Offset(w * .64, h * .8),
      Offset(w * .89, h * .52),
    ];
    for (var i = 0; i < points.length - 1; i++) {
      final from = points[i], to = points[i + 1];
      final path = Path()
        ..moveTo(from.dx, from.dy)
        ..quadraticBezierTo(
          (from.dx + to.dx) / 2,
          math.min(from.dy, to.dy) - h * .15,
          to.dx,
          to.dy,
        );
      canvas.drawPath(
        path,
        Paint()
          ..color = promoCyan.withValues(alpha: .2)
          ..strokeWidth = 1
          ..style = PaintingStyle.stroke,
      );
    }
    for (final p in points) {
      final mast = Path()
        ..moveTo(p.dx - 8, p.dy + 45)
        ..lineTo(p.dx, p.dy)
        ..lineTo(p.dx + 8, p.dy + 45);
      canvas.drawPath(
        mast,
        Paint()
          ..color = promoCyan.withValues(alpha: .3)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
      canvas.drawLine(
        Offset(p.dx - 5, p.dy + 30),
        Offset(p.dx + 5, p.dy + 30),
        Paint()..color = promoCyan.withValues(alpha: .2),
      );
      canvas.drawCircle(p, 3, Paint()..color = promoCyan.withValues(alpha: .8));
      canvas.drawCircle(
        p,
        10 + progress * 18,
        Paint()
          ..color = promoCyan.withValues(alpha: .12 * (1 - progress))
          ..style = PaintingStyle.stroke,
      );
    }
  }

  @override
  bool shouldRepaint(_NetworkLandscape old) => old.progress != progress;
}

/// The five AirLink package cards for the subscriber app. It reads the same
/// owner list as the AirLink Company page, so price changes show here too.
class AirLinkPackageList extends StatefulWidget {
  const AirLinkPackageList({super.key, required this.api});
  final Api api;
  @override
  State<AirLinkPackageList> createState() => _AirLinkPackageListState();
}

class _AirLinkPackageListState extends State<AirLinkPackageList>
    with LanguageRebuild {
  List<AirLinkPackage> packages = [];
  Uri? whatsapp;
  bool failed = false;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    read();
    timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted && TickerMode.valuesOf(context).enabled) read();
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> read() async {
    try {
      final data = await widget.api.request(
        '/zos/airlink/offers',
        retry: false,
      );
      if (!mounted) return;
      final link = Uri.tryParse('${data['contacts']?['whatsapp'] ?? ''}');
      setState(() {
        packages = [
          for (final row in data['packages'] as List? ?? const [])
            AirLinkPackage(Map<String, dynamic>.from(row)),
        ];
        whatsapp =
            link != null && link.scheme == 'https' && link.host == 'wa.me'
            ? link
            : null;
        failed = false;
      });
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  Uri? subscribe(AirLinkPackage package) => whatsapp?.replace(
    queryParameters: {
      'text':
          '${tr('I would like to subscribe to')}: ${package.name} — ${package.price} IQD / ${tr('month')}.',
    },
  );

  @override
  Widget build(BuildContext context) {
    if (packages.isEmpty) return const SizedBox.shrink();
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      key: const ValueKey('airlink-package-list'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr('Monthly internet packages'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 4),
        Text(tr('Choose your package')),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, size) {
            // One card per row, like "Our Cards" below it.
            const columns = 1;
            final width = (size.maxWidth - 14 * (columns - 1)) / columns - .01;
            return Wrap(
              spacing: 14,
              runSpacing: 16,
              children: [
                for (final package in packages)
                  SizedBox(
                    width: width,
                    child: PackageCard(
                      package: package,
                      dark: dark,
                      animation: const AlwaysStoppedAnimation(.5),
                      subscribe: subscribe(package),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 28),
      ],
    );
  }
}
