import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

// CRITICAL: This must be a top-level function
@pragma('vm:entry-point')
void onStart(ServiceInstance service) async {
  // Only available for flutter 3.0.0 and later
  DartPluginRegistrant.ensureInitialized();

  if (service is AndroidServiceInstance) {
    service.on('stopService').listen((event) {
      service.stopSelf();
    });

    // Set as foreground service
    service.setAsForegroundService();

    // Update notification periodically
    service.setForegroundNotificationInfo(
      title: "Location Tracker Running",
      content: "Tracking your location every 30 seconds",
    );
  }

  // Timer to fetch location every 30 seconds
  Timer.periodic(const Duration(seconds: 30), (timer) async {
    if (service is AndroidServiceInstance) {
      if (await service.isForegroundService()) {
        // Check working hours
        final now = DateTime.now();
        final hour = now.hour;

        if (hour >= 9 && hour < 18) {
          // Within working hours - fetch location
          try {
            bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
            if (serviceEnabled) {
              Position position = await Geolocator.getCurrentPosition(
                desiredAccuracy: LocationAccuracy.high,
              );

              // Print to console
              print('');
              print('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━');
              print('📍 LOCATION CAPTURED');
              print('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━');
              print('🕐 Time: ${DateTime.now()}');
              print('📌 Latitude: ${position.latitude}');
              print('📌 Longitude: ${position.longitude}');
              print('🎯 Accuracy: ${position.accuracy} meters');
              print('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━');
              print('');

              // Update notification with location
              service.setForegroundNotificationInfo(
                title: "Location Tracked",
                content:
                    "Lat: ${position.latitude.toStringAsFixed(4)}, Lng: ${position.longitude.toStringAsFixed(4)}",
              );
            }
          } catch (e) {
            print('❌ Error getting location: $e');
          }
        } else {
          print('⏰ Outside working hours (9 AM - 6 PM)');
        }
      }
    }
  });
}

Future<void> initializeService() async {
  final service = FlutterBackgroundService();
  final FlutterLocalNotificationsPlugin notificationsPlugin =
      FlutterLocalNotificationsPlugin();

  // Android notification settings
  const AndroidInitializationSettings androidInitializationSettings =
      AndroidInitializationSettings('@mipmap/ic_launcher');

  const InitializationSettings initializationSettings =
      InitializationSettings(
    android: androidInitializationSettings,
  );

  await notificationsPlugin.initialize(initializationSettings);

  // Create notification channel
  const AndroidNotificationChannel channel = AndroidNotificationChannel(
    'location_service_channel',
    'Location Service',
    description: 'Tracks your location during working hours',
    importance: Importance.low,
    sound: null,
    playSound: false,
    enableVibration: false,
  );

  await notificationsPlugin
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(channel);

  await service.configure(
    iosConfiguration: IosConfiguration(
      autoStart: false,
      onForeground: onStart,
      onBackground: (service) => true,
    ),
    androidConfiguration: AndroidConfiguration(
      onStart: onStart,
      autoStart: false,
      isForegroundMode: true,
      foregroundServiceTypes: [AndroidForegroundType.location],
      notificationChannelId: 'location_service_channel',
      initialNotificationTitle: 'Location Tracker',
      initialNotificationContent: 'Tracking your location',
      
    ),
  );
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeService();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Location Tracker',
      theme: ThemeData(primarySwatch: Colors.blue, useMaterial3: true),
      home: const LocationHomePage(),
      debugShowCheckedModeBanner: false,
    );
  }
}

class LocationHomePage extends StatefulWidget {
  const LocationHomePage({Key? key}) : super(key: key);

  @override
  State<LocationHomePage> createState() => _LocationHomePageState();
}

class _LocationHomePageState extends State<LocationHomePage> {
  bool _isTracking = false;
  String _statusMessage = 'Not tracking';

  @override
  void initState() {
    super.initState();
    _checkServiceStatus();
  }

  Future<void> _checkServiceStatus() async {
    final service = FlutterBackgroundService();
    final isRunning = await service.isRunning();
    setState(() {
      _isTracking = isRunning;
      _statusMessage = isRunning ? 'Tracking active' : 'Not tracking';
    });
  }

  Future<bool> _requestPermissions() async {
    // Request location permission
    LocationPermission permission = await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.deniedForever) {
      setState(() {
        _statusMessage = 'Location permission permanently denied';
      });
      return false;
    }

    if (permission == LocationPermission.denied) {
      setState(() {
        _statusMessage = 'Location permission denied';
      });
      return false;
    }

    // Request background location
    var status = await Permission.locationAlways.status;
    if (!status.isGranted) {
      status = await Permission.locationAlways.request();
      if (!status.isGranted) {
        setState(() {
          _statusMessage = 'Background location permission denied';
        });
        return false;
      }
    }

    // Request notification permission (Android 13+)
    if (await Permission.notification.isDenied) {
      await Permission.notification.request();
    }

    return true;
  }

  Future<void> _startTracking() async {
    setState(() {
      _statusMessage = 'Requesting permissions...';
    });

    // Request all permissions
    final hasPermissions = await _requestPermissions();
    if (!hasPermissions) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('❌ Required permissions not granted'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }

    setState(() {
      _statusMessage = 'Starting service...';
    });

    try {
      final service = FlutterBackgroundService();
      await service.startService();

      setState(() {
        _isTracking = true;
        _statusMessage = 'Tracking active (every 30s)';
      });

      print('✅ Location tracking STARTED');
      print('⏰ Active hours: 9 AM to 6 PM');
      print('📝 Check console for location updates every 30 seconds...');

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('✅ Tracking started! Check console'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      print('❌ Error starting service: $e');
      setState(() {
        _statusMessage = 'Error: $e';
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('❌ Error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _stopTracking() async {
    final service = FlutterBackgroundService();
    service.invoke('stopService');

    setState(() {
      _isTracking = false;
      _statusMessage = 'Tracking stopped';
    });

    print('⏹️ Location tracking STOPPED');

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('⏹️ Tracking stopped'),
          backgroundColor: Colors.orange,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Location Tracker'),
        centerTitle: true,
        elevation: 2,
      ),
      body: SingleChildScrollView(
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.blue.shade50, Colors.white],
            ),
          ),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // Status Icon
                  Container(
                    padding: const EdgeInsets.all(32),
                    decoration: BoxDecoration(
                      color: _isTracking
                          ? Colors.green.shade100
                          : Colors.grey.shade200,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      _isTracking ? Icons.location_on : Icons.location_off,
                      size: 80,
                      color: _isTracking ? Colors.green : Colors.grey,
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Status Text
                  Text(
                    _isTracking ? 'Tracking Active' : 'Tracking Inactive',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      color: _isTracking ? Colors.green : Colors.grey,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _statusMessage,
                    style: TextStyle(fontSize: 16, color: Colors.grey.shade600),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Updates every 30 seconds | 9 AM - 6 PM',
                    style: TextStyle(fontSize: 14, color: Colors.grey.shade500),
                  ),
                  const SizedBox(height: 48),

                  // Control Buttons
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: ElevatedButton.icon(
                      onPressed: _isTracking ? null : _startTracking,
                      icon: const Icon(Icons.play_arrow, size: 28),
                      label: const Text(
                        'Start Tracking',
                        style: TextStyle(fontSize: 18),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green,
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: Colors.grey.shade300,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: ElevatedButton.icon(
                      onPressed: _isTracking ? _stopTracking : null,
                      icon: const Icon(Icons.stop, size: 28),
                      label: const Text(
                        'Stop Tracking',
                        style: TextStyle(fontSize: 18),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red,
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: Colors.grey.shade300,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 32),

                  // Info Card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.blue.shade50,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.blue.shade200),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: const [
                            Icon(Icons.info_outline, color: Colors.blue),
                            SizedBox(width: 8),
                            Text(
                              'How it works',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          '• Location prints to console\n'
                          '• Works when app is closed\n'
                          '• Only tracks 9 AM - 6 PM\n'
                          '• Updates every 30 seconds\n'
                          '• Check notification for status',
                          style: TextStyle(fontSize: 14, height: 1.5),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
