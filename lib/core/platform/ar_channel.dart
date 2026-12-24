import 'package:flutter/services.dart';

class ARChannel {
  static const MethodChannel methodChannel =
      MethodChannel('com.pathlume.app/ar_channel');

  static const EventChannel trackingEventChannel =
      EventChannel('com.pathlume.app/ar_events');

  /// One shared stream. With a stream per screen, a closing screen would
  /// disconnect the positions of the screen that has just opened.
  static final Stream<dynamic> events = trackingEventChannel.receiveBroadcastStream();
}
