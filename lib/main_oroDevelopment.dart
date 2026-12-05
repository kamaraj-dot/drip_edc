import 'config/config_oroDevelopment.dart';
import 'config/env_config.dart';
import 'flavors.dart';
import 'main.dart' as runner;

Future<void> main() async {
  EnvConfig.current = OroDevelopmentConfig();
  F.appFlavor = Flavor.oroDevelopment;
  await runner.main();
}
