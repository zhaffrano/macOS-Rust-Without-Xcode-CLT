# Build Rust on macOS without Xcode Command Line Tools

`/Library/Developer/CommandLineTools` does not exist on the machine, so `/usr/bin/cc` resolves to a stub. The stub prints an "install developer tools" message and exits with an error, and every `rustc` link step fails with it.

This workaround replaces the missing Xcode toolchain with rustup's bundled LLD and a macOS SDK you download from Apple. A small `cc` shim sits between `rustc` and the linker and translates `cc`-style flags into `ld64.lld` flags.

## How it works

`rustc` calls `cc` to link. Cargo reads `CARGO_TARGET_AARCH64_APPLE_DARWIN_LINKER` and calls `cc-wrap.sh` in its place. The shim rewrites the arguments for `ld64.lld` and points the linker at the standalone SDK, which supplies the system libraries and frameworks that CLT provides.

| Part | Path (under `~/.your-work/`) | Role |
|------|------------------------------|------|
| SDK | `sdk/MacOSX26.1.sdk` | About 2 GB extracted. Holds `usr/lib` and `System/Library/Frameworks`. |
| Linker | `bin/ld64.lld`, `bin/ld.lld` | Symlinks to the `rust-lld` binary that ships with the rustup toolchain. |
| Environment | `cargo-env.sh` | Exports the variables that connect cargo to the shim and the SDK. |
| Shim | `bin/cc-wrap.sh` | Parses rustc's `cc` invocation and re-emits it for LLD. |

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

This README uses SDK 26.1 in its examples. If you download a later version, replace `26.1` with your version number wherever it appears.

Extract the SDK without installing the package. Mount the `.dmg`, expand the `.pkg` inside it with `pkgutil --expand-full <pkg> <output-dir>`, and copy the `MacOSX*.sdk` directory from the output to `~/.your-work/sdk/`. If you have Xcode, copy the SDK from `/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/` instead.

The result must be a directory at `~/.your-work/sdk/MacOSX26.1.sdk`.

### 2. Link LLD and make the shim executable

```bash
mkdir -p ~/.your-work/bin

RUST_LLD=~/.rustup/toolchains/stable-aarch64-apple-darwin/lib/rustlib/aarch64-apple-darwin/bin/rust-lld
ln -s "$RUST_LLD" ~/.your-work/bin/ld64.lld
ln -s "$RUST_LLD" ~/.your-work/bin/ld.lld

chmod +x ~/.your-work/bin/cc-wrap.sh
```

Both scripts resolve paths from `$HOME`. If you choose a directory other than `~/.your-work`, update `cargo-env.sh` and `cc-wrap.sh` to match.

## Usage

Source the environment in each shell, then build as usual:

```bash
source ~/.your-work/cargo-env.sh
cargo check --all-targets
```

## cargo-env.sh

```bash
export PATH="$HOME/.your-work/bin:$HOME/.cargo/bin:$PATH"
export SDKROOT="$HOME/.your-work/sdk/MacOSX26.1.sdk"
export CARGO_TARGET_AARCH64_APPLE_DARWIN_LINKER="$HOME/.your-work/bin/cc-wrap.sh"
export CARGO_NET_GIT_FETCH_WITH_CLI=false
```

| Variable | Effect |
|----------|--------|
| `PATH` | Puts `~/.your-work/bin` and `~/.cargo/bin` ahead of the system paths. |
| `SDKROOT` | Locates the standalone SDK. |
| `CARGO_TARGET_AARCH64_APPLE_DARWIN_LINKER` | Tells cargo to link `aarch64-apple-darwin` targets with `cc-wrap.sh` instead of `cc`. This line makes the workaround function. |
| `CARGO_NET_GIT_FETCH_WITH_CLI` | Set to `false`, cargo fetches git dependencies with its built-in implementation instead of the `git` binary, which CLT also gates. |

## cc-wrap.sh

The shim scans the arguments rustc passes to `cc` and sorts each one:

| Argument | Handling |
|----------|----------|
| `-o` | Stored as the output path |
| `-arch` | Stored as the architecture |
| `-mmacosx-version-min=*` | Stored as the minimum macOS version |
| `-dynamiclib` | Selects dylib mode |
| `-bundle` | Selects bundle mode |
| `-framework` | Collected into the library list |
| `*.o`, `*.rlib`, `*.a`, `*.dylib`, `*.tbd` | Collected as link inputs |
| `-Wl,*`, `-nostdlib`, `-fPIC`, `-nodefaultlibs`, `-dead_strip` | Dropped |
| `-c`, `-S`, `-E`, `-emit-llvm` | Marks the call as a compile; the shim exits 0 |

Excerpt:

```bash
SDK="${SDKROOT:-$HOME/.your-work/sdk/MacOSX26.1.sdk}"
LLD="$HOME/.your-work/bin/ld64.lld"
# ... arg scan ...
#   -o → out, -arch → arch, -mmacosx-version-min=* → minver
#   -dynamiclib → dylib, -bundle → bundle
#   -framework → libs, -Wl,* / -nostdlib / -fPIC / -nodefaultlibs / -dead_strip → dropped
#   *.o|*.rlib|*.a|*.dylib|*.tbd → objs
#   -c|-S|-E|-emit-llvm → compiling=1
if [ $compiling -eq 1 ] || [ -z "$out" ]; then exit 0; fi
args=(-arch "$arch" -platform_version macos "$minver" "$minver" -o "$out"
      -L"$SDK/usr/lib" -F"$SDK/System/Library/Frameworks")
# dylib/bundle appended per mode
exec "$LLD" "${args[@]}" "${objs[@]}" "${libs[@]}" -lSystem
```

Two flags carry the SDK substitution. `-L"$SDK/usr/lib"` and `-F"$SDK/System/Library/Frameworks"` let the linker find libraries and frameworks in the standalone SDK. `-platform_version macos <minver> <minver>` sets the deployment target, the equivalent of `-mmacosx-version-min=11.0.0`.

## Caveats

**The shim links and does not compile.** It exits 0 on `-c`, `-S`, `-E` and `-emit-llvm` invocations and writes no output. A build script that compiles C through the shim receives a success code and gets no object file. Install the real CLT if a crate needs a C compiler.

**The setup stays on one machine.** Source archives you ship contain no SDK or linker paths. Each machine needs its own `~/.your-work/sdk` and `cargo-env.sh`, or the real CLT.

**The override covers one target.** The linker variable applies to `aarch64-apple-darwin` only.

## Result

With `cargo-env.sh` sourced, `cargo check --all-targets` on a project that depends on `objc2`, `zerocopy` and `libc` finished in about 31 seconds. The same command without it failed on all three crates.
