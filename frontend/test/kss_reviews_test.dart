import 'dart:convert';
import 'package:airlink_isp_os/kss_service_pages.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zos/zos.dart';

void main() {
  testWidgets(
    'Restaurant review uses the completed order and displays server aggregate',
    (tester) async {
      Map<String, dynamic>? posted;
      final client = ZosClient(
        storageKey: 'test',
        store: MemoryStore(),
        client: MockClient((r) async {
          if (r.method == 'POST') {
            posted = jsonDecode(r.body);
            return http.Response('{"ok":true}', 201);
          }
          expect(
            r.url.path,
            '/api/zos/kss/services/restaurant/reviews/app:restaurant',
          );
          return http.Response(
            jsonEncode(
              posted == null
                  ? {'reviews': [], 'rating': null, 'review_count': 0}
                  : {
                      'reviews': [
                        {
                          'rating': 4,
                          'text': 'Good service',
                          'created_at': '2026-12-31T15:00:00Z',
                        },
                      ],
                      'rating': 4.0,
                      'review_count': 1,
                    },
            ),
            200,
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KssReviews(
              client: client,
              appId: 'restaurant',
              target: 'app:restaurant',
              reference: 'completed-order',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No reviews yet.'), findsOneWidget);
      await tester.tap(find.byTooltip('4'));
      await tester.enterText(find.byType(TextField), 'Good service');
      await tester.tap(find.text('Submit review'));
      await tester.pumpAndSettle();
      expect(posted, {
        'reference': 'completed-order',
        'target': 'app:restaurant',
        'rating': 4,
        'text': 'Good service',
      });
      expect(find.text('★ 4.0 / 5 · 1 Verified reviews'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      client.client.close();
    },
  );
}
