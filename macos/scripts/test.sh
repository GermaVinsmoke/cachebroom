#!/bin/zsh
# Runs the tests. Without full Xcode selected, Swift needs to be told where Testing.framework is.
set -euo pipefail
cd "${0:A:h}/.."

flags=()
developer="$(xcode-select -p)"
if [[ "$developer" == */CommandLineTools ]]; then
  frameworks="$developer/Library/Developer/Frameworks"
  libraries="$developer/Library/Developer/usr/lib"
  flags=(
    -Xswiftc -F -Xswiftc "$frameworks"
    -Xlinker -F -Xlinker "$frameworks"
    -Xlinker -rpath -Xlinker "$frameworks"
    -Xlinker -rpath -Xlinker "$libraries"
  )
fi
swift test "${flags[@]}" "$@"
