# VEAYOS Allopathy ClinicalOS — Project Rules

## 1. Project Identity & Environment
- **Product:** VEAYOS Allopathy ClinicalOS
- **Clients:** Flutter (Android, iOS, Windows, macOS)
- **Backend:** AWS Amplify Gen 2 (TypeScript) in `ap-south-1`, using its own isolated testing environment.
- **Isolation:** Never connect to or reference any Derma cloud resources, Amplify outputs, or environments.

## 2. Code Style & Documentation
- Write all comments and documentation in **simple English**.
- **Every file** must start with a brief header comment explaining the file's purpose.
- **Every class and public function/method** must have a doc comment (`///` in Dart, `/** ... */` in TypeScript).
- **Explain WHY** in comments for all validation rules and permission checks (not just what the code does).
- Keep files **under ~300 lines**; split larger files into focused modules or widgets.

## 3. Architecture & Structure
- Organize Flutter code under:
  - `lib/core/` (shared theme, routing, network/API abstractions, utilities, constants)
  - `lib/features/<name>/{data,domain,presentation}/`
- **State management & routing:** Use **Riverpod** and **go_router**.
- **Separation of concerns:** Presentation screens and widgets must use **repositories** (via Riverpod providers), **never** call AWS/Amplify SDKs directly.

## 4. Security, Privacy & Data Handling
- **No secrets** (API keys, credentials, `.env` values, signing keys) in code or Git.
- **Never log PII/PHI or auth secrets:** Do not log patient/user names, phone numbers, ABHA numbers, diagnoses, or auth tokens.
- **Server-side enforcement:** Every permission and authorization check must be enforced on the server (Amplify Gen 2 / AppSync / Lambda), never only in the Flutter UI.
- **Fake data only:** Use only synthetic/fake data for development, seeds, and tests—never real patient or clinic data.

## 5. Verification & Honesty
- After each task, run:
  1. `dart format .` (or `dart format --output=none --set-exit-if-changed .` / format changed files)
  2. `flutter analyze`
  3. `flutter test`
- Report results honestly, including what is **not** done, skipped, or failing.
