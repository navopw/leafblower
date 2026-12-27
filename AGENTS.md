# Leafblower

A Blood package. `blood guide list` has the language and library topics.

- In a fresh clone: `blood pkg fetch`, once. `./build.sh` does it too.
- After an edit: `blood test`. Before you finish: `blood check`, `blood lint`, and `./build.sh`.
- Look at changes to the interface without a window:
  `blood run leafblower.snapshot.main -- FOLDER OUT_DIR` writes a PNG of every state.
- **Never try out trashing on real files.** Use `--sandbox DIR`. Tests make their own folders with
  `std.test.TempDir` and get `Bin.Folder`; only `src/main.blood` and `src/tools/trash_check.blood` may
  provide `leafblower.mac.SystemTrash`.
- `leafblower.trash.check` runs right before every move. Keep it that way, and add a test with every
  new rule.
- Command numbers are in `src/mac.blood` and `mac/leafblower_mac.m`. Change both.
