// Runs both Android integration layers in one installed test application.
//
// Keeping a single entrypoint avoids rebuilding and reinstalling the APK between
// the deterministic fixture harness and the real-backend evaluator journey on
// constrained hosted emulator runners.
import 'live_mobile_e2e_test.dart' as live;
import 'mobile_experience_test.dart' as fixture;

void main() {
  fixture.main();
  live.main();
}
