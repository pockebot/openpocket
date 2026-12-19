#!/bin/bash
# Host-only regression: injected memory transports, no Android SDK or network.
set -euo pipefail
cd "$(dirname "$0")"
types=src/main/java/ai/openpocket/standalone
classes=$(mktemp -d)
javac --release 11 -encoding UTF-8 -d "$classes" \
  "$types"/{Commands,Safety,Arithmetic,GoalPlan,GoalModelBinding,Screen,AutoCheck,QuantityGoal,AutomaticRequest,ModelConfig,CloudPlanner}.java \
  tests/lab/java/ai/openpocket/standalone/CloudPlannerTest.java tests/GoalModelBindingTest.java
java -ea -cp "$classes" ai.openpocket.standalone.CloudPlannerTest
echo 'CloudPlanner offline transport contracts passed'
java -ea -cp "$classes" ai.openpocket.standalone.GoalModelBindingTest
