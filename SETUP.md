# One-time setup

The folders, `CLAUDE.md` files and `.gitignore` are already in place. Two steps remain:
generating the Flutter app and the Rails app. Each tool writes its own files into the
existing `mobile/` and `backend/` folders. You can paste each section into Claude Code
and ask it to run it.

## 1. Flutter app (run on Windows, in the repo folder)

Needs: Flutter SDK and Android Studio installed.

```
cd mobile
flutter create --org com.app --project-name hi_coach --platforms android,ios .
```

Then, still in Claude Code, ask it to:

1. Set the Android `applicationId` in `android/app/build.gradle.kts` to `com.app.hiCoach`
   (exact case; `flutter create` produces `com.app.hi_coach`).
2. Set the iOS `PRODUCT_BUNDLE_IDENTIFIER` for the Runner target in
   `ios/Runner.xcodeproj/project.pbxproj` to `com.app.hiCoach` (all build configurations).
3. Run `flutter test` and `flutter analyze`, then commit.

If `flutter create` asks to overwrite `CLAUDE.md` or `.gitkeep` files, answer no.

## 2. Rails app (run in WSL / Linux, in the repo folder)

Needs: Ruby (latest stable 3.4 or newer), PostgreSQL, and Rails 8 (`gem install rails`).

```
rails new backend --database=postgresql --skip-git --skip-kamal
```

- `--skip-git`: the repo already exists; its ignores are in the root `.gitignore`.
- `--skip-kamal`: deployment is Google Cloud Run through GitHub Actions, not Kamal.
- If it asks to overwrite `CLAUDE.md` or `.gitkeep` files, answer no.

Then ask Claude Code to set the app time zone to Singapore, run `bin/rails test`, and commit.

## 3. Codemagic

After step 1 is pushed, add `codemagic.yaml` at the repo root (with
`working_directory: mobile`), then click **Check for configuration files** in Codemagic.
