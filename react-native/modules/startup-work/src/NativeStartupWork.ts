import type {TurboModule} from 'react-native';
import {TurboModuleRegistry} from 'react-native';

// Every method returns a value on purpose. A Turbo Module method that returns
// void is dispatched to another thread and comes back at once, and here the
// order matters: the startup work has to be finished before the profile is
// written, and the rest must not start until it has been.
export interface Spec extends TurboModule {
  // The slice of the module that a launch needs.
  runStartup(): boolean;
  // Branchy work for the compiler to learn from. Returns its checksum.
  runWorkload(iterations: number): number;
  // Writes the profile. True only in an instrumented build.
  writeProfile(): boolean;
  // Everything else in the module, which must never count as startup.
  runRest(): boolean;
}

export default TurboModuleRegistry.getEnforcing<Spec>('StartupWork');
