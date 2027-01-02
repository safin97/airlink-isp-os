import 'strings.dart';

// The embedded renderer receives the same translations as the Flutter UI.
Map<String, dynamic> vehicleRendererState(
  ZosLanguage language,
  Map<String, dynamic> state, {
  bool night = false,
}) => {
  ...state,
  'language': language.code,
  'theme': night ? 'night' : 'day',
  'rtl': language != ZosLanguage.english,
  'labels': {
    for (final text in [
      'Interactive vehicle preview',
      'Interactive vehicle map',
      'Loading preview…',
      'Reset view',
      'Reset camera',
      'Rotate',
      'Toggle automatic rotation',
      'Toggle map perspective',
      '3D / 2D',
      'Live vehicles · drag with two fingers to tilt',
      'Generic preview · exact 3D asset not supplied',
      '360° preview · drag to rotate · scroll to zoom',
      '3D unavailable on this device',
      'Zoom in',
      'Zoom out',
      'Reset bearing to north',
      'Toggle attribution',
      'Map',
      'Map marker',
      'Taxi',
      'Data sources',
      'Search map',
      'Enter an address',
      'No details are available for this place. Choose another result.',
      'Try again',
      'Loading map…',
    ])
      text: zosUiText(language, text),
  },
  if (state['cars'] is List)
    'cars': [
      for (final car in state['cars'])
        {
          ...Map<String, dynamic>.from(car),
          if (car['vehicle'] is Map)
            'vehicle': {
              ...Map<String, dynamic>.from(car['vehicle']),
              'color_name': zosUiText(
                language,
                '${car['vehicle']['color_name'] ?? ''}',
              ),
            },
        },
    ],
};
