## What does this PR do?

<!-- A short description of the change and the motivation behind it. -->

## Checklist

- [ ] Build succeeds and unit tests pass
- [ ] Payload format unchanged, or changed in the [Life Dashboard Protocol](https://github.com/owen282000/life-dashboard-protocol) first, with docs/webhook-schema.json copied from its release and docs/webhook.md updated to match
- [ ] No secrets in UserDefaults (use KeychainStore) and no health data in plain logs
- [ ] README or docs/ updated if behavior or configuration changed
- [ ] New or changed UI text has Dutch and German (`scripts/l10n.sh check` passes), and a changed screen was looked at in German
