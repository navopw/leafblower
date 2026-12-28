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
- `*_verify_tests.blood` hold proofs with Blood's `verify`, in memory only: no disk, no bin. A new rule in
  `check_path` also goes into `rules` in `src/trash_verify_tests.blood`, and a new action of the app into `Act`
  in `src/app/model_verify_tests.blood`.
- The map comes first: nothing lies on top of it, and selecting something never moves it. Corners are round
  only where macOS rounds them, which is the window and the groups in the toolbar. `PRODUCT.md` has the rest.
- For work on the interface there is the `impeccable` skill in `.agents/skills/`. `.claude/skills/impeccable`
  is a link to it, because Claude Code only looks there. Update it with `npx impeccable update`.
- Command numbers are in `src/mac.blood` and `mac/leafblower_mac.m`. Change both.
- A release is `./build.sh --release NOTES.md` and a GitHub release named like its tag, `v2.0.0`, with both
  files from `build/release`. Installed apps read `releases/latest/download/appcast.xml`, so a latest release
  without it stops updates for everyone. The file has to be called `Leafblower.dmg`: the README links to it.
- Releases are signed with the self-signed certificate `Leafblower Release` in the keychain. macOS ties Full Disk
  Access to its SHA-1, which is in `build.sh`, and to the bundle identifier. Changing either takes the access away
  from everyone. Its private key never goes into the repository: whoever has it can sign an app that inherits the
  access, and nobody can revoke it. Keep a backup of it outside of this Mac.
- An ad hoc build that touches a protected folder resets the Full Disk Access of an installed release on the same
  Mac, because both have the same bundle identifier. `CODESIGN_IDENTITY="Leafblower Release" ./build.sh` keeps it.
- Never sign with a requirement of your own (`codesign -r`). One that only checks the identifier lets any app take
  over that access.
- Updates are signed with the Sparkle key in the keychain, account `leafblower`. Its public half is in
  `assets/Info.plist`. Without the private key no installed app can be updated again, so never replace it,
  and keep a backup of it outside of this Mac.
