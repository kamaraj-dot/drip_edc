import 'config/config_oroProduction.dart';
import 'config/env_config.dart';
import 'flavors.dart';
import 'main.dart' as runner;

Future<void> main() async {
  EnvConfig.current = OroProductionConfig();
  F.appFlavor = Flavor.oroProduction;
  await runner.main();
}
