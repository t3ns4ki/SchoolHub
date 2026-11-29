#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
classes=$(mktemp -d)
trap 'rm -rf "$classes"' EXIT
javac -d "$classes" android/app/src/main/java/io/github/t3ns4ki/schoolhub/DocumentJobs.java test/security/native/DocumentJobsChecks.java
java -cp "$classes" io.github.t3ns4ki.schoolhub.DocumentJobsChecks
