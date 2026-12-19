#!/bin/bash
# Standalone development APK. No Gradle, dependency download or global signing state.
set -euo pipefail
cd "$(dirname "$0")"
umask 077
sdk="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-${HOME:?}/Library/Android/sdk}}"
jar="$sdk/platforms/android-36/android.jar"
bt="$sdk/build-tools/36.0.0"
if [[ ! -r "$jar" || ! -x "$bt/aapt2" ]]; then
  echo "Requires an existing Android SDK platform 36 and build-tools 36.0.0." >&2
  exit 1
fi
case "${1:-}" in
  ""|--lint) source_dir=src/main; java_dir=src/main/java; pkg=ai/openpocket/standalone; apk=OpenPocket ;;
  --fixture) source_dir=tests/lab; java_dir=tests/lab/java; pkg=ai/openpocket/standalone/lab; apk=TestLab ;;
  *) echo "Usage: bash build.sh [--fixture | --lint]" >&2; exit 1 ;;
esac
[[ ! -L build && ! -L .test-signing && ! -L build/"$apk".apk ]] || exit 1
mkdir -p build .test-signing
work=$(mktemp -d build/compile.XXXXXXXX)
mkdir -p "$work"/{classes,gen,dex,res/drawable-nodpi}
if [[ "$apk" == OpenPocket ]]; then
  cp -R src/main/res/. "$work/res/"
  cp ../../frontend/public/openpocket-logo.png "$work/res/drawable-nodpi/pocket.png"
fi
extra=()
if [[ "$apk" == TestLab ]]; then
  extra=(src/main/java/ai/openpocket/standalone/{ModelClient,ModelConfig,CloudPlanner,Suggestion,Screen,Commands,Safety,Arithmetic,ApprovalGate}.java
         tests/lab/java/ai/openpocket/standalone/{CloudPlannerTest,ModelContractTest,TransportTest}.java)
fi
"$bt/aapt2" compile --dir "$work/res" -o "$work/res.zip"
"$bt/aapt2" link --manifest "$source_dir/AndroidManifest.xml" -I "$jar" -o "$work/base.apk" \
  --java "$work/gen" --auto-add-overlay "$work/res.zip"
javac --release 11 -encoding UTF-8 -classpath "$jar" -d "$work/classes" \
  "$java_dir/$pkg"/*.java "$work/gen/$pkg/R.java" ${extra[@]+"${extra[@]}"}
if [[ ${1:-} == --lint ]]; then
  # Use fresh classes and the production manifest (minSdk 30). Do not sign
  # or replace the APK when checking API compatibility.
  lint="$sdk/cmdline-tools/latest/bin/lint"
  [[ -x "$lint" ]] || { echo "Requires installed Android SDK command-line tools (lint)." >&2; exit 1; }
  exec "$lint" --offline --check NewApi,InlinedApi,DiscouragedPrivateApi,PrivateApi \
    --exitcode --sdk-home "$sdk" --compile-sdk-version 36 --java-language-level 11 \
    --classpath "$PWD/$work/classes" --sources "$PWD/$java_dir" "$source_dir"
fi
jar cf "$work/classes.jar" -C "$work/classes" .
"$bt/d8" --output "$work/dex" --lib "$jar" --min-api 30 "$work/classes.jar"
zip -q -j "$work/base.apk" "$work/dex/classes.dex"
"$bt/zipalign" -f 4 "$work/base.apk" "$work/aligned.apk"
ks=.test-signing/standalone.p12
[[ ! -L "$ks" ]] || exit 1
if [[ ! -e "$ks" ]]; then
  keytool -genkeypair -keystore "$ks" -alias local-debug -storepass android -keypass android \
    -keyalg RSA -keysize 2048 -validity 3650 -dname "CN=OpenPocket Local Test,O=OpenPocket"
fi
"$bt/apksigner" sign --ks "$ks" --ks-pass pass:android --ks-key-alias local-debug \
  --out "$work/signed.apk" "$work/aligned.apk"
"$bt/apksigner" verify --verbose --print-certs "$work/signed.apk"
mv "$work/signed.apk" "build/$apk.apk"
shasum -a 256 "build/$apk.apk"
