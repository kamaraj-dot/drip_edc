import 'package:mqtt_client/mqtt_client.dart';

import 'mqtt_client_stub.dart'
    if (dart.library.io) 'mqtt_client_io.dart'
    if (dart.library.js_interop) 'mqtt_client_web.dart'
    if (dart.library.html) 'mqtt_client_web.dart';

MqttClient createMqttClient(String uniqueId) => getMqttClient(uniqueId);
