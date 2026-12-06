#!/bin/sh
# Compile and run the pure-logic part of the multi-state work on Linux (no Xcode needed).
# Needs a Swift 6 toolchain on PATH. MapPoint and Geo are shimmed (Shim.swift), CryptoKit is a
# pure-Swift SHA-256 stand-in; the app files are symlinked, not copied.
cd "$(dirname "$0")" && swift test
