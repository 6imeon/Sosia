#!/bin/zsh
# Copies the speech fixtures from Spark's tests into Tests/Fixtures/local/, which git ignores: some clips hold
# names, so they stay on this Mac. Copies only the audio, the features and reference.json, never anything else.
#   scripts/fetch-fixtures.sh           copy them
#   SOSIA_SPARK_FIXTURES=<folder>       take them from somewhere else
set -euo pipefail

here=${0:A:h}
source_dir=${SOSIA_SPARK_FIXTURES:-$HOME/Downloads/Spark/backend/tests/Spark.Speech.Tests/Fixtures}
target=$here/../Tests/Fixtures/local

if [[ ! -f $source_dir/reference.json ]]; then
  print -u2 "No fixtures at $source_dir. Set SOSIA_SPARK_FIXTURES to Spark's Fixtures folder."
  exit 1
fi

mkdir -p $target
count=0
for file in $source_dir/*.pcm(N) $source_dir/*.nemo(N) $source_dir/*.whisper(N) $source_dir/reference.json; do
  cp -p $file $target/
  count=$((count + 1))
done
print "Copied $count fixture files to Tests/Fixtures/local/."
