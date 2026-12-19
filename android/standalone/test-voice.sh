#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
classes=$(mktemp -d "${TMPDIR:-/tmp}/openpocket-voice.XXXXXXXX")
trap 'rm -f "$classes"/ai/openpocket/standalone/VoiceRequest{,Test}.class; rmdir "$classes"/ai/openpocket/standalone "$classes"/ai/openpocket "$classes"/ai "$classes"' EXIT
javac --release 11 -Xlint:all -Werror -encoding UTF-8 -d "$classes" \
    src/main/java/ai/openpocket/standalone/VoiceRequest.java tests/VoiceRequestTest.java
java -ea -cp "$classes" ai.openpocket.standalone.VoiceRequestTest
