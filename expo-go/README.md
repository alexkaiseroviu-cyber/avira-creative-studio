# Testing AVIRA in Expo Go

Run these on a computer or a Codespace:

```bash
pnpm install --frozen-lockfile
npx expo login   # same account as the one signed in inside Expo Go
pnpm expo-go     # add --tunnel if the phone is not on the same network
```

Scan the QR code with the iPhone camera.

You need an Expo Go that supports SDK 58. When SDK 58 was announced (15 Oct 2026), the
App Store build was still "a few weeks" away. If Expo Go reports an SDK mismatch, see
https://expo.dev/go.

**Available in Expo Go:** navigation, projects, timeline editing, media import, camera
capture, fonts, SF Symbols and haptics. Not yet verified on a device.

**Needs the native build:** composition playback, photo and video rendering and export,
proxies, saving to Photos, and feedback sounds.

## How it works

`AVIRA_EXPO_GO=1` switches Metro, Babel and the app config to Expo's setup and swaps the
files listed in `overrides.js`. The bare React Native build does not use this folder.
To retire Expo Go, delete the folder, its test and the `expo-go` script, restore
`"main": "index.js"` and remove the `AVIRA_EXPO_GO` branches.
