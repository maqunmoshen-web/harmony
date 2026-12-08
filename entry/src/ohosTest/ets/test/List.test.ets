import { testParameter } from './TestParameters';
import coreTests from './Core.test';
import repositoryTests from './Repository.test';
import flowTests from './Flow.test';
import restartTests from './Restart.test';
import performanceTests from './Performance.test';

export default function testsuite(): void {
  const phase = testParameter('phase');
  if (phase === 'A' || phase === 'B' || phase === 'C') {
    restartTests(phase);
    return;
  }
  coreTests();
  repositoryTests();
  flowTests();
  performanceTests();
}
