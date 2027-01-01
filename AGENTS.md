# Updating this Mac app

Edit main.swift here. Use `./build` to compile and verify or `./build install` to update the installed app. Run the installer only between dictations. Keep CFBundleIdentifier, the designated requirement and the login launcher stable. The build requires the existing local certificate in the login Keychain. Never fall back to ad hoc signing. Signing.cer contains only the public certificate.

Verify with `codesign --verify --strict` and `codesign -dr -` against the installed application. Confirm the app reports Ready in the status file under ~/Library/Caches/local.craigtalbot.QwenDictation. Check both the Fn shortcut and microphone capture after a signing change. The user's history is private and separate from the source code.
