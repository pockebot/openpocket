#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
classes=$(mktemp -d)
javac --release 11 -encoding UTF-8 -d "$classes" src/main/java/ai/openpocket/standalone/SkillBook.java tests/SkillTest.java
java -ea -cp "$classes" ai.openpocket.standalone.SkillTest
