/**
 * @format
 */

import { AppRegistry } from 'react-native';
import StartupWork from 'startup-work';
import App from './App';
import { name as appName } from './app.json';

// The native module does its launch work here, before the first screen exists,
// which is where a real module's startup cost sits too. Both calls return only
// when the work is done.
StartupWork.runStartup();
StartupWork.runWorkload(200000);

AppRegistry.registerComponent(appName, () => App);
