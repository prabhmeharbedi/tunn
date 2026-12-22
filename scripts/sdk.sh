# Source this file. Command Line Tools ships the macOS 27 SDK without the SwiftUI macro plugin,
# so prefer a macOS 26 SDK when full Xcode is not selected.
if [[ -z "${SDKROOT:-}" && "$(xcode-select -p 2>/dev/null)" == *CommandLineTools* ]]; then
    for candidate in /Library/Developer/CommandLineTools/SDKs/MacOSX26*.sdk; do
        if [[ -d "${candidate}" ]]; then export SDKROOT="${candidate}"; fi
    done
fi
