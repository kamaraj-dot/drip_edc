import 'config/config_smartComm.dart';
import 'config/env_config.dart';
import 'flavors.dart';
import 'main.dart' as runner;

Future<void> main() async {
  EnvConfig.current = SmartCommConfig();
  F.appFlavor = Flavor.smartComm;
  await runner.main();
}
