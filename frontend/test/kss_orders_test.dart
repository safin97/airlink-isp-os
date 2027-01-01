import 'dart:convert';

import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/app_workspace.dart';
import 'package:airlink_isp_os/kss_apps.dart';
import 'package:airlink_isp_os/kss_orders.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zos/zos.dart';

http.Response reply(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, String> words(String en) => {
  'en': en,
  'ku': '',
  'ckb': '',
  'ar': '',
};

const app = WorkspaceAppDefinition(
  id: 'bakery',
  name: 'Bakery',
  description: '',
  path: '/KSS?app=bakery',
  icon: Icons.store,
  colors: [Colors.orange, Colors.deepOrange],
);

Map<String, dynamic> order(String status, List<Map<String, dynamic>> chat) => {
  'id': 'o1',
  'app_id': 'bakery',
  'status': status,
  'lines': [
    {
      'item_id': 'cake',
      'name': words('Cake'),
      'price_iqd': 8000,
      'quantity': 2,
    },
  ],
  'total_iqd': 16000,
  'contact': {'name': 'Ali', 'phone': '07701230000', 'address': 'Duhok'},
  'note': null,
  'unread': 0,
  'created_at': '2026-12-30T10:00:00+00:00',
  'messages': chat,
};

void main() {
  test('expired legacy discounts use the regular price in all item views', () {
    expect(
      kssItemPrice({
        'price_iqd': 4000,
        'offer_price_iqd': 3000,
        'offer_ends': '2020-01-01T00:00:00Z',
      }),
      4000,
    );
    expect(
      kssItemPrice({
        'price_iqd': 4000,
        'offer_price_iqd': 3000,
        'offer_ends': '2099-01-01T00:00:00Z',
      }),
      3000,
    );
  });

  testWidgets('add items to the basket, sign in and send the order', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    KssBasket.of('bakery').clear();
    final api = Api(
      client: MockClient(
        (r) async => reply({
          'items': [
            {
              'id': 'cake',
              'name': words('Cake'),
              'price_iqd': 10000,
              'offer_price_iqd': 8000,
              'offer_ends': kssOfferEnd('2099-01-31'),
            },
            {'id': 'bread', 'name': words('Bread'), 'price_iqd': 1000},
          ],
          'phone': '',
          'whatsapp': '',
        }),
      ),
    );
    Object? sent;
    final client = ZosClient(
      storageKey: 'zos.customer',
      store: MemoryStore(),
      client: MockClient((r) async {
        final key = '${r.method} ${r.url.path}';
        if (key == 'POST /api/zos/customer/login') {
          return reply({'token': 't1'});
        }
        if (key == 'POST /api/zos/kss/orders') {
          sent = jsonDecode(r.body);
          return reply({
            'orders': [order('new', [])],
          }, 201);
        }
        return reply({'detail': 'no'}, 404);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KssItemsPage(app: app, api: api, client: client),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Basket is empty'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('kss-item-add-cake')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('kss-item-more-cake')));
    await tester.tap(find.byKey(const ValueKey('kss-item-add-bread')));
    await tester.pump();
    expect(find.text('2 in basket'), findsOneWidget);
    // The offer price counts: 2 × 8,000 + 1,000.
    expect(find.text('Basket · 17,000 IQD'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('kss-basket-open')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('kss-basket-less-bread')));
    await tester.pump();
    expect(find.text('Total: 16,000 IQD'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('kss-basket-address')),
      'Duhok',
    );
    await tester.tap(find.byKey(const ValueKey('kss-basket-order')));
    await tester.pumpAndSettle();
    // Not signed in yet: the KSS account comes first.
    await tester.enterText(
      find.byKey(const ValueKey('kss-flights-phone')),
      '07701230000',
    );
    await tester.enterText(
      find.byKey(const ValueKey('kss-flights-password')),
      'customer-1',
    );
    await tester.tap(find.byKey(const ValueKey('kss-flights-sign-in')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('kss-basket-address')))
          .controller!
          .text,
      'Duhok',
    );
    await tester.tap(find.byKey(const ValueKey('kss-basket-order')));
    await tester.pumpAndSettle();
    expect(sent, {
      'app_id': 'bakery',
      'lines': [
        {'item_id': 'cake', 'quantity': 2},
      ],
      'note': '',
      'address': 'Duhok',
    });
    expect(find.byKey(const ValueKey('kss-basket-sent')), findsOneWidget);
    expect(KssBasket.of('bakery').count, 0);
  });

  testWidgets('the office accepts an order and talks with the customer', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var status = 'new';
    final chat = <Map<String, dynamic>>[];
    final bodies = <String, Object?>{};
    final client = ZosClient(
      storageKey: 'zos.office',
      store: MemoryStore()..write('zos.office', 'saved'),
      client: MockClient((r) async {
        final key = '${r.method} ${r.url.path}';
        if (r.body.isNotEmpty) bodies[key] = jsonDecode(r.body);
        switch (key) {
          case 'GET /api/zos/kss/orders/manage':
            return reply({
              'orders': [
                {...order(status, []), 'unread': 1},
              ],
              'waiting': 1,
            });
          case 'POST /api/zos/kss/orders/manage/o1/accept':
            status = 'accepted';
            final note = (bodies[key] as Map)['note'];
            if ('$note'.isNotEmpty) {
              chat.add({
                'id': 'm${chat.length}',
                'from': 'office',
                'text': note,
                'name': 'Bob',
                'created_at': '2026-12-30T10:05:00+00:00',
              });
            }
          case 'POST /api/zos/kss/orders/manage/o1/messages':
            chat.add({
              'id': 'm${chat.length}',
              'from': 'office',
              'text': (bodies[key] as Map)['text'],
              'name': 'Bob',
              'created_at': '2026-12-30T10:06:00+00:00',
            });
        }
        return reply(
          order(status, [
            {
              'id': 'c0',
              'from': 'customer',
              'text': 'Is it fresh?',
              'name': '',
              'created_at': '2026-12-30T10:01:00+00:00',
            },
            ...chat,
          ]),
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(floatingActionButton: KssOrdersButton(client: client)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget); // one order waits for an answer
    await tester.tap(find.byKey(const ValueKey('kss-orders-office')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ali · 07701230000'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('kss-order-o1')));
    await tester.pumpAndSettle();
    expect(find.text('Is it fresh?'), findsOneWidget);
    expect(find.textContaining('Address: Duhok'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('kss-order-accept')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('kss-order-answer-note')),
      'Yes, baked today.',
    );
    await tester.tap(find.byKey(const ValueKey('kss-order-answer-ok')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('kss-order-status-accepted')),
      findsOneWidget,
    );
    expect(find.text('Yes, baked today.'), findsOneWidget);
    expect(find.byKey(const ValueKey('kss-order-done')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('kss-order-message')),
      'Ready at 5.',
    );
    await tester.tap(find.byKey(const ValueKey('kss-order-send')));
    await tester.pumpAndSettle();
    expect(bodies['POST /api/zos/kss/orders/manage/o1/messages'], {
      'text': 'Ready at 5.',
    });
    expect(find.text('Ready at 5.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the customer reads the answer in My orders', (tester) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final client = ZosClient(
      storageKey: 'zos.customer',
      store: MemoryStore()..write('zos.customer', 'saved'),
      client: MockClient((r) async {
        if (r.url.path == '/api/zos/kss/orders/mine') {
          return reply({
            'orders': [
              {...order('accepted', []), 'unread': 1},
              {...order('new', []), 'id': 'other', 'app_id': 'cafe'},
            ],
          });
        }
        return reply(
          order('accepted', [
            {
              'id': 'm1',
              'from': 'office',
              'text': 'Ready in 20 minutes.',
              'name': 'Bob',
              'created_at': '2026-12-30T10:05:00+00:00',
            },
          ]),
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: KssMyOrders(client: client, appId: 'bakery', title: 'Bakery'),
      ),
    );
    await tester.pumpAndSettle();
    // Only this app's orders.
    expect(find.byKey(const ValueKey('kss-order-o1')), findsOneWidget);
    expect(find.byKey(const ValueKey('kss-order-other')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('kss-order-o1')));
    await tester.pumpAndSettle();
    expect(find.text('Ready in 20 minutes.'), findsOneWidget);
    expect(find.text('Bob'), findsOneWidget);
    expect(find.byKey(const ValueKey('kss-order-accept')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
