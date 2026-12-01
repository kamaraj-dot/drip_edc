import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
import 'package:oro_drip_irrigation/utils/constants.dart';
import 'package:oro_drip_irrigation/utils/environment.dart';

MqttClient getMqttClient(String uniqueId) {
  final client = MqttServerClient(
    Environment.mqttMobileUrl,
    uniqueId,
  );
  client.port = AppConstants.mqttMobilePort;
  return client;
}
