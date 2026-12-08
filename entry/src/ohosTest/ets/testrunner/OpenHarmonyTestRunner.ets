import { abilityDelegatorRegistry, TestRunner } from '@kit.TestKit';
import { Hypium } from '@ohos/hypium';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { testParameter } from '../test/TestParameters';

class TestArgumentsEvidence {
  keys: string[];
  phase: string;
  runTag: string;
  classFilter: string;
  timeout: string;
  constructor() {
    this.keys = Object.keys(abilityDelegatorRegistry.getArguments().parameters);
    this.phase = testParameter('phase');
    this.runTag = testParameter('runTag');
    this.classFilter = testParameter('class');
    this.timeout = testParameter('timeout');
  }
}

/** Matches the SDK Hypium Stage runner; no test-only ability replaces the app. */
export default class OpenHarmonyTestRunner implements TestRunner {
  onPrepare(): void {}

  async onRun(): Promise<void> {
    const delegator = abilityDelegatorRegistry.getAbilityDelegator();
    hilog.info(0x0000, 'STUDIO_TEST', 'STUDIO_ARGS:%{public}s', JSON.stringify(new TestArgumentsEvidence()));
    // UiTest's native exporter starts its connection when Driver is imported.
    // Loading suites at module initialization runs before aa has registered the
    // delegator and permanently selects a disconnected "default" token. Defer
    // UI imports until this lifecycle callback, so the exporter sees the real
    // delegator and starts its daemon with the app@pid@uid@area connection token.
    // Upstream: testfwk_arkxtest/uitest/napi/uitest_exporter.js.
    hilog.info(0x0000, 'STUDIO_TEST', 'STUDIO_UITEST_BOOTSTRAP:lazy-suite-after-delegator');
    const suites = await import('../test/List.test');
    Hypium.hypiumTest(delegator,
      abilityDelegatorRegistry.getArguments(), suites.default);
  }
}
