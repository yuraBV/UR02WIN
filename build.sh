#!/usr/bin/env bash
# Linux-аналог build.cmd: сборка UR02WIN-Setup через Wine+Inno на code-server.
# Перед сборкой положить AutoHotkey_2.0.31_setup.exe в installer/redist/
# Результат: installer/output/UR02WIn-Setup-R1.0.exe
set -e
source /config/tools-env.sh
cd "$(dirname "$0")"
exec iscc "$(pwd)/installer/UR02.iss"
