# Signing and notarizing Code Cat

Releases are signed with a **Developer ID Application** certificate, built with the hardened runtime and
the entitlements in `CodeCat.entitlements`, and notarized by Apple. The ticket is stapled to both the app and
`Code Cat.dmg`, so they open without a warning, even offline.

| Where | What does it |
| --- | --- |
| `build.sh` | Signs the app: `CODECAT_SIGN_ID` if set, else a valid Developer ID Application certificate, else a self-signed `Code Cat Signing`, else ad hoc. Hardened runtime always on. |
| `make-dmg.sh` | Builds with a secure timestamp. If the app is Developer ID signed: notarizes and staples the app, builds the disk image, signs it, notarizes and staples it. `CODECAT_NOTARIZE=0` skips notarizing for a quick local test. |
| `tools/notarize.sh` | Signs in to Apple's notary service (API key, keychain profile, or Apple ID) and waits for the answer. On a rejection it prints Apple's log. |
| `release.sh` | Refuses to publish a Developer ID release that isn't notarized; checks the signature, the staples and Gatekeeper before publishing. |
| `.github/workflows/release.yml` | Same, on GitHub, from the secrets below. Stops, publishing nothing, if the Developer ID certificate or the notary secrets are missing. Forks can release without them, ad hoc. |

Building from source needs none of this. Without a certificate the app is signed ad hoc and works the same;
macOS just asks for permissions again after each build. The app never needs any permission to run.

## One-time setup (only the account holder can do this)

A new or renewed membership can take a while to activate before Apple lets you make certificates.

### 1. The Developer ID Application certificate

- If you had one before, it may still be valid (they last up to 5 years; check the expiry date). In **Keychain Access › My Certificates**,
  look for **Developer ID Application: …** that isn't expired and has a private key under it.
- Otherwise: **Xcode › Settings › Accounts**, pick your team, **Manage Certificates…**, **+**,
  **Developer ID Application**. (Or make a CSR in Keychain Access and create it at developer.apple.com.)
- Export it: in Keychain Access, right-click the certificate, **Export…**, save as `.p12` with a strong
  password. Keep the `.p12` and its password in your password manager, never in the repo.

### 2. An App Store Connect API key, for notarizing

App Store Connect › **Users and Access › Integrations › App Store Connect API › Team Keys**, **+**,
access **Developer**. Note the **Key ID** and the **Issuer ID** above the list, and download
`AuthKey_<KeyID>.p8` (Apple only lets you download it once). Keep it in your password manager too.

### 3. This Mac: a notary profile

```bash
xcrun notarytool store-credentials code-cat-notary \
  --key ~/Downloads/AuthKey_XXXXXXXXXX.p8 --key-id XXXXXXXXXX --issuer xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx
```

It saves the key in your login keychain, so you can delete the `.p8` from Downloads afterwards.
(Without an API key: `xcrun notarytool store-credentials code-cat-notary --apple-id you@example.com --team-id TEAMID`
and an app-specific password from account.apple.com.)

Then test: `./make-dmg.sh` should end with "signed with Developer ID, notarized and stapled".

### 4. GitHub secrets

In the repository's **Settings › Secrets and variables › Actions**, or with `gh` from the folder that has the files:

| Secret | Value |
| --- | --- |
| `MACOS_CERTIFICATE` | the Developer ID `.p12`, base64 (replaces the old Code Cat Signing one) |
| `MACOS_CERTIFICATE_PWD` | the `.p12`'s password |
| `APPLE_API_KEY` | the `.p8`, base64 |
| `APPLE_API_KEY_ID` | the Key ID |
| `APPLE_API_ISSUER_ID` | the Issuer ID |

```bash
base64 -i DeveloperID.p12 | gh secret set MACOS_CERTIFICATE -R CGnomazoid/code-cat
gh secret set MACOS_CERTIFICATE_PWD -R CGnomazoid/code-cat      # asks for the value
base64 -i AuthKey_XXXXXXXXXX.p8 | gh secret set APPLE_API_KEY -R CGnomazoid/code-cat
gh secret set APPLE_API_KEY_ID -R CGnomazoid/code-cat
gh secret set APPLE_API_ISSUER_ID -R CGnomazoid/code-cat
```

Instead of the three `APPLE_API_*` secrets, `APPLE_ID`, `APPLE_TEAM_ID` and `APPLE_APP_PASSWORD` work too.

Set these before the next merge to `main`. Until they're all there, and `MACOS_CERTIFICATE` holds the Developer ID
certificate rather than the old self-signed one, the release stops with an error and nothing is published.

## Good to know

- **Permissions reset once.** macOS ties Accessibility, Screen Recording and microphone to the signature, so
  the first Developer ID release asks for them again (the app already explains this after an update). After
  that, updates keep them. A line in `Resources/whats-new.txt` for that release can say so.
- **Updates.** The first Developer ID release installs over self-signed and ad-hoc copies. From then on the
  updater only accepts a new version signed by the same team.
- **The certificate shows the account's name.** Anyone can see the name on a Developer ID certificate with
  `codesign -dv`. The scripts and workflow never print or store it; they pick the certificate by fingerprint.
- **Renewing.** The current Developer ID certificate expires on January 28, 2028. They can last up to 5 years, but
  Apple sets the date, so check it. Already-signed releases keep working after one
  expires (the secure timestamp proves when they were signed). Make a new one, then redo steps 1 and 4.
