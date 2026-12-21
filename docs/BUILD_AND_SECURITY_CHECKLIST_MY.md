# Release Checklist

- [ ] Validate wallet direction for Cash In and Cash Out with the agent.
- [ ] Confirm opening balances and fee destination rules.
- [ ] Add unit/integration tests for all transaction kinds.
- [ ] Test voided transactions and ledger balance recalculation.
- [ ] Add encrypted local storage and OS-backed key management.
- [ ] Implement atomic server RPC, offline sync and conflict resolution.
- [ ] Test RLS using separate workspaces and admin/owner accounts.
- [ ] Ensure no service-role key or secrets are in source or binaries.
- [ ] Test airplane mode, app restart, low storage, interrupted writes.
- [ ] Build signed APK/AAB and a Windows installer after QA.
