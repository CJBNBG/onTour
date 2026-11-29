import 'package:flutter/services.dart';

/// Abfrage der Akku-Optimierung (siehe OnTourApplication.kt, Kanal
/// "ontour/battery").
class BatteryService {
  BatteryService._();

  static const MethodChannel _channel = MethodChannel('ontour/battery');

  /// true = "Nicht eingeschränkt", false = optimiert/eingeschränkt,
  /// null = nicht ermittelbar (dann keinen Hinweis zeigen).
  static Future<bool?> isUnrestricted() async {
    try {
      return await _channel.invokeMethod<bool>('isUnrestricted');
    } catch (_) {
      return null;
    }
  }

  static Future<bool> openSettings() async {
    try {
      return await _channel.invokeMethod<bool>('openSettings') ?? false;
    } catch (_) {
      return false;
    }
  }
}
