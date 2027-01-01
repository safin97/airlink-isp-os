import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zos/zos.dart';
import 'package:zos/src/bus_tickets.dart';
import 'helpers.dart';

void main() {
  testWidgets(
    'Scanning previews a ticket; boarding needs deliberate cash confirmation',
    (tester) async {
      screen(tester, const Size(390, 1000), addTearDown);
      var boarded = false;
      final fake = FakeZos((method, path, body, token) {
        if (path.endsWith('/departures')) return (200, {'departures': []});
        if (path.endsWith('/check-in')) {
          expect(body!['cash_received'], true);
          expect(body['version'], 4);
          boarded = true;
        }
        if (path.endsWith('/lookup') || path.endsWith('/check-in')) {
          return (
            200,
            {
              'id': 'ticket',
              'version': boarded ? 5 : 4,
              'status': boarded ? 'checked_in' : 'confirmed',
              'origin': 'Zakho',
              'destination': 'Duhok',
              'departure_at': '2026-12-31T15:00:00Z',
              'passengers': ['Passenger'],
              'seats': [4],
              'total_iqd': 3000,
              'wallet_paid': false,
              'cash_received': boarded,
              'can_board': !boarded,
            },
          );
        }
        return null;
      });
      await tester.pumpWidget(
        MaterialApp(
          home: ZosFrame(
            language: ZosLanguage.english,
            child: ZosBusTickets(client: fake.client()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('bus-ticket-code')),
        'kss://reservation/test',
      );
      await tester.tap(find.text('Check ticket'));
      await tester.pumpAndSettle();
      expect(boarded, isFalse);
      expect(find.text('Seat 4 · Passenger'), findsOneWidget);
      final confirm = find.widgetWithText(FilledButton, 'Confirm boarding');
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(boarded, isTrue);
      expect(find.text('Boarding confirmed'), findsOneWidget);
      expect(find.text('Confirm boarding'), findsNothing);
      expect(find.text('Paid with KSS Wallet'), findsNothing);
    },
  );

  testWidgets('Editing ticket text discards the previously verified preview', (
    tester,
  ) async {
    screen(tester, const Size(390, 1000), addTearDown);
    final fake = FakeZos(
      (method, path, body, token) => path.endsWith('/departures')
          ? (200, {'departures': []})
          : (
              200,
              {
                'id': 'ticket',
                'version': 1,
                'status': 'confirmed',
                'origin': 'Zakho',
                'destination': 'Duhok',
                'departure_at': '2026-12-31T15:00:00Z',
                'passengers': ['Passenger'],
                'seats': [1],
                'total_iqd': 3000,
                'wallet_paid': true,
                'cash_received': false,
                'can_board': true,
              },
            ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ZosFrame(
          language: ZosLanguage.english,
          child: ZosBusTickets(client: fake.client()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final input = find.byKey(const ValueKey('bus-ticket-code'));
    await tester.enterText(input, 'kss://reservation/one');
    await tester.tap(find.text('Check ticket'));
    await tester.pumpAndSettle();
    expect(find.text('Confirm boarding'), findsOneWidget);
    await tester.enterText(input, 'kss://reservation/two');
    await tester.pump();
    expect(find.text('Confirm boarding'), findsNothing);
    expect(fake.seen.any((p) => p.endsWith('/check-in')), isFalse);
  });
}
