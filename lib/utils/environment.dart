import '../config/env_config.dart';
import '../config/config_smartComm.dart';

class Environment {
  static const String currentEnvironment = String.fromEnvironment('ENV', defaultValue: 'oroDevelopment');
  static const String appVersion = String.fromEnvironment('APP_VERSION', defaultValue: '1.0.0');

  static EnvConfig get _activeConfig {
    if (!EnvConfig.isInitialized) {
      EnvConfig.current = SmartCommConfig();
    }
    return EnvConfig.current;
  }

  static String get apiUrl => _activeConfig.apiUrl;
  static String get apiKey => _activeConfig.apiKey;

  static String get mqttWebUrl => _activeConfig.mqttWebUrl;
  static String get mqttMobileUrl => _activeConfig.mqttMobileUrl;

  static int get mqttWebPort => _activeConfig.mqttWebPort;
  static int get mqttMobilePort => _activeConfig.mqttMobilePort;
  static String get mqttUserName => _activeConfig.mqttUserName;
  static String get mqttPassword => _activeConfig.mqttPassword;
  static String get mqttSubscribeTopic => _activeConfig.mqttSubscribeTopic;
  static String get mqttPublishTopic => _activeConfig.mqttPublishTopic;

  static String get mqttLogTopic => _activeConfig.mqttLogTopic;
  static String get sftpIpAddress => _activeConfig.sftpIpAddress;
  static int get sftpPort => _activeConfig.sftpPort;
  static String get privateKeyPath => _activeConfig.privateKeyPath;
}
