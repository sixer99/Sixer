# Sixer — Cricket Scoring App

Sixer is a cricket scoring application built with Flutter and Dart. It uses Supabase for match data and authentication, and Cloudflare Pages for the web deployment.

- **Live web app:** https://sixer-2an.pages.dev
- **Repository:** https://github.com/sixer99/Sixer

## Project features

The app includes tournament and match workflows, live scoring, score event recording, and cricket-specific scoring options. The live scoring screen currently supports:

- Batter and bowler name entry
- Runs, extras, wickets, and penalty-run recording
- Over and legal-ball tracking
- Batter and bowler statistics
- Undoing the latest recorded delivery
- Super-ball and super-over modes

Features and configuration may evolve as development continues.

## Technology

- Flutter / Dart
- Supabase (authentication and match data)
- Cloudflare Pages (web hosting)
- GitHub Actions (Flutter web build workflow)

## Run locally

1. Install the Flutter SDK and ensure `flutter` is available in your terminal.
2. Clone this repository:
   ```bash
   git clone https://github.com/sixer99/Sixer.git
   cd Sixer
   ```
3. Install dependencies:
   ```bash
   flutter pub get
   ```
4. Configure the required Supabase project URL and anon key using the app's existing configuration/setup.
5. Run the app:
   ```bash
   flutter run
   ```

For a web build:
```bash
flutter build web
```

## Tests

Run the Flutter tests with:
```bash
flutter test
```

## Deployment

The repository is connected to Cloudflare Pages. Pull requests can create preview deployments; merges to the default `main` branch trigger the production build/deployment workflow.

## Flutter resources

- [Flutter documentation](https://docs.flutter.dev/)
- [Dart documentation](https://dart.dev/)
- [Supabase Flutter documentation](https://supabase.com/docs/guides/getting-started/quickstarts/flutter)
- [Cloudflare Pages documentation](https://developers.cloudflare.com/pages/)
