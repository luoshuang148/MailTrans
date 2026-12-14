# MailTrans distribution

MailTrans 1.0.0 (build 14) targets Apple Silicon and macOS 26.4 or later. The app is **ad-hoc signed and unnotarized**. Gatekeeper may block downloads. Users can [build from source](getting-started.md#build-from-source).

## Build and verify

Use full Xcode with macOS SDK 26.5 or newer on Apple Silicon. Run the local translation check with the English and Simplified Chinese models installed.

```sh
python3 -m unittest discover -s Sources -p 'test_*.py' -v
python3 Sources/build.py
python3 Sources/verify_worker.py
python3 Sources/package_release.py --output-dir work/release
```

The packager checks the app identity, versions, architecture, deployment target, executable permissions and signature. It rejects unexpected files and escaping symlinks. The only sample message is the synthetic fixture bundled with the app. It extracts and verifies the completed archive before replacing the output ZIP.

[CI](../.github/workflows/ci.yml) runs the portable tests, native suites, app build and packaging checks. It does not install language models or publish releases.

## Publish

1. Match the tag to the application version, check CI and record actual [compatibility coverage](compatibility.md).
2. Publish a stable Latest release with short notes, platform requirements and signing status. Attach only `MailTrans-1.0.0-macos-arm64.zip`.
3. Download the public ZIP, compare it with the local archive and verify the extracted app with `codesign --verify --deep --strict MailTrans.app`.
4. Move previous releases back to draft without removing tags or assets. Check the public list and homepage download link.

## Optional future Developer ID distribution

This is a separate release process requiring an existing local Developer ID Application identity, paid membership and an existing `notarytool` keychain profile. Neither the build nor CI creates, requests or uploads certificates, passwords or API keys. The current development packager does not notarize an app or create a notarized release.

For an authorized future release, use your existing identity and keychain profile locally. Set `MAILTRANS_SIGNING_IDENTITY` and `MAILTRANS_NOTARY_PROFILE` to their local names, then sign from the inside out:

```sh
codesign --force --timestamp --options runtime --sign "$MAILTRANS_SIGNING_IDENTITY" --entitlements work/mail-real/extension.entitlements outputs/MailTrans.app/Contents/PlugIns/MailTranslationProbe.appex
codesign --force --timestamp --options runtime --sign "$MAILTRANS_SIGNING_IDENTITY" outputs/MailTrans.app/Contents/Helpers/LanguageSetup.app
codesign --force --timestamp --options runtime --sign "$MAILTRANS_SIGNING_IDENTITY" outputs/MailTrans.app/Contents/MacOS/TranslationWorker
codesign --force --timestamp --options runtime --sign "$MAILTRANS_SIGNING_IDENTITY" outputs/MailTrans.app/Contents/MacOS/MailTransLifecycle
codesign --force --timestamp --options runtime --sign "$MAILTRANS_SIGNING_IDENTITY" outputs/MailTrans.app
codesign --verify --deep --strict --verbose=2 outputs/MailTrans.app
mkdir -p work/notary
ditto -c -k --keepParent outputs/MailTrans.app work/notary/MailTrans-submission.zip
xcrun notarytool submit work/notary/MailTrans-submission.zip --keychain-profile "$MAILTRANS_NOTARY_PROFILE" --wait
xcrun stapler staple outputs/MailTrans.app
xcrun stapler validate outputs/MailTrans.app
spctl --assess --type execute --verbose=2 outputs/MailTrans.app
```

Check the submission result and log; stapling or assessment failures must stop release. Stapling changes the app bytes, so create and verify a fresh final archive afterward with a distinct notarized release name. Test the downloaded, quarantined final app and Mail extension on another Mac before claiming compatibility. Successful ad-hoc development checks cannot substitute for these checks.
