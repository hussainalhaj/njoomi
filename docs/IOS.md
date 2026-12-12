# NJOOMI on iPhone / iPad (App Store)

The iOS app is built in the cloud by **Codemagic** from this repository, using `codemagic.yaml`.
No Mac is needed. The Android and web builds stay on GitHub Actions.

## One-time setup
1. **Apple Developer Program**: account hussain_al_haj@hotmail.com (Individual).
2. **App Store Connect**: create the app NJOOMI, bundle ID `com.njoomi.family`, SKU `njoomi-ios`.
3. **App Store Connect API key** (Users and Access > Integrations > App Store Connect API):
   role *App Manager*. Download the `.p8` file once and keep it private. Never put it in this repo.
4. **Codemagic** (codemagic.io, sign in with GitHub, give access to `hussainalhaj/njoomi`):
   Teams > Integrations > Developer Portal > add the key as **NJOOMI ASC** (Issuer ID, Key ID, .p8 file).
5. In TestFlight, create an internal group named **NJOOMI testers**.

## Each release
Start the `ios-testflight` workflow in Codemagic, or push a tag such as `ios-1.1.0`.
Codemagic generates the iOS project (`flutter create` + `tool/patch_ios.dart`), signs it with the
App Store Connect key, builds the `.ipa` and uploads it to TestFlight.

## Notes
- Premium purchases on iPhone are not connected yet: the Premium screen says purchases from this
  device are coming soon. Before the first App Store (non-TestFlight) submission, Apple in-app
  purchases must be added (StoreKit products + server verification), as Apple requires its own
  payment system for digital subscriptions.
- Push notifications while the app is closed need an APNs key and Firebase Cloud Messaging (not set up).
