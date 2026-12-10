---
name: rust-macos-no-clt
description: Fix Rust and cargo link failures on Apple Silicon Macs that have no Xcode Command Line Tools, where /usr/bin/cc is a stub that prints an "install developer tools" message. Use this skill whenever cargo build, check or test fails at the link step, errors mention xcode-select, missing developer tools, cc failing, or /Library/Developer/CommandLineTools being absent, or when the user cannot or will not install CLT or Xcode but wants to compile Rust, including when macOS declines or fails the installer because storage is low. This setup involves no system installer or prompt. Sets up rustup's rust-lld as ld64.lld, a downloaded macOS SDK, and a cc shim that translates cc flags into ld64.lld flags.
---

# Rust on macOS without Command Line Tools

This skill builds Rust projects on an Apple Silicon Mac that has no CLT. It uses rustup's bundled `rust-lld` as `ld64.lld`, a macOS SDK downloaded from Apple, and a shim (`scripts/cc-wrap.sh`) that cargo calls in place of `cc`.

All files install under `~/.your-work/`.

## Check first

1. Confirm the symptom. Run `ls /Library/Developer/CommandLineTools`. A missing directory plus a link-step failure confirms it. Do not run `cc` or `git` to test, because both are the stubs.
2. Run `uname -m`. The setup supports `arm64` only. Tell the user and stop on any other value.
3. Ask whether the user can install the real CLT with `xcode-select --install`. If the install works, recommend it and stop. If macOS declines or fails it, for example because storage is low, continue. This setup uses no system installer, so there is no prompt for macOS to deny, and no step needs `sudo`.
4. Find the linker with `find ~/.rustup/toolchains -name rust-lld`. Use the path under `lib/rustlib/aarch64-apple-darwin/bin/`. If nothing turns up, tell the user rust-lld is missing from their toolchain and stop.

## Steps

1. **SDK.** Claude cannot download it, because Apple requires an Apple ID sign-in. Ask the user to download Command Line Tools for Xcode from https://developer.apple.com/download/all/ and extract the SDK without installing:
   - Mount the `.dmg`, then run `pkgutil --expand-full <pkg> <output-dir>` on the `.pkg` inside.
   - Copy the `MacOSX*.sdk` directory from the output to `~/.your-work/sdk/`.
   - With Xcode installed, copy from `/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/` instead.

   Peak storage use exceeds the final footprint. The download, the expanded package and the SDK (about 2 GB) coexist until cleanup. Check free space with `df -h ~` before this step, and tell the user to delete the `.dmg` and the expanded output once the SDK sits in `~/.your-work/sdk/`.

   If the user already has an SDK somewhere, use it. Verify with `ls <sdk>/usr/lib/libSystem.tbd` and `ls <sdk>/System/Library/Frameworks`.

2. **Install the scripts.** From this skill's folder:
   ```bash
   mkdir -p ~/.your-work/bin ~/.your-work/sdk
   cp scripts/cargo-env.sh ~/.your-work/cargo-env.sh
   cp scripts/cc-wrap.sh ~/.your-work/bin/cc-wrap.sh
   chmod +x ~/.your-work/bin/cc-wrap.sh
   ```

3. **Match the SDK version.** Both scripts name `MacOSX26.1.sdk`. If the SDK directory has a different name, edit `SDKROOT` in `~/.your-work/cargo-env.sh` and the fallback path in `~/.your-work/bin/cc-wrap.sh`.

4. **Link LLD.** Use the path from the check above:
   ```bash
   ln -s <path-to-rust-lld> ~/.your-work/bin/ld64.lld
   ln -s <path-to-rust-lld> ~/.your-work/bin/ld.lld
   ```

5. **Verify.** Run cargo through the environment in the same command, so the variables apply:
   ```bash
   source ~/.your-work/cargo-env.sh && cargo check --all-targets
   ```
   Report success only after this command passes.

## Working rules

- Prefix every cargo command with `source ~/.your-work/cargo-env.sh &&`. Each shell needs the environment.
- Ask before editing `~/.zshrc` or any other shell profile.
- Tell the user these caveats after setup:
  - The shim links and does not compile. It exits 0 on `-c`, `-S`, `-E`, `-emit-llvm`, and when no `-o` is given, so a build script that compiles C gets a success code and no object file. A crate that needs a C compiler requires the real CLT.
  - Only the `aarch64-apple-darwin` target is covered.
  - Source archives the user ships carry no SDK or linker paths. Each machine needs its own setup.

## Diagnosing failures

- Cargo still calls `/usr/bin/cc`: the environment is not loaded in that shell. Check `echo $CARGO_TARGET_AARCH64_APPLE_DARWIN_LINKER`.
- `ld64.lld: no such file`: the symlink is broken. Check `ls -l ~/.your-work/bin`.
- The linker cannot find `-lSystem` or a framework: `SDKROOT` points at the wrong directory. Check that `$SDKROOT/usr/lib/libSystem.tbd` exists.
- Permission denied on `cc-wrap.sh`: run the `chmod +x` from step 2.
