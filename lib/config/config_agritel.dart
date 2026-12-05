import 'package:flutter/foundation.dart';
import 'env_config.dart';

class AgritelConfig implements EnvConfig {
  @override
  String get apiUrl => 'https://smartcomm-wms.com:9000/api/v1';

  @override
  String get apiKey => '';

  @override
  String get mqttWebUrl => 'wss://smartcomm-wms.com:9443/mqtt';

  @override
  String get mqttMobileUrl => kIsWeb ? '' : '52.172.214.208';

  @override
  int get mqttWebPort => 9443;

  @override
  int get mqttMobilePort => 1883;

  @override
  String get mqttUserName => '';

  @override
  String get mqttPassword => '';

  @override
  String get mqttSubscribeTopic => 'FirmwareToApp';

  @override
  String get mqttPublishTopic => 'AppToFirmware';

  @override
  String get mqttLogTopic => 'OroGemLog';

  @override
  String get sftpIpAddress => '54.179.114.89';

  @override
  int get sftpPort => 22;

  @override
  String get privateKeyPath => '';
}
