# pos_kasir_stevanfleming

A new Flutter project.

## Supabase configuration

Copy `supabase.example.json` to `supabase.local.json`, then replace
`SUPABASE_PUBLISHABLE_KEY` with the publishable (or legacy anon) key from
Supabase Project Settings. Never use a secret or `service_role` key in Flutter.
The local config file is ignored by Git.

Run with the local configuration:

```sh
flutter run --dart-define-from-file=supabase.local.json
```

The project URL defaults to `https://kszzrnnmprfexsgjrblh.supabase.co` and can
also be overridden in the local JSON file. If you provide the REST endpoint
(`https://kszzrnnmprfexsgjrblh.supabase.co/rest/v1/`), the app normalizes it to
the project URL required by `Supabase.initialize`.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
