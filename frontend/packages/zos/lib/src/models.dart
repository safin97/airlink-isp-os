import 'package:latlong2/latlong.dart' show LatLng;

enum CarStatus {
  free,
  onTrip,
  stopped;

  static CarStatus parse(Object? value) => switch (value) {
    'free' => CarStatus.free,
    'on_trip' || 'busy' => CarStatus.onTrip,
    _ => CarStatus.stopped,
  };
}

/// One taxi as the ZOS server reports it.
class ZosCar {
  const ZosCar({
    required this.id,
    required this.driverName,
    required this.position,
    required this.status,
    this.phone = '',
    this.car = '',
    this.plate = '',
    this.heading = 0,
    this.updatedAt,
  });

  final String id;
  final String driverName;
  final String phone;
  final String car;
  final String plate;
  final LatLng position;

  /// Degrees clockwise from north, as GPS reports it.
  final double heading;
  final CarStatus status;
  final DateTime? updatedAt;

  /// Reads one car from the server. Returns null for a row without a usable GPS position.
  static ZosCar? fromJson(Map<String, dynamic> json) {
    final lat = (json['lat'] as num?)?.toDouble();
    final lng = (json['lng'] as num?)?.toDouble();
    final id = json['id'];
    if (id == null || lat == null || lng == null) return null;
    if (lat.abs() > 90 || lng.abs() > 180) return null;
    return ZosCar(
      id: '$id',
      driverName: '${json['driver_name'] ?? ''}',
      phone: '${json['phone'] ?? ''}',
      car: '${json['car'] ?? ''}',
      plate: '${json['plate'] ?? ''}',
      position: LatLng(lat, lng),
      heading: (json['heading'] as num?)?.toDouble() ?? 0,
      status: CarStatus.parse(json['status']),
      updatedAt: DateTime.tryParse('${json['updated_at'] ?? ''}'),
    );
  }
}

/// A driving route returned by the server, with estimated travel time.
class ZosRoadRoute {
  const ZosRoadRoute({
    required this.points,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.preference,
  });
  final List<LatLng> points;
  final double distanceMeters;
  final double durationSeconds;
  final String preference;
  int get minutes => (durationSeconds / 60).ceil().clamp(1, 100000);

  static ZosRoadRoute? fromJson(Object? json) {
    if (json is! Map ||
        json['path'] is! List ||
        json['distance_m'] is! num ||
        json['duration_s'] is! num) {
      return null;
    }
    final points = <LatLng>[];
    for (final point in json['path'] as List) {
      if (point is! List ||
          point.length != 2 ||
          point[0] is! num ||
          point[1] is! num) {
        return null;
      }
      final lat = (point[0] as num).toDouble(),
          lng = (point[1] as num).toDouble();
      if (!lat.isFinite || !lng.isFinite || lat.abs() > 90 || lng.abs() > 180) {
        return null;
      }
      points.add(LatLng(lat, lng));
    }
    final distance = (json['distance_m'] as num).toDouble();
    final duration = (json['duration_s'] as num).toDouble();
    if (points.length < 2 ||
        !distance.isFinite ||
        !duration.isFinite ||
        distance < 0 ||
        duration < 0) {
      return null;
    }
    return ZosRoadRoute(
      points: points,
      distanceMeters: distance,
      durationSeconds: duration,
      preference: json['preference'] == 'shortest' ? 'shortest' : 'fastest',
    );
  }
}

/// A taxi order as the ZOS server reports it.
class ZosOrder {
  const ZosOrder({
    required this.id,
    required this.status,
    required this.pickupName,
    required this.destinationName,
    required this.pickup,
    required this.km,
    required this.price,
    required this.currency,
    this.customerName = '',
    this.customerPhone = '',
    this.driverId,
    this.driverName = '',
    this.driverAvatar,
    this.suggestedDriverId,
    this.createdAt,
    this.destination,
    this.rating,
    this.ratingComment = '',
    this.driverPhone = '',
    this.driverCar = '',
    this.driverPlate = '',
    this.driverAt,
    this.roadRoute,
    this.miniApp = const {},
  });

  final int id;
  final Map<String, dynamic> miniApp;

  /// new, sent, accepted, picked_up, done or cancelled.
  final String status;
  final String pickupName;
  final String destinationName;
  final LatLng pickup;
  final double km;
  final int price;
  final String currency;
  final String customerName;
  final String customerPhone;
  final String? driverId;
  final String driverName;
  final String? driverAvatar;

  /// The nearest free car the server suggests for a new order.
  final String? suggestedDriverId;
  final DateTime? createdAt;
  final LatLng? destination;

  /// Stars (1–5) the customer gave after the trip.
  final int? rating;
  final String ratingComment;
  final String driverPhone;
  final String driverCar;
  final String driverPlate;

  /// The driver's last GPS point, when the server shares it.
  final LatLng? driverAt;
  final ZosRoadRoute? roadRoute;

  bool get waiting => status == 'new' || status == 'sent';
  bool get onTrip => status == 'accepted' || status == 'picked_up';
  bool get closed => status == 'done' || status == 'cancelled';

  static ZosOrder? fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final pickup = json['pickup'];
    final destination = json['destination'];
    if (id is! int || pickup is! Map || destination is! Map) return null;
    final driver = json['driver'];
    final suggested = json['suggested_driver'];
    return ZosOrder(
      id: id,
      miniApp: json['mini_app'] is Map
          ? Map<String, dynamic>.from(json['mini_app'])
          : const {},
      status: '${json['status'] ?? ''}',
      pickupName: '${pickup['name'] ?? ''}',
      destinationName: '${destination['name'] ?? ''}',
      pickup: LatLng(
        (pickup['lat'] as num?)?.toDouble() ?? 0,
        (pickup['lng'] as num?)?.toDouble() ?? 0,
      ),
      km: (json['km'] as num?)?.toDouble() ?? 0,
      price: (json['price'] as num?)?.round() ?? 0,
      currency: '${json['currency'] ?? ''}',
      customerName: '${json['customer_name'] ?? ''}',
      customerPhone: '${json['customer_phone'] ?? ''}',
      driverId: json['driver_id'] == null ? null : '${json['driver_id']}',
      driverName: driver is Map ? '${driver['name'] ?? ''}' : '',
      driverAvatar: driver is Map ? driver['avatar'] as String? : null,
      suggestedDriverId: suggested is Map && suggested['id'] != null
          ? '${suggested['id']}'
          : null,
      createdAt: DateTime.tryParse('${json['created_at'] ?? ''}'),
      destination: _point(destination),
      rating: (json['rating'] as num?)?.round(),
      ratingComment: '${json['rating_comment'] ?? ''}',
      driverPhone: driver is Map ? '${driver['phone'] ?? ''}' : '',
      driverCar: driver is Map ? '${driver['car'] ?? ''}' : '',
      driverPlate: driver is Map ? '${driver['plate'] ?? ''}' : '',
      driverAt: driver is Map ? _point(driver) : null,
      roadRoute: ZosRoadRoute.fromJson(json['road_route']),
    );
  }
}

LatLng? _point(Object? json) {
  if (json is! Map) return null;
  final lat = json['lat'], lng = json['lng'];
  if (lat is! num || lng is! num) return null;
  return LatLng(lat.toDouble(), lng.toDouble());
}

/// A driver account as the ZOS server reports it.
class ZosDriverAccount {
  const ZosDriverAccount({
    required this.id,
    required this.name,
    required this.account,
    this.phone = '',
    this.email = '',
    this.car = '',
    this.plate = '',
    this.carStatus = CarStatus.stopped,
    this.mustChangePassword = false,
    this.rating,
    this.ratings = 0,
    this.permissions = const {'customer_phone', 'refuse'},
  });

  final String id;
  final String name;

  /// Average stars from customers, and how many trips gave stars.
  final double? rating;
  final int ratings;

  /// What the owner lets this driver do: customer_phone, refuse.
  final Set<String> permissions;

  /// pending, active, refused or stopped.
  final String account;
  final String phone;

  /// The Gmail, when the driver signed up with one.
  final String email;
  final String car;
  final String plate;
  final CarStatus carStatus;

  /// True until the driver signs in and picks a new password.
  final bool mustChangePassword;

  static ZosDriverAccount? fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    if (id == null) return null;
    return ZosDriverAccount(
      id: '$id',
      name: '${json['name'] ?? ''}',
      account: '${json['account'] ?? ''}',
      phone: '${json['phone'] ?? ''}',
      email: '${json['email'] ?? ''}',
      car: '${json['car'] ?? ''}',
      plate: '${json['plate'] ?? ''}',
      carStatus: CarStatus.parse(json['status']),
      mustChangePassword: json['must_change_password'] == true,
      rating: (json['rating'] as num?)?.toDouble(),
      ratings: (json['ratings'] as num?)?.round() ?? 0,
      permissions: json['permissions'] is List
          ? {for (final p in json['permissions'] as List) '$p'}
          : const {'customer_phone', 'refuse'},
    );
  }
}

/// A bus station on a line.
class ZosStation {
  const ZosStation(this.name, this.point);
  final String name;
  final LatLng point;

  Map<String, Object?> toJson() => {
    'name': name,
    'lat': point.latitude,
    'lng': point.longitude,
  };

  static ZosStation? fromJson(Object? json) {
    if (json is! Map || json['lat'] is! num || json['lng'] is! num) {
      return null;
    }
    return ZosStation(
      '${json['name'] ?? ''}',
      LatLng((json['lat'] as num).toDouble(), (json['lng'] as num).toDouble()),
    );
  }
}

/// A bus line: stations from the first to the final destination.
/// Buses go that way, then come back the other way.
class ZosBusLine {
  const ZosBusLine({
    required this.id,
    required this.name,
    required this.stations,
    this.status = 'active',
    this.km = 0,
    this.buses = 0,
    this.roadGoing,
    this.roadBack,
    this.returnStations,
    this.fare,
    this.fareCurrency = 'IQD',
  });

  final int id;
  final String name;
  final List<ZosStation> stations;
  final List<ZosStation>? returnStations;
  final int? fare;
  final String fareCurrency;

  List<ZosStation> get backStations =>
      returnStations ?? stations.reversed.toList();

  /// The road path going to the final station and coming back, from the
  /// road service. Null draws straight lines between stations.
  final List<LatLng>? roadGoing;
  final List<LatLng>? roadBack;

  bool get onRoads => roadGoing != null && roadBack != null;

  /// active or stopped.
  final String status;
  final double km;
  final int buses;

  static ZosBusLine? fromJson(Object? json) {
    if (json is! Map || json['id'] is! num) return null;
    return ZosBusLine(
      id: (json['id'] as num).toInt(),
      name: '${json['name'] ?? ''}',
      status: '${json['status'] ?? 'active'}',
      fare: (json['fare'] as num?)?.toInt(),
      fareCurrency: '${json['fare_currency'] ?? 'IQD'}',
      km: (json['km'] as num?)?.toDouble() ?? 0,
      buses: (json['buses'] as num?)?.toInt() ?? 0,
      roadGoing: _path(json['road_going']),
      roadBack: _path(json['road_back']),
      returnStations: json['return_stations'] is List
          ? [
              for (final s in json['return_stations'] as List)
                if (ZosStation.fromJson(s) case final station?) station,
            ]
          : null,
      stations: [
        for (final s
            in json['stations'] is List ? json['stations'] as List : [])
          if (ZosStation.fromJson(s) case final station?) station,
      ],
    );
  }
}

List<LatLng>? _path(Object? json) {
  if (json is! List) return null;
  final points = [
    for (final p in json)
      if (p is List && p.length == 2 && p[0] is num && p[1] is num)
        LatLng((p[0] as num).toDouble(), (p[1] as num).toDouble()),
  ];
  return points.length >= 2 ? points : null;
}

/// A bus. It works on one line only.
class ZosBusInfo {
  const ZosBusInfo({
    required this.id,
    required this.number,
    required this.plate,
    this.lineId,
    this.lineName,
    this.driverName = '',
    this.driverPhone = '',
    this.status = 'active',
    this.gpsLink = false,
    this.live,
  });

  final String id;
  final String number;

  /// The office made a GPS link for the bus driver's phone.
  final bool gpsLink;

  /// Where the bus is now, or null when its GPS is off.
  final ZosBusSpot? live;
  final String plate;
  final int? lineId;
  final String? lineName;
  final String driverName;
  final String driverPhone;

  /// active or stopped.
  final String status;

  static ZosBusInfo? fromJson(Object? json) {
    if (json is! Map || json['id'] == null) return null;
    return ZosBusInfo(
      id: '${json['id']}',
      number: '${json['number'] ?? ''}',
      plate: '${json['plate'] ?? ''}',
      lineId: (json['line_id'] as num?)?.toInt(),
      lineName: json['line_name'] as String?,
      driverName: '${json['driver_name'] ?? ''}',
      driverPhone: '${json['driver_phone'] ?? ''}',
      status: '${json['status'] ?? 'active'}',
      gpsLink: json['gps_link'] == true,
      live: ZosBusSpot.fromJson(
        json['live'],
        number: '${json['number'] ?? ''}',
      ),
    );
  }
}

/// A bus on the map now: going to the final station or coming back.
class ZosBusSpot {
  const ZosBusSpot({
    required this.point,
    this.number = '',
    this.lineId,
    this.heading,
    this.going = true,
  });

  final LatLng point;
  final String number;
  final int? lineId;
  final double? heading;

  /// True going to the final station (blue), false coming back (orange).
  final bool going;

  static ZosBusSpot? fromJson(Object? json, {String? number}) {
    if (json is! Map || json['lat'] is! num || json['lng'] is! num) {
      return null;
    }
    return ZosBusSpot(
      point: LatLng(
        (json['lat'] as num).toDouble(),
        (json['lng'] as num).toDouble(),
      ),
      number: number ?? '${json['number'] ?? ''}',
      lineId: (json['line_id'] as num?)?.toInt(),
      heading: (json['heading'] as num?)?.toDouble(),
      going: json['direction'] != 'back',
    );
  }
}

/// A ZOS login: office staff or a driver assigned to one bus.
class ZosStaffAccount {
  const ZosStaffAccount({
    required this.id,
    required this.username,
    required this.name,
    required this.role,
    this.permissions = const {},
    this.status = 'active',
    this.mustChangePassword = false,
    this.busId,
    this.kssApps = false,
    this.phone = '',
    this.phoneVerificationRequired = false,
    this.phoneVerified = false,
    this.needsPhoneVerification = false,
  });

  final String id;
  final String username;
  final String name;

  /// owner, manager, viewer or bus_driver.
  final String role;
  final String? busId;
  final Set<String> permissions;

  /// active or stopped.
  final String status;
  final bool mustChangePassword;

  /// The owner gave this account a KSS app or item to edit.
  final bool kssApps;
  final String phone;
  final bool phoneVerificationRequired, phoneVerified, needsPhoneVerification;

  bool get owner => role == 'owner';
  bool get busDriver => role == 'bus_driver';
  bool can(String permission) =>
      !busDriver && (owner || permissions.contains(permission));

  static ZosStaffAccount? fromJson(Object? json) {
    if (json is! Map || json['id'] == null) return null;
    return ZosStaffAccount(
      id: '${json['id']}',
      username: '${json['username'] ?? ''}',
      name: '${json['name'] ?? ''}',
      role: '${json['role'] ?? ''}',
      busId: json['bus_id'] as String?,
      permissions: json['permissions'] is List
          ? {for (final p in json['permissions'] as List) '$p'}
          : const {},
      status: '${json['status'] ?? 'active'}',
      mustChangePassword: json['must_change_password'] == true,
      kssApps: json['kss_apps'] == true,
      phone: '${json['phone'] ?? ''}',
      phoneVerificationRequired: json['phone_verification_required'] == true,
      phoneVerified: json['phone_verified'] == true,
      needsPhoneVerification: json['needs_phone_verification'] == true,
    );
  }
}

/// Every permission an office account can be given, in display order.
const zosStaffPermissions = [
  'map',
  'orders',
  'send',
  'drivers',
  'add_drivers',
  'driver_access',
  'prices',
  'edit_prices',
  'buses',
  'edit_buses',
  'vehicle_models',
  'edit_vehicle_models',
  'wallet_withdrawals',
];

/// Doing something needs seeing it too.
const zosPermissionNeeds = {
  'send': 'orders',
  'add_drivers': 'drivers',
  'driver_access': 'drivers',
  'edit_prices': 'prices',
  'edit_buses': 'buses',
  'edit_vehicle_models': 'vehicle_models',
};

/// Every permission a driver can be given.
const zosDriverPermissions = ['customer_phone', 'refuse'];
