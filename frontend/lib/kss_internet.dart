import 'package:flutter/material.dart';
import 'api.dart';
import 'app_language.dart';
import 'client_portal.dart';
import 'kss_session.dart';
import 'kss_subscription_soft.dart';

/// Keeps the legacy ISP cookie portal separate from the shared KSS identity.
class KssInternetApi extends Api {
  KssInternetApi(this.session, {super.client});
  final KssSession session;
  @override
  Future<dynamic> request(
    String path, {
    String method = 'GET',
    Object? body,
    bool retry = true,
    bool binary = false,
    Map<String, String> headers = const {},
  }) {
    if (!path.startsWith('/client/')) {
      throw ApiException('Unsupported Internet request', 400);
    }
    final credential = session.client.token;
    if (credential == null) throw ApiException('Sign in to continue', 401);
    return super.request(
      '/zos/kss/internet${path.substring('/client'.length)}',
      method: method,
      body: body,
      retry: false,
      binary: binary,
      headers: {...headers, 'Authorization': 'Bearer $credential'},
    );
  }
}

class KssInternetPage extends StatelessWidget {
  const KssInternetPage({
    super.key,
    required this.session,
    this.tabs,
    this.api,
  });
  final KssSession session;
  final ClientTabs? tabs;

  /// Tests pass their own; by default each linked portal makes and closes one.
  final KssInternetApi? api;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) => session.user == null
        ? Center(
            child: FilledButton.icon(
              onPressed: () => session.signIn(context),
              icon: const Icon(Icons.person_outline),
              label: Text(tr('Sign in to continue')),
            ),
          )
        : _LinkedPortal(
            key: ValueKey(session.user!['id']),
            session: session,
            tabs: tabs,
            api: api,
          ),
  );
}

class _LinkedPortal extends StatefulWidget {
  const _LinkedPortal({super.key, required this.session, this.tabs, this.api});
  final KssSession session;
  final ClientTabs? tabs;
  final KssInternetApi? api;
  @override
  State<_LinkedPortal> createState() => _LinkedPortalState();
}

class _LinkedPortalState extends State<_LinkedPortal> {
  late final api = widget.api ?? KssInternetApi(widget.session);
  @override
  void dispose() {
    if (widget.api == null) api.client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClientPortal(
    api: api,
    embedded: true,
    kssLinked: true,
    tabs: widget.tabs,
  );
}

/// The AirLink Company app: one navigation bar. Before the subscription is
/// connected it shows Offers and Subscription; after, the subscription's own
/// Home, Packages and Support tabs take Subscription's place beside Offers.
class KssInternetTabs extends StatefulWidget {
  const KssInternetTabs({
    super.key,
    required this.session,
    required this.offers,
    this.api,
  });
  final KssSession session;
  final WidgetBuilder offers;
  final KssInternetApi? api;
  @override
  State<KssInternetTabs> createState() => _KssInternetTabsState();
}

class _KssInternetTabsState extends State<KssInternetTabs> {
  final tabs = ClientTabs();
  bool subscription = false, opened = false;

  @override
  void initState() {
    super.initState();
    tabs.addListener(changed);
  }

  void changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    tabs.dispose();
    super.dispose();
  }

  void select(int index) => setState(() {
    subscription = index > 0;
    opened |= subscription;
    if (subscription && tabs.signedIn) tabs.select(index - 1);
  });

  @override
  Widget build(BuildContext context) {
    final signedIn = tabs.signedIn && widget.session.user != null;
    final destinations = [
      ('Offers', Icons.local_offer_outlined),
      if (signedIn) ...[
        ('Home', Icons.home_rounded),
        ('Packages', Icons.credit_card_rounded),
        ('Support', Icons.support_agent_rounded),
      ] else
        ('Subscription', Icons.router_outlined),
    ];
    return Scaffold(
      body: IndexedStack(
        index: subscription ? 1 : 0,
        children: [
          TickerMode(
            enabled: !subscription,
            child: Builder(builder: widget.offers),
          ),
          TickerMode(
            enabled: subscription,
            child: opened
                ? KssInternetPage(
                    session: widget.session,
                    tabs: tabs,
                    api: widget.api,
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        key: const ValueKey('mini-app-navigation'),
        // After connecting, the bar matches the Soft subscription screens.
        backgroundColor: signedIn ? SoftPalette.of(context).background : null,
        surfaceTintColor: signedIn ? Colors.transparent : null,
        indicatorColor: signedIn
            ? Color.lerp(
                SoftPalette.of(context).background,
                SoftPalette.of(context).shade,
                .7,
              )
            : null,
        selectedIndex: !subscription
            ? 0
            : signedIn
            ? 1 + tabs.tab.clamp(0, 2)
            : 1,
        onDestinationSelected: select,
        destinations: [
          for (final (label, icon) in destinations)
            NavigationDestination(icon: Icon(icon), label: tr(label)),
        ],
      ),
    );
  }
}
