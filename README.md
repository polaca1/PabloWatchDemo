# Pablo Watch Demo

An experimental native watchOS hardware lab. Explore the Digital Crown, haptics, screen, battery, motion, location accuracy, a recent heart-rate sample, microphone level, audio output and network path one feature at a time.

**Status:** source-only preview (v0.1.1). Physical Apple Watch installation and sensor behaviour have not been verified. This is not a medical app or comprehensive hardware diagnostic.

## Requirements

- A Mac with Xcode 27.3 (the tested toolchain).
- watchOS 10 or later; sensor support varies by model and simulator.
- For a physical watch, configure your own Apple Developer signing team and unique bundle identifier. Some capabilities, especially HealthKit, may need an appropriate development provisioning profile. Follow Apple's Xcode device setup and signing guidance.

## Build and run

1. Download the source and open `PabloWatchDemo.xcodeproj` in Xcode.
2. Select the PabloWatchDemo scheme and a watchOS simulator available in Xcode.
3. Build and run; unsupported simulator sensors may show unavailable.
4. For a physical Apple Watch, select your own development team and replace the example bundle identifier. Xcode must recognize the device and provide compatible signing. The project is standalone, not an iPhone companion app.

For a compile-only check, without signing or installing:

```sh
xcodebuild -project PabloWatchDemo.xcodeproj -scheme PabloWatchDemo \
  -configuration Release -destination 'generic/platform=watchOS' \
  -derivedDataPath /tmp/pablo-watch-demo-build CODE_SIGNING_ALLOWED=NO build
```

## Getting started

Start with the Digital Crown and haptic buttons. Scroll to the optional sensor cards. Each card explains what it does before the action that may request permission. If access is denied or hardware unavailable, skip that feature. Stop motion when done; the microphone level meter stops after three seconds and active readings are stopped on leaving or backgrounding the app.

## Privacy and limitations

- No account, telemetry, upload, persistent readings or backend.
- Motion readings and step counts are session-only. Location accuracy is displayed without coordinates. HealthKit reads the latest heart-rate sample in the previous five minutes, not a live pulse reading; no health data is written.
- The microphone meter measures transient amplitude and does not write audio. The speaker test emits a short synthetic tone.
- Network status is local path availability, not bandwidth or latency. WatchConnectivity is an API availability check, not a pairing or messaging test.
- Not all watch hardware is represented. Permissions and sensor availability differ between models, simulator and real devices.
- No pre-signed device build, personal team ID, provisioning profile or iPhone companion component is shipped.

No software license is included in this preview. Public visibility alone does not grant rights to modify, distribute or otherwise reuse the source.

## Resumen en español

Demostración experimental para watchOS 10 o superior, con una guía dentro de la app para probar componentes del reloj, como la corona, vibración, movimiento, GPS, pulso reciente, micrófono y red. No almacena ni envía lecturas. Para instalar en un reloj real necesitas Xcode, configurar tu propia firma y disponer de un dispositivo reconocido por Xcode. La instalación física y el funcionamiento de los sensores no están verificados. No es una herramienta médica.
