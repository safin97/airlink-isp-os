import 'dart:async';

import 'package:flutter/material.dart';
import 'package:zos/zos.dart';

import 'airlink_offer.dart';
import 'app_language.dart';
import 'kss_service_pages.dart';
import 'kss_flights.dart' show KssSignIn, iqd;
import 'kss_ads.dart' show kssAdPicture;

Map<String, dynamic> _map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

String _name(Object? words) {
  final map = _map(words);
  return '${map['en'] ?? ''}'.trim().isEmpty ? '' : offerText(map);
}

String _reason(Object error) => error is ZosError
    ? tr(error.message)
    : tr('Something went wrong. Try again.');

String _time(Object? at) {
  final t = DateTime.tryParse('${at ?? ''}')?.toLocal();
  if (t == null) return '';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}

/// What a customer pays for one item now: the offer price while it lasts.
int? kssItemPrice(Map<String, dynamic> item) {
  final ends = DateTime.tryParse('${item['offer_ends'] ?? ''}');
  final offer = ends != null && !ends.isAfter(DateTime.now())
      ? null
      : item['offer_price_iqd'];
  final price = item['price_iqd'];
  final base = offer is num
      ? offer.toInt()
      : (price is num ? price.toInt() : null);
  return base == null
      ? null
      : base + (item['options_extra_iqd'] as num? ?? 0).toInt();
}

/// The items a customer chose in one app. Kept while the page is open, so
/// moving between apps does not empty it.
class KssBasket extends ChangeNotifier {
  KssBasket._();
  static final _baskets = <String, KssBasket>{};
  static void clearAll() {
    for (final basket in _baskets.values) {
      basket.clear();
    }
  }

  factory KssBasket.of(String appId) =>
      _baskets.putIfAbsent(appId, KssBasket._);

  final lines = <String, ({Map<String, dynamic> item, int quantity})>{};

  int get count => lines.values.fold(0, (sum, line) => sum + line.quantity);
  bool get pricesKnown =>
      lines.values.every((l) => kssItemPrice(l.item) != null);
  int get total => lines.values.fold(
    0,
    (sum, l) => sum + (kssItemPrice(l.item) ?? 0) * l.quantity,
  );
  int quantityOf(String id) => lines[id]?.quantity ?? 0;

  void add(Map<String, dynamic> item) =>
      change(item, quantityOf('${item['id']}') + 1);

  void change(Map<String, dynamic> item, int quantity) {
    final id = '${item['id']}';
    if (quantity <= 0) {
      lines.remove(id);
    } else {
      final current = lines[id]?.item;
      lines[id] = (
        item:
            current != null &&
                current.containsKey('selected_options') &&
                !item.containsKey('selected_options')
            ? current
            : item,
        quantity: quantity.clamp(1, 99),
      );
    }
    notifyListeners();
  }

  void clear() {
    lines.clear();
    notifyListeners();
  }
}

/// The bar under an app's items: the basket, and the customer's orders.
class KssBasketBar extends StatelessWidget {
  const KssBasketBar({
    super.key,
    required this.basket,
    required this.client,
    required this.appId,
    required this.title,
  });
  final KssBasket basket;
  final ZosClient client;
  final String appId, title;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: basket,
    builder: (context, _) => Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        FilledButton.icon(
          key: const ValueKey('kss-basket-open'),
          onPressed: basket.count == 0
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => KssBasketPage(
                      basket: basket,
                      client: client,
                      appId: appId,
                      title: title,
                    ),
                  ),
                ),
          icon: Badge(
            isLabelVisible: basket.count > 0,
            label: Text('${basket.count}'),
            child: const Icon(Icons.shopping_basket_outlined),
          ),
          label: Text(
            basket.count == 0
                ? tr('Basket is empty')
                : basket.pricesKnown
                ? '${tr('Basket')} · ${iqd(basket.total)}'
                : tr('Basket'),
          ),
        ),
        OutlinedButton.icon(
          key: const ValueKey('kss-my-orders'),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  KssMyOrders(client: client, appId: appId, title: title),
            ),
          ),
          icon: const Icon(Icons.receipt_long_outlined),
          label: Text(tr('My orders')),
        ),
      ],
    ),
  );
}

class KssBasketPage extends StatefulWidget {
  const KssBasketPage({
    super.key,
    required this.basket,
    required this.client,
    required this.appId,
    required this.title,
  });
  final KssBasket basket;
  final ZosClient client;
  final String appId, title;

  @override
  State<KssBasketPage> createState() => _KssBasketPageState();
}

class _KssBasketPageState extends State<KssBasketPage> {
  final note = TextEditingController(),
      address = TextEditingController(),
      phone = TextEditingController();
  bool busy = false, signing = false;
  String? problem;
  int? sent;

  KssBasket get basket => widget.basket;

  Future<void> order() async {
    if (!widget.client.signedIn) {
      setState(() => signing = true);
      return;
    }
    String? prescriptionId;
    if (basket.lines.values.any(
      (l) => l.item['prescription_required'] == true,
    )) {
      try {
        final result = await widget.client.call(
          '/zos/kss/services/${widget.appId}/documents',
        );
        if (!mounted) return;
        final docs = [
          for (final d in result['documents'] as List? ?? [])
            if (d['status'] == 'approved') _map(d),
        ];
        prescriptionId = await showDialog<String>(
          context: context,
          builder: (c) => SimpleDialog(
            title: Text(tr('Choose an approved prescription')),
            children: [
              if (docs.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    tr(
                      'Upload a prescription and wait for pharmacist approval before ordering.',
                    ),
                  ),
                ),
              for (final d in docs)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(c, '${d['id']}'),
                  child: Text('${d['name']}'),
                ),
            ],
          ),
        );
        if (prescriptionId == null) return;
      } catch (e) {
        if (mounted) setState(() => problem = _reason(e));
        return;
      }
    }
    if (!mounted) return;
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      final data = await widget.client.call(
        '/zos/kss/orders',
        method: 'POST',
        body: {
          'app_id': widget.appId,
          if (prescriptionId != null) 'prescription_id': prescriptionId,
          'lines': [
            for (final e in basket.lines.entries)
              {
                'item_id': e.key,
                'quantity': e.value.quantity,
                if ((e.value.item['selected_options'] as List? ?? [])
                    .isNotEmpty)
                  'options': e.value.item['selected_options'],
              },
          ],
          'note': note.text.trim(),
          'address': address.text.trim(),
          if (phone.text.trim().isNotEmpty) 'phone': phone.text.trim(),
        },
      );
      basket.clear();
      if (mounted) setState(() => sent = (data['orders'] as List).length);
    } catch (e) {
      if (mounted) setState(() => problem = _reason(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('${tr('Basket')} · ${widget.title}')),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: sent != null
              ? Column(
                  key: const ValueKey('kss-basket-sent'),
                  children: [
                    const Icon(
                      Icons.check_circle_outline,
                      size: 56,
                      color: Colors.green,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      tr('Your order is sent.'),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tr(
                        'They will accept it or not, and you can talk with them in My orders.',
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pushReplacement(
                        MaterialPageRoute<void>(
                          builder: (_) => KssMyOrders(
                            client: widget.client,
                            appId: widget.appId,
                            title: widget.title,
                          ),
                        ),
                      ),
                      child: Text(tr('My orders')),
                    ),
                  ],
                )
              : signing
              ? KssSignIn(
                  client: widget.client,
                  onDone: () => setState(() => signing = false),
                )
              : ListenableBuilder(
                  listenable: basket,
                  builder: (context, _) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (basket.count == 0)
                        Text(tr('Basket is empty'))
                      else ...[
                        for (final e in basket.lines.entries)
                          _BasketLine(
                            item: e.value.item,
                            quantity: e.value.quantity,
                            onChange: (q) => basket.change(e.value.item, q),
                          ),
                        const Divider(height: 24),
                        Text(
                          basket.pricesKnown
                              ? '${tr('Total')}: ${iqd(basket.total)}'
                              : '${tr('Total')}: ${iqd(basket.total)} + ${tr('price on request')}',
                          key: const ValueKey('kss-basket-total'),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          key: const ValueKey('kss-basket-address'),
                          controller: address,
                          decoration: InputDecoration(
                            labelText: tr('Address (if they bring it to you)'),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          key: const ValueKey('kss-basket-note'),
                          controller: note,
                          maxLines: 2,
                          decoration: InputDecoration(
                            labelText: tr('Note'),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          key: const ValueKey('kss-basket-phone'),
                          controller: phone,
                          keyboardType: TextInputType.phone,
                          decoration: InputDecoration(
                            labelText: tr('Phone (if not your account phone)'),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                        if (problem != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            problem!,
                            key: const ValueKey('kss-basket-problem'),
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          key: const ValueKey('kss-basket-order'),
                          onPressed: busy ? null : order,
                          icon: const Icon(Icons.send),
                          label: Text(tr('Send the order')),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          tr(
                            'You pay them when you get it, as you agree with them.',
                          ),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
        ),
      ),
    ),
  );
}

class _BasketLine extends StatelessWidget {
  const _BasketLine({
    required this.item,
    required this.quantity,
    required this.onChange,
  });
  final Map<String, dynamic> item;
  final int quantity;
  final ValueChanged<int> onChange;

  @override
  Widget build(BuildContext context) {
    final price = kssItemPrice(item);
    final id = '${item['id']}';
    return ListTile(
      leading: SizedBox(
        width: 48,
        height: 48,
        child: kssAdPicture('${item['image'] ?? ''}', fit: BoxFit.contain),
      ),
      key: ValueKey('kss-basket-line-$id'),
      contentPadding: EdgeInsets.zero,
      title: Text(_name(item['name'])),
      subtitle: Text(price == null ? tr('price on request') : iqd(price)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: ValueKey('kss-basket-less-$id'),
            onPressed: () => onChange(quantity - 1),
            icon: Icon(
              quantity == 1
                  ? Icons.delete_outline
                  : Icons.remove_circle_outline,
            ),
          ),
          Text('$quantity', style: const TextStyle(fontSize: 16)),
          IconButton(
            key: ValueKey('kss-basket-more-$id'),
            onPressed: quantity < 99 ? () => onChange(quantity + 1) : null,
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
      ),
    );
  }
}

String _statusWord(String status) => switch (status) {
  'new' => 'Waiting for an answer',
  'accepted' => 'Accepted',
  'refused' => 'Not accepted',
  'done' => 'Done',
  'cancelled' => 'Cancelled',
  _ => status,
};

Color _statusColor(String status) => switch (status) {
  'accepted' => const Color(0xff1e88e5),
  'done' => const Color(0xff2e7d32),
  'refused' || 'cancelled' => const Color(0xffc62828),
  _ => const Color(0xffef6c00),
};

String _summary(Map<String, dynamic> order) => [
  for (final line in order['lines'] as List? ?? const [])
    '${line['quantity']} × ${_name(line['name'])}',
].join(', ');

class _OrderTile extends StatelessWidget {
  const _OrderTile({
    required this.order,
    required this.onTap,
    this.office = false,
  });
  final Map<String, dynamic> order;
  final VoidCallback onTap;
  final bool office;

  @override
  Widget build(BuildContext context) {
    final status = '${order['status']}';
    final unread = order['unread'] is int ? order['unread'] as int : 0;
    final contact = _map(order['contact']);
    return Card(
      key: ValueKey('kss-order-${order['id']}'),
      child: ListTile(
        onTap: onTap,
        title: Text(_summary(order)),
        subtitle: Text(
          [
            if (office) '${contact['name'] ?? ''} · ${contact['phone'] ?? ''}',
            '${tr(_statusWord(status))} · ${_time(order['created_at'])}',
            if (order['total_iqd'] != null) iqd(order['total_iqd']),
            if (order['wallet_paid'] == true) tr('Wallet payment received'),
          ].join('\n'),
        ),
        isThreeLine: office,
        leading: Icon(Icons.receipt_long, color: _statusColor(status)),
        trailing: Badge(
          key: ValueKey('kss-order-unread-${order['id']}'),
          isLabelVisible: unread > 0,
          label: Text('$unread'),
          child: const Icon(Icons.chat_bubble_outline),
        ),
      ),
    );
  }
}

/// The customer's orders in one app.
class KssMyOrders extends StatefulWidget {
  const KssMyOrders({
    super.key,
    required this.client,
    required this.appId,
    required this.title,
  });
  final ZosClient client;
  final String appId, title;

  @override
  State<KssMyOrders> createState() => _KssMyOrdersState();
}

class _KssMyOrdersState extends State<KssMyOrders> {
  List<Map<String, dynamic>>? orders;
  String? problem;

  @override
  void initState() {
    super.initState();
    if (widget.client.signedIn) unawaited(load());
  }

  Future<void> load() async {
    try {
      final data = await widget.client.call('/zos/kss/orders/mine');
      if (!mounted) return;
      setState(() {
        problem = null;
        orders = [
          for (final o in data['orders'] as List)
            if (o['app_id'] == widget.appId) _map(o),
        ];
      });
    } catch (e) {
      if (mounted) setState(() => problem = _reason(e));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text('${tr('My orders')} · ${widget.title}'),
      actions: [
        IconButton(
          tooltip: tr('Refresh'),
          onPressed: load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: !widget.client.signedIn
            ? Padding(
                padding: const EdgeInsets.all(20),
                child: KssSignIn(
                  client: widget.client,
                  onDone: () {
                    setState(() {});
                    unawaited(load());
                  },
                ),
              )
            : problem != null
            ? Center(child: Text(problem!))
            : orders == null
            ? const Center(child: CircularProgressIndicator())
            : orders!.isEmpty
            ? Center(child: Text(tr('No orders yet.')))
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  for (final o in orders!)
                    _OrderTile(
                      order: o,
                      onTap: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => KssOrderChat(
                              client: widget.client,
                              orderId: '${o['id']}',
                              office: false,
                            ),
                          ),
                        );
                        await load();
                      },
                    ),
                ],
              ),
      ),
    ),
  );
}

/// One order with its messages. The office also accepts, refuses or
/// finishes it.
class KssOrderChat extends StatefulWidget {
  const KssOrderChat({
    super.key,
    required this.client,
    required this.orderId,
    required this.office,
    this.every = const Duration(seconds: 5),
  });
  final ZosClient client;
  final String orderId;
  final bool office;
  final Duration every;

  @override
  State<KssOrderChat> createState() => _KssOrderChatState();
}

class _KssOrderChatState extends State<KssOrderChat> {
  final text = TextEditingController();
  Map<String, dynamic>? order;
  Timer? timer;
  bool busy = false;
  String? problem;

  String get path => widget.office
      ? '/zos/kss/orders/manage/${widget.orderId}'
      : '/zos/kss/orders/mine/${widget.orderId}';

  @override
  void initState() {
    super.initState();
    unawaited(load());
    timer = Timer.periodic(widget.every, (_) => unawaited(load()));
  }

  @override
  void dispose() {
    timer?.cancel();
    text.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final data = await widget.client.call(path);
      if (mounted) setState(() => order = _map(data));
    } catch (e) {
      if (mounted && order == null) setState(() => problem = _reason(e));
    }
  }

  Future<void> post(String what, [Map<String, dynamic>? body]) async {
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      final data = await widget.client.call(
        '$path/$what',
        method: 'POST',
        body: body,
      );
      if (mounted) setState(() => order = _map(data));
    } catch (e) {
      if (mounted) setState(() => problem = _reason(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> send() async {
    final words = text.text.trim();
    if (words.isEmpty) return;
    await post('messages', {'text': words});
    if (problem == null) text.clear();
  }

  Future<void> answer(String what, String title) async {
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr(title)),
        content: TextField(
          key: const ValueKey('kss-order-answer-note'),
          controller: note,
          maxLines: 3,
          decoration: InputDecoration(
            labelText: tr('Message to the customer (optional)'),
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            key: const ValueKey('kss-order-answer-ok'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr(title)),
          ),
        ],
      ),
    );
    if (ok == true) await post(what, {'note': note.text.trim()});
  }

  @override
  Widget build(BuildContext context) {
    final o = order;
    final status = '${o?['status'] ?? ''}';
    final contact = _map(o?['contact']);
    final messages = [
      for (final m in o?['messages'] as List? ?? const []) _map(m),
    ];
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Order'))),
      body: o == null
          ? Center(
              child: problem == null
                  ? const CircularProgressIndicator()
                  : Text(problem!),
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  children: [
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          Text(
                            tr(_statusWord(status)),
                            key: ValueKey('kss-order-status-$status'),
                            style: TextStyle(
                              color: _statusColor(status),
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 8),
                          for (final line in o['lines'] as List? ?? const [])
                            Text(
                              '${line['quantity']} × ${_name(line['name'])}'
                              '${line['price_iqd'] == null ? ' · ${tr('price on request')}' : ' · ${iqd(line['price_iqd'])}'}',
                            ),
                          if (o['total_iqd'] != null)
                            Text(
                              '${tr('Total')}: ${iqd(o['total_iqd'])}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          if ((contact['service_fee_iqd'] as num? ?? 0) > 0)
                            Text(
                              '${tr('Service fee (IQD)')}: ${contact['service_fee_iqd']}',
                            ),
                          if (_map(contact['courier']).isNotEmpty) ...[
                            ListTile(
                              leading: const Icon(
                                Icons.local_shipping_outlined,
                              ),
                              title: Text(
                                '${_map(contact['courier'])['name']}',
                              ),
                              subtitle: Text(
                                '${_map(contact['courier'])['phone']} · ${_map(contact['courier'])['plate']}',
                              ),
                            ),
                            if (_map(contact['courier'])['lat'] != null)
                              MiniMap(
                                lat: (_map(contact['courier'])['lat'] as num)
                                    .toDouble(),
                                lng: (_map(contact['courier'])['lng'] as num)
                                    .toDouble(),
                              ),
                            if (contact['estimated_minutes'] != null)
                              Text(
                                '${tr('Provider delivery estimate')}: ${contact['estimated_minutes']} ${tr('minutes')}',
                              ),
                          ],
                          if (!widget.office && status == 'done')
                            TextButton.icon(
                              onPressed: () => miniPush(
                                context,
                                'Verified reviews',
                                KssReviews(
                                  client: widget.client,
                                  appId: '${o['app_id']}',
                                  target: 'app:${o['app_id']}',
                                  reference: '${o['id']}',
                                ),
                              ),
                              icon: const Icon(Icons.storefront_outlined),
                              label: Text(tr('Rate store or restaurant')),
                            ),
                          if (!widget.office && status == 'done')
                            for (final line in o['lines'] as List? ?? [])
                              TextButton.icon(
                                onPressed: () => miniPush(
                                  context,
                                  'Verified reviews',
                                  KssReviews(
                                    client: widget.client,
                                    appId: '${o['app_id']}',
                                    target: '${line['item_id']}',
                                    reference: '${o['id']}',
                                  ),
                                ),
                                icon: const Icon(Icons.star_border),
                                label: Text(tr('Rate purchase')),
                              ),
                          if (widget.office && status == 'accepted')
                            TextButton.icon(
                              icon: const Icon(Icons.local_shipping_outlined),
                              label: Text(tr('Assign courier')),
                              onPressed: () async {
                                final driver = TextEditingController(),
                                    eta = TextEditingController();
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (c) => AlertDialog(
                                    title: Text(tr('Assign courier')),
                                    content: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        TextField(
                                          controller: driver,
                                          decoration: InputDecoration(
                                            labelText: tr('Courier driver ID'),
                                          ),
                                        ),
                                        TextField(
                                          controller: eta,
                                          keyboardType: TextInputType.number,
                                          decoration: InputDecoration(
                                            labelText: tr(
                                              'Estimated delivery minutes (optional)',
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(c, false),
                                        child: Text(tr('Back')),
                                      ),
                                      FilledButton(
                                        onPressed: () => Navigator.pop(c, true),
                                        child: Text(tr('Save')),
                                      ),
                                    ],
                                  ),
                                );
                                if (ok == true) {
                                  await post('courier', {
                                    'driver_id': driver.text.trim(),
                                    'estimated_minutes': int.tryParse(eta.text),
                                  });
                                }
                                driver.dispose();
                                eta.dispose();
                              },
                            ),
                          if (widget.office) ...[
                            const SizedBox(height: 8),
                            SelectableText(
                              [
                                '${tr('Customer')}: ${contact['name'] ?? ''} · ${contact['phone'] ?? ''}',
                                if ('${contact['address'] ?? ''}'.isNotEmpty)
                                  '${tr('Address')}: ${contact['address']}',
                              ].join('\n'),
                            ),
                          ],
                          if ('${o['note'] ?? ''}'.isNotEmpty)
                            Text('${tr('Note')}: ${o['note']}'),
                          if (widget.office &&
                              {'new', 'accepted'}.contains(status)) ...[
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                if (status == 'new')
                                  FilledButton.icon(
                                    key: const ValueKey('kss-order-accept'),
                                    onPressed: busy
                                        ? null
                                        : () => answer('accept', 'Accept'),
                                    icon: const Icon(Icons.check),
                                    label: Text(tr('Accept')),
                                  ),
                                if (status == 'accepted')
                                  FilledButton.icon(
                                    key: const ValueKey('kss-order-done'),
                                    onPressed: busy
                                        ? null
                                        : () => answer('done', 'Done'),
                                    icon: const Icon(Icons.done_all),
                                    label: Text(tr('Done')),
                                  ),
                                OutlinedButton.icon(
                                  key: const ValueKey('kss-order-refuse'),
                                  onPressed: busy
                                      ? null
                                      : () => answer('refuse', 'Do not accept'),
                                  icon: const Icon(Icons.close),
                                  label: Text(tr('Do not accept')),
                                ),
                              ],
                            ),
                          ],
                          if (!widget.office && status == 'new')
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton(
                                key: const ValueKey('kss-order-cancel'),
                                onPressed: busy ? null : () => post('cancel'),
                                child: Text(tr('Cancel order')),
                              ),
                            ),
                          const Divider(height: 28),
                          Text(
                            tr('Messages'),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          if (messages.isEmpty)
                            Text(
                              tr('No messages yet.'),
                              style: TextStyle(color: scheme.outline),
                            ),
                          for (final m in messages)
                            _Bubble(
                              message: m,
                              mine: (m['from'] == 'office') == widget.office,
                            ),
                        ],
                      ),
                    ),
                    if (problem != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text(
                          problem!,
                          key: const ValueKey('kss-order-problem'),
                          style: TextStyle(color: scheme.error),
                        ),
                      ),
                    if (status != 'cancelled')
                      SafeArea(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  key: const ValueKey('kss-order-message'),
                                  controller: text,
                                  minLines: 1,
                                  maxLines: 4,
                                  maxLength: 1000,
                                  decoration: InputDecoration(
                                    hintText: tr('Write a message'),
                                    counterText: '',
                                    border: const OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              IconButton.filled(
                                key: const ValueKey('kss-order-send'),
                                tooltip: tr('Send'),
                                onPressed: busy ? null : send,
                                icon: const Icon(Icons.send),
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
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, required this.mine});
  final Map<String, dynamic> message;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name = '${message['name'] ?? ''}';
    return Align(
      alignment: mine
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Container(
        key: ValueKey('kss-order-msg-${message['id']}'),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: const BoxConstraints(maxWidth: 460),
        decoration: BoxDecoration(
          color: mine
              ? scheme.primaryContainer
              : scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!mine && name.isNotEmpty)
              Text(
                name,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            SelectableText('${message['text']}'),
            Text(
              _time(message['created_at']),
              style: TextStyle(fontSize: 11, color: scheme.outline),
            ),
          ],
        ),
      ),
    );
  }
}

/// KSS office → the orders of the items this account runs.
class KssOrdersOffice extends StatefulWidget {
  const KssOrdersOffice({super.key, required this.client, this.titles});
  final ZosClient client;

  /// App names by id, to show which app an order is from.
  final Map<String, String>? titles;

  @override
  State<KssOrdersOffice> createState() => _KssOrdersOfficeState();
}

class _KssOrdersOfficeState extends State<KssOrdersOffice> {
  List<Map<String, dynamic>>? orders;
  String show = 'open';
  String? problem;

  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  Future<void> load() async {
    try {
      final data = await widget.client.call('/zos/kss/orders/manage');
      if (!mounted) return;
      setState(() {
        problem = null;
        orders = [for (final o in data['orders'] as List) _map(o)];
      });
    } catch (e) {
      if (mounted) setState(() => problem = _reason(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = [
      for (final o in orders ?? const <Map<String, dynamic>>[])
        if (show == 'all' ||
            {'new', 'accepted'}.contains(o['status']) ||
            (o['unread'] is int && (o['unread'] as int) > 0))
          o,
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Orders')),
        actions: [
          IconButton(
            tooltip: tr('Refresh'),
            onPressed: load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'open', label: Text(tr('Open'))),
                  ButtonSegment(value: 'all', label: Text(tr('All'))),
                ],
                selected: {show},
                onSelectionChanged: (v) => setState(() => show = v.first),
              ),
              const SizedBox(height: 12),
              if (problem != null)
                Text(problem!)
              else if (orders == null)
                const Center(child: CircularProgressIndicator())
              else if (list.isEmpty)
                Text(
                  tr('No orders yet.'),
                  key: const ValueKey('kss-orders-empty'),
                )
              else
                for (final o in list) ...[
                  if (widget.titles?[o['app_id']] != null)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 4),
                      child: Text(
                        widget.titles![o['app_id']]!,
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ),
                  _OrderTile(
                    order: o,
                    office: true,
                    onTap: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => KssOrderChat(
                            client: widget.client,
                            orderId: '${o['id']}',
                            office: true,
                          ),
                        ),
                      );
                      await load();
                    },
                  ),
                ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The office's Orders button, with how many need an answer.
class KssOrdersButton extends StatefulWidget {
  const KssOrdersButton({super.key, required this.client, this.titles});
  final ZosClient client;
  final Map<String, String>? titles;

  @override
  State<KssOrdersButton> createState() => _KssOrdersButtonState();
}

class _KssOrdersButtonState extends State<KssOrdersButton> {
  int waiting = 0;

  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  Future<void> load() async {
    try {
      final data = await widget.client.call('/zos/kss/orders/manage');
      if (mounted) setState(() => waiting = data['waiting'] as int? ?? 0);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => FloatingActionButton.extended(
    key: const ValueKey('kss-orders-office'),
    heroTag: 'kss-orders',
    onPressed: () async {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              KssOrdersOffice(client: widget.client, titles: widget.titles),
        ),
      );
      await load();
    },
    icon: Badge(
      isLabelVisible: waiting > 0,
      label: Text('$waiting'),
      child: const Icon(Icons.receipt_long),
    ),
    label: Text(tr('Orders')),
  );
}
