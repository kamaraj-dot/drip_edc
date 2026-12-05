import 'config/config_agritel.dart';
import 'config/env_config.dart';
import 'flavors.dart';
import 'main.dart' as runner;

Future<void> main() async {
  EnvConfig.current = AgritelConfig();
  F.appFlavor = Flavor.agritel;
  await runner.main();
}
