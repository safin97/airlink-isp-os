import 'dart:convert';
import 'dart:typed_data';
import 'package:airlink_isp_os/api.dart';
import 'package:airlink_isp_os/backup_selection.dart';
import 'package:airlink_isp_os/card_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  for (final width in [390.0, 1440.0]) {
    for (final confirm in [false, true]) {
      testWidgets('CSV preview and confirmation $width confirm=$confirm', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(Size(width, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final writes = <http.Request>[];
        var imported = false;
        final api = Api(
          client: MockClient((r) async {
            if (r.method == 'POST') writes.add(r);
            if (r.url.path.endsWith('/profiles')) {
              return http.Response('[{"id":3,"name":"20 Mbps"}]', 200);
            }
            if (r.url.path.endsWith('/import/preview')) {
              return http.Response('{"total":3,"ready":2,"duplicates":1}', 200);
            }
            if (r.url.path.endsWith('/import')) {
              imported = true;
              return http.Response(
                '{"total":3,"imported":2,"duplicates":1}',
                200,
              );
            }
            return http.Response(
              jsonEncode({'items': [], 'total': imported ? 2 : 0}),
              200,
            );
          }),
        )..user = {'role': 'owner'};
        addTearDown(api.client.close);
        const csv =
            'pin,label\r\n000007,First\r\n000008,Second\r\n000007,Duplicate\r\n';
        final bytes = Uint8List.fromList(utf8.encode(csv));
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: SavedCardInventory(
                  api: api,
                  csvPicker: () async => BackupSelection(
                    name: 'cards.csv',
                    size: bytes.length,
                    read: (start, end) async => bytes.sublist(start, end),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final picker = find.byType(DropdownButtonFormField<int>);
        await tester.ensureVisible(picker);
        await tester.tap(picker);
        await tester.pumpAndSettle();
        await tester.tap(find.text('20 Mbps').last);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('saved-card-price')),
          '17500.50',
        );
        final button = find.byKey(const ValueKey('import-saved-pins-csv'));
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(writes.length, 1);
        expect(writes.single.url.path, '/api/card-system/import/preview');
        expect(jsonDecode(writes.single.body), {
          'csv_text': csv,
          'profile_id': 3,
          'price_iqd': '17500.50',
        });
        expect(find.text('Import saved PINs?'), findsOneWidget);
        expect(find.textContaining('2 new PINs'), findsOneWidget);
        expect(find.textContaining('000007'), findsNothing);
        await tester.tap(find.text(confirm ? 'Import PINs' : 'Cancel'));
        await tester.pumpAndSettle();
        expect(imported, confirm);
        expect(writes.length, confirm ? 2 : 1);
        if (confirm) {
          expect(writes.last.url.path, '/api/card-system/import');
          expect(jsonDecode(writes.last.body), jsonDecode(writes.first.body));
          expect(find.textContaining('2 PINs imported'), findsOneWidget);
          expect(find.text('Saved cards (2)'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
  for (final mode in [
    'read-only',
    'oversize',
    'invalid-utf8',
    'server-error',
    'all-duplicates',
  ]) {
    testWidgets('CSV import handles $mode without saving', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1100, 1300));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var selected = 0;
      var imports = 0;
      final api =
          Api(
              client: MockClient((r) async {
                if (r.url.path.endsWith('/profiles')) {
                  return http.Response('[]', 200);
                }
                if (r.url.path.endsWith('/import/preview')) {
                  return mode == 'all-duplicates'
                      ? http.Response(
                          '{"total":1,"ready":0,"duplicates":1}',
                          200,
                        )
                      : http.Response(
                          '{"detail":"CSV line 2: invalid PIN. No PINs were imported."}',
                          422,
                        );
                }
                if (r.url.path.endsWith('/import')) imports++;
                return http.Response('{"items":[],"total":0}', 200);
              }),
            )
            ..user = {
              'role': 'manager',
              'sections': ['card_system'],
              'editable_sections': mode == 'read-only' ? [] : ['card_system'],
            };
      addTearDown(api.client.close);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SavedCardInventory(
                api: api,
                csvPicker: () async {
                  selected++;
                  final bytes = Uint8List.fromList(
                    mode == 'invalid-utf8'
                        ? [255, 255]
                        : utf8.encode('pin\n000007'),
                  );
                  return BackupSelection(
                    name: 'cards.csv',
                    size: mode == 'oversize' ? 1048577 : bytes.length,
                    read: (start, end) async => bytes,
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.byKey(const ValueKey('import-saved-pins-csv'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(selected, mode == 'read-only' ? 0 : 1);
      expect(imports, 0);
      if (mode == 'all-duplicates') {
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Import PINs'),
              )
              .onPressed,
          isNull,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
