/**
 * Sample React Native App
 * https://github.com/facebook/react-native
 *
 * @format
 */

import { NewAppScreen } from '@react-native/new-app-screen';
import { useEffect, useState } from 'react';
import {
  StatusBar,
  StyleSheet,
  Text,
  useColorScheme,
  View,
} from 'react-native';
import {
  SafeAreaProvider,
  useSafeAreaInsets,
} from 'react-native-safe-area-context';
import StartupWork from 'startup-work';

function App() {
  const isDarkMode = useColorScheme() === 'dark';

  return (
    <SafeAreaProvider>
      <StatusBar barStyle={isDarkMode ? 'light-content' : 'dark-content'} />
      <AppContent />
    </SafeAreaProvider>
  );
}

function AppContent() {
  const safeAreaInsets = useSafeAreaInsets();
  const [written, setWritten] = useState<boolean | null>(null);

  // The first screen is up, and that is where this example draws the line for
  // startup. The profile is written here, and only afterwards does the module
  // run the rest of its code, so none of that can count as startup.
  useEffect(() => {
    const result = StartupWork.writeProfile();
    StartupWork.runRest();
    setWritten(result);
  }, []);

  return (
    <View style={styles.container}>
      <Text
        style={[
          styles.banner,
          written ? styles.bannerWritten : styles.bannerPlain,
          { paddingTop: safeAreaInsets.top + 12 },
        ]}
      >
        {written === null
          ? 'starting'
          : written
          ? 'PROFILE WRITTEN'
          : 'no profile (not an instrumented build)'}
      </Text>
      <NewAppScreen
        templateFileName="App.tsx"
        safeAreaInsets={{ ...safeAreaInsets, top: 0 }}
      />
    </View>
  );
}

const styles = StyleSheet.create({
  container: {
    flex: 1,
  },
  banner: {
    color: 'white',
    fontWeight: '600',
    paddingBottom: 12,
    textAlign: 'center',
  },
  bannerWritten: {
    backgroundColor: 'rgb(26, 140, 64)',
  },
  bannerPlain: {
    backgroundColor: 'rgb(120, 120, 120)',
  },
});

export default App;
