# Google Maps — one-time setup

The tracking screen uses `google_maps_flutter`. Without a key the app still
runs: the map area shows a friendly "Map preview unavailable" card and the ETA
card, LIVE/STALE badge and stale warning keep working.

## 1. Get an Android key

1. <https://console.cloud.google.com/> → create/select a project.
2. **APIs & Services → Library** → enable **Maps SDK for Android**.
3. **APIs & Services → Credentials → Create credentials → API key**.
4. Restrict the key (required before shipping):
   - **Application restrictions → Android apps**
   - Package name: `com.foodieit.university.foodieit`
   - SHA-1 of the signing cert:

     ```bash
     # debug (what `flutter run` uses)
     keytool -list -v -alias androiddebugkey \
       -keystore ~/.android/debug.keystore -storepass android -keypass android
     ```

## 2. Put the key in the right place (never commit it)

Two options, both keep the key out of git:

**A. `android/secrets.properties` (recommended for local dev)**

Create `android/secrets.properties` (already in `android/.gitignore`):

```properties
GOOGLE_MAPS_API_KEY=AIza...your-key...
```

`android/app/build.gradle.kts` reads it and substitutes
`${GOOGLE_MAPS_API_KEY_PLACEHOLDER}` in the manifest at build time.

**B. CI / other machines**

Same file, injected from the CI secret store. Do **not** replace the placeholder
inside `AndroidManifest.xml` with a literal key.

With no secret configured the placeholder resolves to `YOUR_API_KEY_HERE`, which
Google rejects → the fallback card appears instead of a blank grey map.

### Why the fallback needs a key hint from Dart

`--dart-define=GOOGLE_MAPS_KEY=AIza...` is **only** used to pick the right
fallback wording ("add your key" vs "couldn't load"). The SDK itself takes the
key from the manifest; do not put it in Dart source.

## 3. Run

```bash
flutter run --dart-define=GOOGLE_MAPS_KEY=AIza...
```

An emulator image with **Google Play** services is required
(`sdkmanager "system-images;android-34;google_apis_playstore;x86_64"`).

## iOS (optional)

Map display needs `ios/Runner/AppDelegate.swift` to call
`GMSServices.provideAPIKey(...)` and `GoogleMaps` in the Podfile; not wired up
yet because the task targets Android.

## Location permission (rider side only)

`ACCESS_FINE_LOCATION` / `ACCESS_COARSE_LOCATION` are declared in
`AndroidManifest.xml` and requested at runtime by `geolocator` the first time a
rider marks an order **picked up**. The customer app never asks for location.

## Troubleshooting

| Symptom | Cause |
| --- | --- |
| Grey map, no markers, log says `Authorization failure` | Key restricted to a different package/SHA-1, or Maps SDK for Android not enabled. |
| "Map preview unavailable" card | Placeholder key still in place → see step 2. |
| "Map could not load" card after 10 s | Play Services missing on the emulator image, or no network. |
| Rider card shows "location (GPS) is off" | Emulator **Extended controls → Location** → turn on, then **Retry GPS**. |
