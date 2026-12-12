---
name: release-mac
description: Build, check and publish a release of Wao for Mac. This covers the Developer ID DMG, notarization, the Sparkle appcast, the GitHub release and the site deploy. Use it when asked to release, ship or publish the Mac app, to bump its version, or to fix Mac updates, signing or the Accessibility grant.
---

# Release Wao for Mac

`tools/release_mac.sh` builds the release. This skill covers what the script can't do: what to set up before running it, how to check the result, and the order to publish in.

## Before the build

- The machine needs four things:
  - A "Developer ID Application" identity. Check with `security find-identity -v -p codesigning`.
  - `asc` signed in. The script notarizes with it.
  - The Sparkle EdDSA key in the login keychain under account `wao`.
  - The vendored engines in `Packages/WaoCore/Vendor`. Copy them from another worktree, or run the fetch scripts in AGENTS.md.
- Branch from `origin/main`.
- Bump the `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` under the WaoMac target in `project.yml`. The project-level versions belong to iOS. Sparkle compares the build number, so it must be higher than the newest `sparkle:version` in `site/public/mac/appcast.xml`.
- Run `python3 tools/check_repo.py` and `cd Packages/WaoCore && swift test`. Both must pass.

## Build

Run `sh tools/release_mac.sh > build/release.log 2>&1`. It takes several minutes, because notarization waits on Apple. A good run ends with the notary status `Accepted`, then "The staple and validate action worked!", then the publish commands. The script also rewrites `site/public/mac/appcast.xml` and `site/public/_redirects`.

## Check the DMG

1. Run `spctl -a -vv -t open --context context:primary-signature build/mac-release/Wao-<version>.dmg`. It must print `source=Notarized Developer ID`.
2. Check the app the way a browser download would see it:
   - Mount the DMG and copy `Wao.app` out.
   - Mark the copy as downloaded with `xattr -w com.apple.quarantine "0081;$(printf %x $(date +%s));Safari;" Wao.app`.
   - Run `spctl -a -vv -t execute Wao.app`. It must print `accepted`.
3. Ask the maintainer to install the DMG over `/Applications/Wao.app` and dictate once, so the text is pasted with ⌘V. Don't launch a second copy while theirs is running, because both copies listen for the same talk key and `waomac://` URLs. This is a smoke test of packaging and signing only. It doesn't confirm a fix for a bug that builds up over time, which a fresh install clears, so the release PR must say which fix-specific repro wasn't run.

## Publish

Publishing is public, so get the maintainer's go-ahead first. Then follow these steps in order. The appcast and `/mac/download` must never point at an asset that doesn't exist yet.

1. Write the release notes in Thai, starting from the previous release's body (`gh release view mac-v<previous> --repo peerasak-u/Wao --json body -q .body`) so the layout stays the same. Lead with private, fast and on-device. Say เว่า, not พูด.
2. Run `gh release create mac-v<version> build/mac-release/Wao-<version>.dmg --repo peerasak-u/Wao --target <release branch> --latest --title "Wao for Mac <version>" --notes-file <notes>`.
3. Download the asset back from GitHub. Its `shasum -a 256` must match the local DMG.
4. Commit the appcast and `_redirects`, open the PR, and merge it with a merge commit. A squash merge would leave the release tag on a commit that isn't on `main`.
5. On the merged `main`, check the tag is on it with `git merge-base --is-ancestor mac-v<version> origin/main`, and stop if that fails. Then run `(cd site && npx wrangler deploy)`.
6. Check the live site:
   - `curl -s https://wao.peerasak.com/mac/appcast.xml` lists the new build.
   - `curl -sI https://wao.peerasak.com/mac/download` returns a 302 to the new DMG.

## When something breaks

- **No Developer ID identity, or it has expired.** The current one expires on 2028-01-11. Only the Account Holder can create one. The Apple ID signed into Xcode is an Admin, and Apple refuses the ASC API key too.
  1. The Account Holder signs in at developer.apple.com and creates a Developer ID Application certificate with the G2 Sub-CA, uploading a CSR.
  2. Import the `.cer` into the keychain that holds the CSR's private key.
- **Sparkle key lost.** Installed copies can only take updates signed with the key behind `SUPublicEDKey`. A backup is in `~/.appstoreconnect/wao-signing/sparkle-ed25519-wao.key`. Restore it with `generate_keys --account wao -f <file>`. The `generate_keys` tool is in Sparkle's `bin` folder, which the script caches under `~/Library/Caches/`.
- **The Accessibility switch is on, but Wao still asks for permission.** The grant belongs to a build with a different signature, such as a development build. Run `tccutil reset Accessibility com.peerasak.wao.mac`, then grant it again from ทั่วไป.
- **Intel Macs.** They aren't supported. The vendored ONNX Runtime and Typhoon engines are arm64 only, so WaoMac sets `ARCHS: arm64`.
