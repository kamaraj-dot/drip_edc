import 'package:mqtt_client/mqtt_browser_client.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:oro_drip_irrigation/utils/constants.dart';
import 'package:oro_drip_irrigation/utils/environment.dart';

MqttClient getMqttClient(String uniqueId) {
  final client = MqttBrowserClient(
    Environment.mqttWebUrl,
    uniqueId,
  );
  client.websocketProtocols = ['mqtt'];
  client.port = AppConstants.mqttWebPort;
  return client;
}
