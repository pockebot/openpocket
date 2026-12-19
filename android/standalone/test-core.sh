#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
types=src/main/java/ai/openpocket/standalone
classes=$(mktemp -d)
javac --release 11 -encoding UTF-8 -d "$classes" "$types"/{Commands,Safety,Arithmetic,Screen,Handoff,ModelConfig,Suggestion,WorkspacePlan,ApprovalGate}.java tests/CoreTest.java
java -ea -cp "$classes" ai.openpocket.standalone.CoreTest
