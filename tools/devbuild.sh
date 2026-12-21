#!/bin/bash
# Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
# SPDX-License-Identifier: Apache-2.0
#
# Builds the working tree as a second app, org.oniroproject.browser.dev, that
# installs beside the released browser and never touches its data. Works on a
# mirror under build/dev, so signing leaves build-profile.json5 alone.
#
#   tools/devbuild.sh [serial...]     build, then install on each device given
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
dev=$root/build/dev
mkdir -p "$dev"
rsync -a --delete --exclude .git --exclude build --exclude .hvigor --exclude oh_modules --exclude node_modules \
  --exclude signatures --exclude signing.json --exclude local.properties --exclude .test "$root/" "$dev/"
cd "$dev"
sed -i 's/"org.oniroproject.browser"/"org.oniroproject.browser.dev"/' AppScope/app.json5
sed -i 's/"value": "Oniro Browser"/"value": "Browser DEV"/' \
  AppScope/resources/base/element/string.json entry/src/main/resources/base/element/string.json

# Signing rewrites build-profile.json5, so its result is kept and merged back.
profile() {
  node -e '
    const fs = require("node:fs"), vm = require("node:vm");
    const read = (file) => vm.runInNewContext("(" + fs.readFileSync(file, "utf8") + "\n)");
    const profile = read("build-profile.json5");
    if (process.argv[1] === "save") {
      fs.writeFileSync("signing.json", JSON.stringify(profile.app.signingConfigs));
    } else {
      profile.app.signingConfigs = read("signing.json");
      fs.writeFileSync("build-profile.json5", JSON.stringify(profile, null, 2));
    }' "$1"
}
if [ ! -f signing.json ]; then
  oniro-app sign . >&2
  profile save
else
  profile load
fi

oniro-app build --json 2>/dev/null | node -e '
  const result = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
  for (const d of result.diagnostics.filter((d) => d.severity === "error")) console.log(`${d.file}:${d.line} ${d.message}`);
  console.log(result.ok ? "built" : "build failed");
  process.exitCode = result.ok ? 0 : 1;'
for serial in "$@"; do
  hdc -t "$serial" install -r entry/build/default/outputs/default/entry-default-signed.hap | tail -1
done
