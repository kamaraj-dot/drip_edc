abstract class EnvConfig {
  static EnvConfig? _current;

  static EnvConfig get current {
    if (_current == null) {
      throw StateError('EnvConfig has not been initialized. Call configureEnvironment() in entry point.');
    }
    return _current!;
  }

  static set current(EnvConfig config) {
    _current = config;
  }

  static bool get isInitialized => _current != null;

  String get apiUrl;
  String get apiKey;
  String get mqttWebUrl;
  String get mqttMobileUrl;
  int get mqttWebPort;
  int get mqttMobilePort;
  String get mqttUserName;
  String get mqttPassword;
  String get mqttSubscribeTopic;
  String get mqttPublishTopic;
  String get mqttLogTopic => 'OroGemLog';
  String get sftpIpAddress;
  int get sftpPort;
  String get privateKeyPath;
}
