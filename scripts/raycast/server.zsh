#!/bin/zsh
# @raycast.schemaVersion 1
# @raycast.title Server Mode
# @raycast.mode fullOutput
# @raycast.packageName Server
# @raycast.icon 🏠
# @raycast.description Keep this Mac awake again, with the lid closed too
exec "${0:A:h}/../server.py" apply </dev/null
