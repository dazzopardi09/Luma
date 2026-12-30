# Sourced from the project root by the command-line and Xcode builds.
export DEVELOPER_DIR="${DEVELOPER_DIR:-$(/usr/bin/xcode-select -p)}"
if ! xcrun --sdk appletvos --show-sdk-path >/dev/null 2>&1; then
    echo "error: Install the tvOS platform in Xcode Settings > Components, then try again." >&2
    exit 1
fi
for directory in .build Vendor .build/tests; do
    if [[ -L "$directory" ]]; then echo "error: Move the $directory symlink aside."; exit 1; fi
done
mkdir -p .build/{tmp,clang,swift,tests}
export TMPDIR="$PWD/.build/tmp/" CLANG_MODULE_CACHE_PATH="$PWD/.build/clang" SWIFT_MODULECACHE_PATH="$PWD/.build/swift"
export PYTHONDONTWRITEBYTECODE=1
