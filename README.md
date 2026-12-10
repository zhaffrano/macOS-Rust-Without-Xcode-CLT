# Build Rust on macOS "without" Xcode Command Line Tools

Build Rust on Apple Silicon without installing the Xcode Command Line Tools (CLT). No installer and no system prompt.

`/Library/Developer/CommandLineTools` does not exist on the machine, so `/usr/bin/cc` resolves to a stub. The stub prints an "install developer tools" message and exits with an error, and every `rustc` link step fails with it.

This repo replaces the missing toolchain with rustup's bundled LLD and a macOS SDK you download from Apple. A small `cc` shim sits between `rustc` and the linker and translates `cc`-style flags into `ld64.lld` flags.

## Why use this

CLT is the standard way to get a C linker on macOS. It runs through the system installer, which shows a prompt, downloads the package, and writes to `/Library/Developer/CommandLineTools`. On a Mac short on storage, macOS can decline that install, and the Rust build stays broken.

This setup uses no system installer. You download the SDK from Apple, copy a few files into your home directory, and build. macOS raises no prompt, and no step needs `sudo`. The final footprint is the SDK at about 2 GB.

If the CLT install works on your machine, run `xcode-select --install` and skip this repo.

## How it works

`rustc` calls `cc` to link. Cargo reads `CARGO_TARGET_AARCH64_APPLE_DARWIN_LINKER` and calls `cc-wrap.sh` in its place. The shim rewrites the arguments for `ld64.lld` and points the linker at the standalone SDK, which supplies the system libraries and frameworks that CLT provides.

| Part | Where it lives | Role |
|------|----------------|------|
| SDK | `~/.your-work/sdk/MacOSX26.1.sdk` | About 2 GB extracted. Holds `usr/lib` and `System/Library/Frameworks`. You download it from Apple. |
| Linker | `~/.your-work/bin/ld64.lld`, `ld.lld` | Symlinks to the `rust-lld` binary that ships with the rustup toolchain. |
| Environment | `scripts/cargo-env.sh` | Exports the variables that connect cargo to the shim and the SDK. |
| Shim | `scripts/cc-wrap.sh` | Parses rustc's `cc` invocation and re-emits it for LLD. |

After setup, your machine has this layout:

```
~/.your-work/
├── cargo-env.sh
├── bin/
│   ├── cc-wrap.sh
│   ├── ld64.lld -> ~/.rustup/toolchains/stable-aarch64-apple-darwin/lib/rustlib/aarch64-apple-darwin/bin/rust-lld
│   └── ld.lld   -> (same binary)
└── sdk/
    └── MacOSX26.1.sdk/
```

## Requirements

- An Apple Silicon Mac with no Command Line Tools installed
- rustup with the `stable-aarch64-apple-darwin` toolchain
- An Apple ID (a free account works) to download the SDK

## Setup

### 1. Get the SDK

Apple ships the macOS SDK inside the Command Line Tools for Xcode package and inside Xcode. Sign in at the [Apple Developer More Downloads page](https://developer.apple.com/download/all/), search for "Command Line Tools", and download the latest version.

This repo uses SDK 26.1 in its examples. If you download a later version, replace `26.1` with your version number in `cargo-env.sh` and `cc-wrap.sh`.

Extract the SDK without installing the package. Mount the `.dmg`, expand the `.pkg` inside it with `pkgutil --expand-full <pkg> <output-dir>`, and copy the `MacOSX*.sdk` directory from the output to `~/.your-work/sdk/`. If you have Xcode, copy the SDK from `/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/` instead.

The result must be a directory at `~/.your-work/sdk/MacOSX26.1.sdk`.

Setup uses more storage at its peak than it keeps. The download, the expanded package and the SDK exist at the same time until you delete the `.dmg` and the expanded output. Check free space with `df -h ~` first, and delete both once the SDK sits in `~/.your-work/sdk/`.

### 2. Install the scripts and link LLD

Run these from the repo root:

```bash
mkdir -p ~/.your-work/bin ~/.your-work/sdk

cp scripts/cargo-env.sh ~/.your-work/cargo-env.sh
cp scripts/cc-wrap.sh ~/.your-work/bin/cc-wrap.sh
chmod +x ~/.your-work/bin/cc-wrap.sh

RUST_LLD=~/.rustup/toolchains/stable-aarch64-apple-darwin/lib/rustlib/aarch64-apple-darwin/bin/rust-lld
ln -s "$RUST_LLD" ~/.your-work/bin/ld64.lld
ln -s "$RUST_LLD" ~/.your-work/bin/ld.lld
```

Both scripts resolve paths from `$HOME`. If you choose a directory other than `~/.your-work`, update `cargo-env.sh` and `cc-wrap.sh` to match.

## Usage

Source the environment in each shell, then build as usual:

```bash
source ~/.your-work/cargo-env.sh
cargo check --all-targets
```

## Use with Claude Code

`SKILL.md` makes this repo a Claude Code skill. Clone it into your personal skills folder and Claude loads it when a Rust build fails at the link step on a Mac without CLT:

```bash
git clone <this-repo-url> ~/.claude/skills/rust-macos-no-clt
```

You can also run it directly with `/rust-macos-no-clt`. Claude cannot download the SDK for you, because Apple requires a sign-in, so it will ask you to place the SDK first.

## Environment variables

`scripts/cargo-env.sh` sets four variables:

| Variable | Effect |
|----------|--------|
| `PATH` | Puts `~/.your-work/bin` and `~/.cargo/bin` ahead of the system paths. |
| `SDKROOT` | Locates the standalone SDK. |
| `CARGO_TARGET_AARCH64_APPLE_DARWIN_LINKER` | Tells cargo to link `aarch64-apple-darwin` targets with `cc-wrap.sh` instead of `cc`. This line makes the workaround function. |
| `CARGO_NET_GIT_FETCH_WITH_CLI` | Set to `false`, cargo fetches git dependencies with its built-in implementation instead of the `git` binary, which CLT also gates. |

## How the shim handles arguments

`scripts/cc-wrap.sh` scans the arguments rustc passes to `cc` and sorts each one:

| Argument | Handling |
|----------|----------|
| `-o` | Stored as the output path |
| `-arch` | Stored as the architecture (default `arm64`) |
| `-mmacosx-version-min=*` | Stored as the minimum macOS version (default `11.0.0`) |
| `-dynamiclib` | Adds `-dylib` to the linker call |
| `-bundle` | Adds `-bundle` to the linker call |
| `-framework NAME` | Passed to the linker |
| `-L*`, `-l*` | Passed to the linker |
| `*.o`, `*.rlib`, `*.a`, `*.dylib`, `*.tbd` | Passed to the linker as inputs |
| `-Wl,*`, `-nodefaultlibs`, `-nostdlib`, `-fPIC`, `-fno-rtti`, `-dead_strip` | Dropped |
| `-x LANG` | Dropped together with its argument |
| `-c`, `-S`, `-E`, `-emit-llvm` | Marks the call as a compile; the shim exits 0 |
| Any other flag | Ignored |

The final call is:

```
ld64.lld -arch <arch> -platform_version macos <minver> <minver> -o <out> \
  -L$SDK/usr/lib -F$SDK/System/Library/Frameworks \
  [-dylib | -bundle] <inputs> <libs> -lSystem
```

`-L$SDK/usr/lib` and `-F$SDK/System/Library/Frameworks` let the linker find libraries and frameworks in the standalone SDK. `-platform_version macos <minver> <minver>` sets the deployment target, the equivalent of `-mmacosx-version-min=11.0.0`.

## Caveats

**The shim links and does not compile.** It exits 0 on `-c`, `-S`, `-E` and `-emit-llvm` invocations, and when no `-o` is present, and it writes no output. A build script that compiles C through the shim receives a success code and gets no object file. Install the real CLT if a crate needs a C compiler.

**The setup stays on one machine.** Source archives you ship contain no SDK or linker paths. Each machine needs its own `~/.your-work/sdk` and `cargo-env.sh`, or the real CLT.

**The override covers one target.** The linker variable applies to `aarch64-apple-darwin` only.

## Result

With `cargo-env.sh` sourced, `cargo check --all-targets` on a project that depends on `objc2`, `zerocopy` and `libc` finished in about 31 seconds. The same command without it failed on all three crates.
