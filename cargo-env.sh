# Source this file in each shell before running cargo:
#   source ~/.your-work/cargo-env.sh
export PATH="$HOME/.your-work/bin:$HOME/.cargo/bin:$PATH"
export SDKROOT="$HOME/.your-work/sdk/MacOSX26.1.sdk"
export CARGO_TARGET_AARCH64_APPLE_DARWIN_LINKER="$HOME/.your-work/bin/cc-wrap.sh"
export CARGO_NET_GIT_FETCH_WITH_CLI=false
