/// ZOS (Zakho One Services): the taxi service.
///
/// /KSS signs in office staff and bus drivers, /KSS/customer and
/// /KSS/driver are the phone pages, and /KSS/bus?key=… also sends a bus's GPS. Each has its own sign-in, separate
/// from AirLink OS. Everything lives in this package.
library;

export 'src/appearance.dart';

export 'src/accounts_page.dart' show AccountsPage;
export 'src/bus_app.dart' show ZosBusApp;
export 'src/bus_lines_page.dart' show BusLinesPage;
export 'src/browser.dart'
    show MemoryStore, ZosStore, ZosFix, ZosGpsError, watchPosition;
export 'src/client.dart';
export 'src/whatsapp_signup.dart';
export 'src/whatsapp_words.dart';
export 'src/customer_ride_choice.dart' show CustomerRide;
export 'src/customer_app.dart' show ZosCustomerApp, GoogleButtonBuilder;
export 'src/driver_app.dart' show ZosDriverApp;
export 'src/drivers_page.dart' show DriversPage;
export 'src/frame.dart' show ZosPart, ZosFrame, ZosLanguageControls;
export 'src/live_feed.dart';
export 'src/models.dart';
export 'src/office.dart' show ZosOffice;
export 'src/orders_page.dart' show OrdersPage;
export 'src/prices_page.dart' show PricesPage, tripPrice;
export 'src/stars.dart';
export 'src/strings.dart' show ZosLanguage, ZosLanguageDelegate;
export 'src/theme.dart';
export 'src/zos_app.dart' show ZosApp, ZosPage;

export 'src/transport_map.dart' show ZosMapsEndpoint;

export 'src/place_picker.dart' show MapPlacePickerPage;

export 'src/map_attribution.dart' show ZosMapAttribution;
