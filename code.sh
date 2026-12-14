#!/bin/bash

set -e
shopt -s nullglob

FIRST_RUN="${XDG_CONFIG_HOME}/flatpak-vscode-first-run"

function msg() {
  echo "flatpak-vscode: $*" >&2
}

if [ ! -f ${FIRST_RUN} ]; then
  WARNING_FILE="/app/share/vscode/flatpak-warning.txt"
  touch ${FIRST_RUN}
fi

# Discord Rich Presence: expose Discord's IPC sockets at the path extensions expect.
for i in {0..9}; do
  test -S "$XDG_RUNTIME_DIR/discord-ipc-$i" ||
    ln -sf "app/com.discordapp.Discord/discord-ipc-$i" "$XDG_RUNTIME_DIR/discord-ipc-$i"
done

PYTHON_SITEDIR=$(python3 <<EOFPYTHON
import os
import site
print(os.path.relpath(site.getusersitepackages(), site.getuserbase()))
EOFPYTHON
)

for tool_dir in /app/tools/*; do
  tool_bindir=$tool_dir/bin
  if [ -d "$tool_bindir" ]; then
    msg "Adding $tool_bindir to PATH"
    export PATH=$PATH:$tool_bindir
  fi
  tool_pythondir=$tool_dir/$PYTHON_SITEDIR
  if [ -d "$tool_pythondir" ]; then
    msg "Adding $tool_pythondir to PYTHONPATH"
    if [ -z "$PYTHONPATH" ]; then
      export PYTHONPATH=$tool_pythondir
    else
      export PYTHONPATH=$PYTHONPATH:$tool_pythondir
    fi
  fi
done

# Persist with: flatpak override --user --env=VSCODE_FLATPAK_ENABLE_SDK_EXT=golang,dotnet8 com.visualstudio.code
SDK_EXT="${VSCODE_FLATPAK_ENABLE_SDK_EXT-$FLATPAK_ENABLE_SDK_EXT}"
if [ "$SDK_EXT" = "*" ]; then
  SDK=()
  for d in /usr/lib/sdk/*; do
    SDK+=("${d##*/}")
  done
else
  IFS=',' read -ra SDK <<< "$SDK_EXT"
fi

RUNTIME_BRANCH=""
if [[ -r /app/manifest.json ]]; then
  RUNTIME_BRANCH=$(sed -n 's/.*"runtime-version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' /app/manifest.json | head -n 1)
fi

for i in "${SDK[@]}"; do
  if [[ -d /usr/lib/sdk/$i ]]; then
    msg "Enabling SDK extension \"$i\""
    if [[ -f /usr/lib/sdk/$i/enable.sh ]]; then
      . /usr/lib/sdk/$i/enable.sh
    else
      export PATH=$PATH:/usr/lib/sdk/$i/bin
    fi
  else
    if [[ -n "$RUNTIME_BRANCH" ]]; then
      msg "Requested SDK extension \"$i\" is not installed for runtime branch \"$RUNTIME_BRANCH\""
      msg "Install it for that branch with: flatpak install --user flathub org.freedesktop.Sdk.Extension.$i//$RUNTIME_BRANCH"
    else
      msg "Requested SDK extension \"$i\" is not installed"
    fi
    if command -v flatpak-spawn >/dev/null 2>&1; then
      INSTALLED_BRANCHES=$(flatpak-spawn --host flatpak list --runtime --columns=ref,branch 2>/dev/null |
        awk -F '\t' -v ext="org.freedesktop.Sdk.Extension.$i/" 'index($1, ext) == 1 || index($1, "runtime/" ext) == 1 { print $2 }' |
        sort -u | paste -sd, -)
      if [[ -n "$INSTALLED_BRANCHES" ]]; then
        msg "It is installed on branch(es) $INSTALLED_BRANCHES, which do not match the app's runtime"
      fi
    fi
  fi
done

if [ ! -e /etc/shells ] && [ -e /var/run/host/etc/shells ]; then
  ln -s /var/run/host/etc/shells /etc/shells
fi

# Temporary workaround for issue #683, until Electron 44+ lands upstream:
# https://github.com/microsoft/vscode/issues/338363
# Enable with: flatpak override --user --env=VSCODE_WAYLAND_DISABLE_FRACTIONAL_SCALE=1 com.visualstudio.code
EXTRA_ARGS=()
if [[ "${VSCODE_WAYLAND_DISABLE_FRACTIONAL_SCALE:-}" == "1" ]]; then
  msg "Disabling WaylandFractionalScaleV1"
  EXTRA_ARGS+=("--disable-features=WaylandFractionalScaleV1")
fi

exec env ELECTRON_RUN_AS_NODE=1 PATH="${PATH}:${XDG_DATA_HOME}/node_modules/bin" \
  /app/bin/zypak-wrapper.sh /app/extra/vscode/code /app/extra/vscode/resources/app/out/cli.js \
  --extensions-dir="${XDG_DATA_HOME}/vscode/extensions" \
  "${EXTRA_ARGS[@]}" "$@" "${WARNING_FILE}"
