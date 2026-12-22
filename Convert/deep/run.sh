#!/bin/zsh
set -euo pipefail
here="${0:A:h}"
root="${here:h:h}"
bundle="${BUNDLE:-/Users/pepmoyanofont/Documents/vscode_projects/Hush/Convert/bundles/lfm3-lut8-step-app}"
bench="${BENCH:-${TMPDIR:-/tmp}/quietgpt-deep-bench}"
compiled="${COMPILED:-$bench/compiled}"
build="$bench/build"
home="$bench/home"
mkdir -p "$build/llama" "$compiled" "$home/Library/Application Support/Weights"
prefix="$(brew --prefix llama.cpp)"
print "module llama {\n  header \"$prefix/include/llama.h\"\n  link \"llama\"\n  export *\n}" > "$build/llama/module.modulemap"
core="$root/QuietGPT/Core"
sources=(
  "$core"/Reply/CoreML/{CoreMLArrays,CoreMLBundle,CoreMLDrafter,DraftTree,CoreMLMath,CoreMLSampler,CoreMLCore,CoreMLTextEngine}.swift
  "$core"/Reply/Llama/{LFMPrompt,LlamaVocab}.swift
  "$core"/Reply/{EngineMetrics,TextEngine,ReplyEngine,AppleTextEngine,FallbackTextEngine}.swift
  "$core"/Reply/Deep/*.swift
  "$core"/Tools/*.swift(N)
  "$core"/Markdown/{ChatChart,MarkdownBlocks}.swift
  "$root"/QuietGPT/App/SettingsKey.swift
  "$root"/Rewrite/TextLanguage.swift
  "$here"/stubs/App.swift
  "$here"/*.swift
)
sources=(${sources:#*/LivePhoneData.swift})
flags=(-O -swift-version 5 -enable-bare-slash-regex -default-isolation MainActor
  -enable-upcoming-feature DisableOutwardActorInference
  -enable-upcoming-feature GlobalActorIsolatedTypesUsability
  -enable-upcoming-feature InferIsolatedConformances
  -enable-upcoming-feature InferSendableFromCaptures
  -enable-upcoming-feature NonisolatedNonsendingByDefault)
if grep -qs "struct DeepWriter" "$core"/Reply/Deep/*.swift; then flags+=(-D DEEP); fi
if grep -qs "MCPConnector" "$core"/Reply/Deep/*.swift; then flags+=(-D DEEP_LIVE); fi
stamp="$(cat "${sources[@]}" "$here/stubs/UIKit.swift" "$0" | shasum | cut -c1-12)"
if [[ ! -x "$build/deep" || "$(cat "$build/stamp" 2>/dev/null)" != "$stamp" ]]; then
  xcrun swiftc -O -swift-version 5 -parse-as-library -emit-library -static -emit-module -module-name UIKit \
    "$here/stubs/UIKit.swift" -emit-module-path "$build/UIKit.swiftmodule" -o "$build/libUIKit.a"
  xcrun swiftc "${flags[@]}" -suppress-warnings -module-name DeepBench -I "$build" -I "$build/llama" -Xcc -I/opt/homebrew/include \
    -L "$build" -lUIKit -L "$prefix/lib" -Xlinker -rpath -Xlinker "$prefix/lib" "${sources[@]}" -o "$build/deep"
  print "$stamp" > "$build/stamp"
fi
manifest="$(shasum -a 256 "$bundle/manifest.json" | cut -c1-12)"
weights="$home/Library/Application Support/Weights"
name="$(basename "$bundle")"
ln -sfn "$bundle" "$weights/$name"
[[ "$name" == lfm3-lut8-step-app ]] || ln -sfn "$bundle" "$weights/lfm3-lut8-step-app"
ln -sfn "$compiled" "$weights/lfm3-lut8-step-app-compiled-$manifest"
CFFIXED_USER_HOME="$home" exec "$build/deep" "$@" -AppleLanguages '("en-US","es-ES","ca-ES")'
