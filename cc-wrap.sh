#!/bin/bash
# cc shim: translate gcc/cc-style args into ld64.lld invocations (macOS, no CLT)
SDK="${SDKROOT:-$HOME/.your-work/sdk/MacOSX26.1.sdk}"
LLD="$HOME/.your-work/bin/ld64.lld"
out=""; objs=(); libs=(); arch="arm64"; minver="11.0.0"; mode="exe"; compiling=0
while [ $# -gt 0 ]; do
  a="$1"; shift
  case "$a" in
    -o) out="$1"; shift ;;
    -arch) arch="$1"; shift ;;
    -mmacosx-version-min=*) minver="${a#*=}" ;;
    -dynamiclib) mode="dylib" ;;
    -bundle) mode="bundle" ;;
    -framework) libs+=(-framework "$1"); shift ;;
    -Wl,-install_name,*) ;; -Wl,-dead_strip) ;; -Wl,*) ;;
    -nodefaultlibs|-nostdlib|-fPIC|-fno-rtti|-dead_strip) ;;
    -lSystem|-lc|-lm|-lpthread) libs+=("$a") ;;
    -L*|-l*) libs+=("$a") ;;
    *.o|*.rlib|*.a|*.dylib|*.tbd) objs+=("$a") ;;
    -c|-S|-E|-emit-llvm) compiling=1 ;;
    -x) shift ;;
    -*) ;;
    *) ;;
  esac
done
if [ $compiling -eq 1 ] || [ -z "$out" ]; then exit 0; fi
args=(-arch "$arch" -platform_version macos "$minver" "$minver" -o "$out"
      -L"$SDK/usr/lib" -F"$SDK/System/Library/Frameworks")
case "$mode" in
  dylib) args+=(-dylib) ;;
  bundle) args+=(-bundle) ;;
esac
exec "$LLD" "${args[@]}" "${objs[@]}" "${libs[@]}" -lSystem
