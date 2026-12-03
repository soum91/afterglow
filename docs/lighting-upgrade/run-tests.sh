#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
swiftc Sources/LightingCore.swift Sources/LightingEditorState.swift Sources/TuyaSceneCodec.swift Sources/HomeKitLightCommandAdapter.swift Tests/main.swift -o /tmp/keystone-lighting-tests
/tmp/keystone-lighting-tests
