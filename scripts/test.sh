#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/checks
swiftc -O -parse-as-library Sources/Soundz/Models.swift Sources/Soundz/AmbientEngine.swift Sources/Soundz/YTDLP.swift Sources/Soundz/PlaybackQueue.swift Sources/Soundz/MusicPlayer.swift Tests/SoundzChecks.swift -o .build/checks/SoundzChecks
.build/checks/SoundzChecks
