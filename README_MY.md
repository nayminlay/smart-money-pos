# Smart Money POS v5 — Full Cloud Edition (development package)

ဤ v5 package သည် v4 Flutter project ကို အခြေခံထားပြီး Supabase ချိတ်ဆက်ရန် configuration/service layer နှင့် Customer/RLS/atomic transaction SQL migration ကို ထပ်ထည့်ထားသည်။

## ပါဝင်မှု
- KBZPay / WavePay / AYA Pay / Cash wallet foundation
- Cash In, Cash Out, Transfer, Fee Income, Expense, Debt Given, Debt Collected
- Android / Windows အတွက် Flutter project
- Local SQLite ledger (v4 မှ ဆက်လက်ထိန်းသိမ်းထားသည်)
- Supabase optional initialization (credentials မရှိလည်း offline local app စတင်နိုင်သည်)
- Supabase Auth service methods, workspace creation/read, customer service methods
- Customer table + RLS + atomic transaction RPC SQL migration

## Cloud Setup
မြန်မာလို လမ်းညွှန်ကို `docs/CLOUD_SETUP_MY.md` တွင်ဖတ်ပါ။
1. `supabase/schema_v4.sql` ကို အရင် run ပါ။
2. `supabase/schema_v5_additions.sql` ကို နောက် run ပါ။
3. Project URL နှင့် Publishable/anon key ကို `--dart-define` ဖြင့် ထည့်ပါ။
4. `service_role` key ကို app ထဲ မထည့်ပါနှင့်။

## Build
Flutter stable, Android SDK နှင့် Windows အတွက် Visual Studio 2022 Desktop C++ workload လိုအပ်သည်။
```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
flutter build windows --release --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
```

## မပြီးသေးသော Production အလုပ်များ
- Login/workspace/customer UI ကို service layer နှင့် ချိတ်ဆက်ရန်
- Local transaction outbox, cloud push/pull, retry နှင့် conflict resolution
- Receipt/PDF, reports, role screens
- Encrypted local DB/key storage
- Accounting mapping, RLS isolation နှင့် real-device tests

ဤ ZIP သည် source-code development package ဖြစ်ပြီး APK/EXE binary မပါဝင်ပါ။ Production အသုံးမပြုမီ အထက်ပါအလုပ်များနှင့် accounting rules ကို စမ်းသပ်အတည်ပြုရန် လိုအပ်သည်။
