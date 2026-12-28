import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zos/zos.dart';
import 'package:zos/src/vehicle_renderer_words.dart';

void main() {
  test('Day/Night choice survives reopening without changing sign-in', () {
    final store = MemoryStore()..write('zos.customer', 'existing-session');
    final appearance = ZosAppearance(store: store);
    expect(appearance.value, Brightness.light);
    appearance.toggle();
    final reopened = ZosAppearance(store: store);
    expect(reopened.value, Brightness.dark);
    reopened.toggle();
    appearance.restore();
    expect(appearance.value, Brightness.light);
    expect(store.read('zos.customer'), 'existing-session');
    store.write(ZosAppearance.storageKey, 'invalid');
    appearance.restore();
    expect(appearance.value, Brightness.light);
    appearance.dispose();
    reopened.dispose();
  });

  test(
    'Renderer gets appearance without changing route or vehicle colours',
    () {
      final state = {
        'route': [
          [42.68, 37.14],
          [42.69, 37.15],
        ],
        'cars': [
          {
            'id': 'car1',
            'plate': '24 G 17950',
            'vehicle': {'color': '#F5F5F5'},
          },
        ],
      };
      for (final night in [true, false]) {
        final output = vehicleRendererState(
          ZosLanguage.arabic,
          state,
          night: night,
        );
        expect(output['theme'], night ? 'night' : 'day');
        expect(output['route'], state['route']);
        expect(output['cars'][0]['plate'], '24 G 17950');
        expect(output['cars'][0]['vehicle']['color'], '#F5F5F5');
        expect(output['rtl'], isTrue);
      }
    },
  );
}
