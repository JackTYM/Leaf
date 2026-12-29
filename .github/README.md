<img src="Leaf.svg" alt="Leaf" width="120">

# Leaf

[JackTYM](https://github.com/JackTYM) maintains Leaf as an independent fork of [Feather](https://github.com/claration/feather), created by [@claration](https://github.com/claration). Feather provides the on-device signing and installation tools. Leaf adds an Updates section to Sources and combines downloading, signing, and installation in one tap.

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
3. Pull down in **Sources** to refresh. **Updates** compares the repo version with the last signed version in Leaf. If installation was cancelled, retry from the signed copy in Library.

Long-press **Install** for **Download Only**. Manual signing remains available in Library.

## Installation notes for 1.0.0

Use Feather to update Leaf or Leaf to update Feather. The Server method cannot replace the app running the installer. The iDevice method has a separate self-update path that requires pairing and a tunnel.

This release omits the expired upstream Fully Local TLS certificate. Use a valid replacement, Semi Local, or a configured iDevice installation. Semi Local uses an external service to generate the installation manifest.

## Build

Clone with submodules, open `Feather.xcodeproj` in Xcode, and select the Feather scheme. The internal project name is retained for compatibility. The [vector icon](Leaf.svg) was redrawn from a ChatGPT Image concept.

## Acknowledgements

- [C (@claration)](https://github.com/claration) created Feather. [Asami](https://github.com/Nyasami) contributed to Feather’s development, and [Lakhan Lothiyi](https://github.com/llsc12) worked on AltStore repository support.
- [idevice](https://github.com/jkcoxson/idevice) provides device communication for installation.
- [backloop.dev](https://backloop.dev/) provides local HTTPS certificates.
- [Vapor](https://github.com/vapor/vapor) powers the local web server, with setup code from [Asspp](https://github.com/Lakr233/Asspp).
- [Zsign](https://github.com/zhlynn/zsign) powers on-device signing.
- [LiveContainer](https://github.com/LiveContainer/LiveContainer) contributed fixes and guidance.
- [Nuke](https://github.com/kean/Nuke) handles image caching.
- [plistworker](https://github.com/palera1n/plistworker) generates installation manifests for Semi Local installation.

## License

Leaf and its upstream project Feather are distributed under [GPL-3.0](../LICENSE). Leaf adds repository-driven signing, installation, update discovery, and new artwork.
