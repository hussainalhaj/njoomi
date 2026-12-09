# Google Play upload key

Builds on `main` are signed with the Play **upload key** when these repository secrets exist
(Settings → Secrets and variables → Actions):

* `ANDROID_KEYSTORE_BASE64` – the keystore file, base64-encoded
* `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_PASSWORD`
* `ANDROID_KEY_ALIAS` – `njoomi-upload`

With the secrets set, each build's GitHub release contains `NJOOMI-<build>.aab` – upload that file to Play Console.
Without them, builds are signed with a test key and only the `.apk` (for family devices) is produced.

The key itself is **never** stored in this repository. The owner keeps a private backup of `njoomi-upload.jks`
and its password. Upload key certificate SHA-256:
`96:F6:3C:75:4D:EF:BD:CB:18:67:E8:0F:BE:A2:3B:A5:7A:CB:74:F4:ED:34:2F:CA:1A:D6:D8:34:9F:B3:D2:8C`

Google Play App Signing holds the final app-signing key. If the upload key is ever lost, request an upload key
reset in Play Console → Test and release → App integrity.
