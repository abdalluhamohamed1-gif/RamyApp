# Ramy Voice App

Flutter starter client for `abdalluhamohamed1-gif/my-voice-server`.

## Run

```bash
flutter pub get
flutter run
```

The default API URL is for Android Emulator: `http://10.0.2.2:8080/api/tts/synthesize`. To point the app to a deployed server, pass its HTTPS endpoint:

```bash
flutter run --dart-define=VOICE_API_URL=https://YOUR_HOST/api/tts/synthesize
```

On a physical phone during local development, use the computer's LAN IP instead of `10.0.2.2`; keep the phone and computer on the same network. Production should use HTTPS.

## Uploading a test voice

Run the app, enter text, tap **اختر عينة صوت WAV**, and select a clean WAV recording from the phone. The app uploads it directly to the voice server for that request; it does not save the recording in this GitHub repository. Use only your own voice or a recording you have permission to use. Do not commit voice samples, API secrets, or credentials.
