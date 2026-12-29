#!/bin/zsh
# Makes TinySpeech.xcframework. Only needed after a change in this folder; the finished one is part of the repository.
# Needs Rust: rustup target add aarch64-apple-darwin x86_64-apple-darwin aarch64-apple-ios aarch64-apple-ios-sim
set -e
cd "${0:A:h}"
export MACOSX_DEPLOYMENT_TARGET=14.0 IPHONEOS_DEPLOYMENT_TARGET=17.0
# no paths of this Mac in the result
export RUSTFLAGS="--remap-path-prefix=$HOME=~ --remap-path-prefix=$PWD=."
cargo test --release --locked --lib
cargo build --release --locked --lib --target aarch64-apple-darwin --target x86_64-apple-darwin --target aarch64-apple-ios --target aarch64-apple-ios-sim
O=target/xc; rm -rf $O; mkdir -p $O/mac $O/ios $O/sim
lipo -create target/{aarch64,x86_64}-apple-darwin/release/libtinyspeech.a -output $O/mac/libtinyspeech.a
cp target/aarch64-apple-ios/release/libtinyspeech.a $O/ios; cp target/aarch64-apple-ios-sim/release/libtinyspeech.a $O/sim
for f in $O/*/libtinyspeech.a; do strip -S -x $f 2>/dev/null; done
pack() { local out=$1; shift; rm -rf $out; xcodebuild -create-xcframework $(for p in $@; do echo -library $O/$p/libtinyspeech.a -headers include; done) -output $out; }
pack TinySpeech.xcframework mac
pack target/mobile/TinySpeech.xcframework mac ios sim  # for SayPill for iPhone and iPad
