#!/bin/zsh
# Runs the tests with only the Command Line Tools installed. LIVE=1 also checks Cardmarket's real file.
cd "${0:A:h}/.."
tools/fetch-assets.sh
D=$(xcode-select -p)/Library/Developer
[[ -d $D/Frameworks/Testing.framework ]] || exec swift test "$@"
exec swift test --disable-xctest -Xswiftc -F -Xswiftc $D/Frameworks -Xlinker -F -Xlinker $D/Frameworks \
  -Xlinker -rpath -Xlinker $D/Frameworks -Xlinker -rpath -Xlinker $D/usr/lib "$@"
