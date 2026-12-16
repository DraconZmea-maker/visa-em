import type { CapacitorConfig } from '@capacitor/cli';

const config: CapacitorConfig = {
  appId: 'com.emilux.visaem',
  appName: 'Виза Эм',
  webDir: 'dist',
  server: { hostname: 'localhost', iosScheme: 'capacitor', androidScheme: 'https' },
  ios: { contentInset: 'never' }
};

export default config;
