#!/usr/bin/env bash
# Only for a disposable CI runner. The host user's login/keyring is never used.
set -euo pipefail
[[ "${CI:-}" == true ]] || { echo 'Disposable CI runner required' >&2; exit 1; }
: "${RUNNER_TEMP:?}"
: "${GITHUB_WORKSPACE:?}"
cd "$GITHUB_WORKSPACE"
profile=$(mktemp -d "$RUNNER_TEMP/schoolhub-flatpak-keyring-XXXXXX")
trap 'rm -rf "$profile"' EXIT
mkdir -m 700 -p "$profile/data" "$profile/config" "$profile/cache"
report="$HOME/.var/app/io.github.t3ns4ki.SchoolHub/cache/ci-protected-key.json"
mkdir -p "$(dirname "$report")" dist
# Preserve Flatpak's disposable CI installation paths; only the keyring daemon
# receives the isolated XDG directories. Both share this fresh private D-Bus bus.
dbus-run-session -- bash -euo pipefail -c '
  printf "%s" "SchoolHub disposable sandbox keyring" | env XDG_DATA_HOME="$1/data" XDG_CONFIG_HOME="$1/config" XDG_CACHE_HOME="$1/cache" gnome-keyring-daemon --daemonize --unlock --components=secrets >/dev/null
  xvfb-run -a timeout 120 flatpak run --env=CI=true --env=GDK_BACKEND=x11 --env=LIBGL_ALWAYS_SOFTWARE=1 io.github.t3ns4ki.SchoolHub --self-test --glass --self-test-vault --self-test-report="$2"
' bash "$profile" "$report"
python3 - "$report" <<'PY'
import json, sys
from pathlib import Path
result = json.loads(Path(sys.argv[1]).read_text())
assert result['passed'] and result['credentialsVault'] == 'passed'
result['databasePath'] = '$DISPOSABLE_SANDBOX_TEMP/schoolhub.sqlite3'
Path('dist/linux-flatpak-keyring.json').write_text(json.dumps(result, indent=2) + '\n')
print('Flatpak isolated Secret Service, protected data key and encrypted workspace checks passed')
PY
