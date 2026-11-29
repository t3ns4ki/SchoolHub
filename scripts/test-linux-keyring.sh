#!/usr/bin/env bash
# Uses an isolated D-Bus session and disposable XDG directories, never a user's keyring.
set -euo pipefail
[[ "${CI:-}" == true ]] || { echo 'Disposable CI runner required' >&2; exit 1; }
: "${RUNNER_TEMP:?}"
: "${GITHUB_WORKSPACE:?}"
cd "$GITHUB_WORKSPACE"
profile=$(mktemp -d "$RUNNER_TEMP/schoolhub-keyring-XXXXXX")
trap 'rm -rf "$profile"' EXIT
export XDG_DATA_HOME="$profile/data" XDG_CONFIG_HOME="$profile/config" XDG_CACHE_HOME="$profile/cache"
mkdir -m 700 -p "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME"
mkdir -p dist
binary="$GITHUB_WORKSPACE/build/linux/x64/release/bundle/schoolhub"
report="$GITHUB_WORKSPACE/dist/linux-keyring.json"
dbus-run-session -- bash -euo pipefail -c '
  printf "%s" "SchoolHub disposable synthetic keyring" | gnome-keyring-daemon --daemonize --unlock --components=secrets >/dev/null
  GDK_BACKEND=x11 xvfb-run -a timeout 120 "$1" --self-test --glass --self-test-vault --self-test-report="$2"
' bash "$binary" "$report"
python3 - "$report" <<'PY'
import json,sys
from pathlib import Path
p=Path(sys.argv[1]);data=json.loads(p.read_text())
assert data['passed'] and data['credentialsVault']=='passed'
data['databasePath']='$DISPOSABLE_TEMP/schoolhub.sqlite3'
p.write_text(json.dumps(data,indent=2)+'\n')
print('Linux isolated libsecret save/read/delete passed')
PY
