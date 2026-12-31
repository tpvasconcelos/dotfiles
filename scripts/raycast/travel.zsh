#!/bin/zsh
# @raycast.schemaVersion 1
# @raycast.title Travel Mode
# @raycast.mode fullOutput
# @raycast.packageName Server
# @raycast.icon 🎒
# @raycast.description Let this Mac sleep with the lid closed, before it goes in a bag
exec "${0:A:h}/../server.py" travel </dev/null
