import 'package:mqtt_client/mqtt_client.dart';

MqttClient getMqttClient(String uniqueId) {
  throw UnsupportedError('Cannot create MQTT client on this platform.');
}
