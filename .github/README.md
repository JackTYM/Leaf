<img src="Leaf.svg" alt="Leaf" width="120">

# Leaf

[JackTYM](https://github.com/JackTYM) maintains Leaf as an independent fork of [Feather](https://github.com/claration/feather), created by [@claration](https://github.com/claration). Feather provides the on-device signing and installation tools. Leaf organizes your installed apps and combines downloading, signing, and installation in one tap.

[Support Feather’s creator on GitHub Sponsors](https://github.com/sponsors/claration). Donations go directly to @claration.

## Install Leaf

Add this URL in Feather under **Sources → +**.

```text
https://raw.githubusercontent.com/JackTYM/Leaf/main/app-repo.json
```

You can also [download the IPA](https://github.com/JackTYM/Leaf/releases/latest/download/Leaf.ipa) and sign it with your own certificate. Leaf uses `io.github.jacktym.Leaf` and can coexist with Feather. Certificates, sources, and settings stay separate.

## Use your own repository

1. Import your signing certificate and provisioning profile in Leaf and select a working installation method.
2. Add your repository under **Sources** and tap **Install** on an app. Leaf downloads the IPA, checks its bundle ID, signs it, and opens the installer. Confirm any iOS prompts.
3. Pull down in **Library** to check for updates. Available updates appear at the top. Tap **Update** or **Update All** for two or more apps. Approve each iOS prompt. Leaf updates itself last. Dismissing the sheet stops the queue.

Leaf remembers the installed version, repository, signed bundle ID and selected certificate reference separately from the IPA files. For repository installs, Leaf adds a URL scheme when a slot is available so it can check whether iOS registered that build. It preserves existing schemes and respects **Remove URL Schemes**. Without a free slot Leaf relies on installer completion. Removing an app outside Leaf may leave a saved record. Swipe left on an unverified entry to remove it.

For apps installed before tracking was available, long-press the correct signed version in **IPA Files** and choose **Mark as Installed**.

Tap the folder in Library to manage **IPA Files**, including manual imports, signing, and exports. Saved files are separate from installed apps. Long-press **Install** for **Download Only**.

## Update Leaf using Sprout

Install Sprout from the same source first. Keep Leaf’s original bundle ID and sign its update with the same team as your installed copy.

- **From Leaf 1.0.0** download and sign the new Leaf IPA. In Library, long-press the signed copy, select **Export**, then choose the exported IPA in Sprout.
- **From Leaf 1.0.1** start the update and use **Share with Sprout**. Select Sprout from the share sheet or save the file and open it in Sprout.
- **From Leaf 1.0.2 onward** install Sprout 1.0.1 or newer first. Leaf opens Sprout automatically for its own updates, including when you usually install with iDevice. If the handoff fails, return to Leaf and tap **Share with Sprout**.

Confirm **Install Leaf** in Sprout and keep it open during the transfer. Sprout checks the bundle ID and version format. Only open packages from sources you trust. iOS verifies the signature. Sprout does not need access to your signing keys.

Sprout uses Semi Local with a loopback-only server. The manifest service at api.palera.in receives the app name, bundle ID, version and local download URL. The IPA stays on the device. This requires internet access. On Leaf 1.0.0, try **Only use localhost address** when using cellular data.

Fully Local requires an iOS-trusted certificate for a hostname that resolves to this device. Leaf downloads the archived Backloop pack on the first Fully Local install when no files are present. You can also tap **Update SSL Certificates** in Settings → Installation → Fully Local. [Backloop](https://backloop.dev/) stopped issuing certificates. The shared certificate expired on October 29, 2026, so iOS may reject it. Leaf leaves system trust checks enabled. Custom files in Documents take priority and are never overwritten. The iDevice method in Leaf requires pairing and a tunnel.

### Diagnose Fully Local

Under **Settings → Installation**, select **Server → Fully Local** and tap **Test Local HTTPS**. Leaf checks the files and certificate dates, then requests a temporary health endpoint using the configured hostname and normal iOS trust checks. No IPA is served by the test. **Last server install** shows the latest stage, including a one-time Semi Local retry. If Leaf cannot confirm a repository install after transfer, **Retry Install** reuses the signed IPA and **Export IPA** saves a copy for troubleshooting.

## Build

Clone with submodules, open `Feather.xcodeproj` in Xcode, and select the Feather scheme. Build the companion with the Sprout scheme in `Sprout.xcodeproj`. The internal project name is retained for compatibility. The [vector icon](Leaf.svg) was redrawn from a ChatGPT Image concept.

## Acknowledgements

- [C (@claration)](https://github.com/claration) created Feather. [Asami](https://github.com/Nyasami) contributed to Feather’s development, and [Lakhan Lothiyi](https://github.com/llsc12) worked on AltStore repository support.
- [ZIPFoundation](https://github.com/weichsel/ZIPFoundation) reads the app metadata in Sprout.
- [idevice](https://github.com/jkcoxson/idevice) provides device communication for installation.
- [Vapor](https://github.com/vapor/vapor) powers the local web server, with setup code from [Asspp](https://github.com/Lakr233/Asspp).
- [Zsign](https://github.com/zhlynn/zsign) powers on-device signing.
- [LiveContainer](https://github.com/LiveContainer/LiveContainer) contributed fixes and guidance.
- [Nuke](https://github.com/kean/Nuke) handles image caching.
- [plistworker](https://github.com/palera1n/plistworker) generates installation manifests for Semi Local installation.

## License

Leaf and its upstream project Feather are distributed under [GPL-3.0](../LICENSE). Leaf adds repository-driven signing, installation, update discovery, and new artwork.
