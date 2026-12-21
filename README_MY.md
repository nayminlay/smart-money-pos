# Smart Money POS v4 — Mobile Money Agent

ဤ source package သည် မူရင်း Smart Money POS starter ကိုအခြေခံပြီး offline-first Mobile Money Agent POS foundation အဖြစ် ပြန်လည်တည်ဆောက်ထားသည်။

## ပါဝင်မှု
- KBZPay / WavePay / AYA Pay / Cash wallets
- Cash In, Cash Out, Wallet Transfer, Fee Income
- Expense, Debt Given, Debt Collected
- SQLite local ledger; Android နှင့် Windows desktop local persistence
- Ledger entries မှ wallet balance တွက်ချက်ခြင်း
- Transaction void (delete မလုပ်ဘဲ မှတ်တမ်းထားခြင်း)
- Supabase RLS backend foundation SQL

## Build
Install Flutter stable (Dart 3.3+), Android SDK / Android Studio and, for Windows, Visual Studio 2022 with Desktop development with C++.
Run:
```bash
flutter create . --platforms=android,windows
flutter pub get
flutter analyze
flutter test
flutter build apk --release
flutter build windows --release
```
Windows output folder: `build/windows/x64/runner/Release/`. Distribute the whole folder, not only the EXE.

## Cloud setup
1. Create a NEW Supabase test project.
2. Run `supabase/schema_v4.sql` in SQL Editor.
3. Configure Auth providers and redirect URIs after finalizing package/bundle IDs.
4. Client apps may contain only the publishable/anon key. Never ship `service_role`.
5. Cloud sync, Google OAuth UI, workspace invitation UX, cloud backup/restore and sync conflict handling are not wired into this source build.

## Accounting mapping in this starter
- Cash In / Cash Out / Transfer: selected source wallet decreases by principal; destination increases by principal.
- Service fee is credited to destination wallet.
- Expense / Debt Given decrease source wallet.
- Debt Collected / Fee Income increase destination wallet.
Confirm this mapping against the agent's actual operating process before use. No direct provider APIs are integrated; transactions are manually recorded.

## Production blockers
- Implement atomic server-side RPC for transaction + ledger entries.
- Add authenticated offline sync, idempotency and conflict resolution.
- Add encrypted local DB/key management and PIN/biometric lock.
- Add backup/restore, receipts, daily reports and role-management screens.
- Add automated tests for every transaction kind and RLS isolation.
- Complete dependency/security review and real-device QA.
This source has not been compiled in this environment; no APK/EXE binary is included.
