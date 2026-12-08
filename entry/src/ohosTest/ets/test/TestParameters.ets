import { abilityDelegatorRegistry } from '@kit.TestKit';

/** aa test preserves '-s ' in keys; accept plain keys for IDE runners too. */
export function testParameter(name: string): string {
  const parameters = abilityDelegatorRegistry.getArguments().parameters;
  return parameters[`-s ${name}`] ?? parameters[name] ?? '';
}
