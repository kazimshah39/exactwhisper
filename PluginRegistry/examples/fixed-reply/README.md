# Catalog Fixed Reply

This source-only example ignores audio and returns a fixed sentence. It is not a published plugin.

From the repo root, build on Apple Silicon:

    mkdir -p build/plugin-release
    xcrun swiftc -O -target arm64-apple-macos26.0 PluginRegistry/examples/fixed-reply/main.swift -o build/plugin-release/fixed-reply

The executable does not read credentials, start helpers, or use the network. See the [registry guide](../../README.md) for signing and packaging.
