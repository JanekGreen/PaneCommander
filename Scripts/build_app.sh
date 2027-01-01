#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
APP_NAME="PaneCommander"
APP_BUNDLE="${REPO_ROOT}/dist/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
ICON_PATH="${REPO_ROOT}/Sources/PaneCommander/Resources/AppIcon.icns"
BIN_SRC_DIR="${REPO_ROOT}/Sources/PaneCommander/Resources/bin"

echo "==> Packaging ${APP_NAME}.app (Apple Silicon arm64)"

if [[ ! -f "${ICON_PATH}" ]]; then
    echo "==> AppIcon.icns missing, generating via Scripts/generate_icon.swift..."
    swift "${SCRIPT_DIR}/generate_icon.swift" --output "${ICON_PATH}"
fi

cd "${REPO_ROOT}"

BUILD_CMD=(swift build -c release --arch arm64)
if [[ -n "${SWIFTPM_EXTRA_FLAGS:-}" ]]; then
    # shellcheck disable=SC2206
    EXTRA_ARR=(${SWIFTPM_EXTRA_FLAGS})
    BUILD_CMD+=("${EXTRA_ARR[@]}")
fi

echo "==> Building release binary: ${BUILD_CMD[*]}"
"${BUILD_CMD[@]}"

EXECUTABLE_SRC=""
RELEASE_DIR=""
for candidate in \
    "${REPO_ROOT}/.build/arm64-apple-macosx/release/${APP_NAME}" \
    "${REPO_ROOT}/.build/release/${APP_NAME}"; do
    if [[ -f "${candidate}" ]]; then
        EXECUTABLE_SRC="${candidate}"
        RELEASE_DIR="$(dirname "${candidate}")"
        break
    fi
done

if [[ -z "${EXECUTABLE_SRC}" ]]; then
    echo "ERROR: Could not locate release executable for ${APP_NAME}." >&2
    exit 1
fi

echo "==> Assembling bundle at ${APP_BUNDLE}"
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}/bin"

cp "${EXECUTABLE_SRC}" "${MACOS_DIR}/${APP_NAME}"
chmod 755 "${MACOS_DIR}/${APP_NAME}"

printf "APPL????" > "${CONTENTS_DIR}/PkgInfo"

cat > "${CONTENTS_DIR}/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>en</string>
        <string>pl</string>
    </array>
    <key>CFBundleDisplayName</key>
    <string>PaneCommander</string>
    <key>CFBundleExecutable</key>
    <string>PaneCommander</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.janekgreen.PaneCommander</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>PaneCommander</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST

cp "${ICON_PATH}" "${RESOURCES_DIR}/AppIcon.icns"

LOC_SRC_DIR="${REPO_ROOT}/Sources/PaneCommander/Resources/Localization"
if [[ -d "${LOC_SRC_DIR}" ]]; then
    for lproj in "${LOC_SRC_DIR}"/*.lproj; do
        if [[ -d "${lproj}" ]]; then
            cp -R "${lproj}" "${RESOURCES_DIR}/"
        fi
    done
fi

if [[ -d "${BIN_SRC_DIR}" ]]; then
    cp "${BIN_SRC_DIR}/unar" "${RESOURCES_DIR}/bin/unar"
    cp "${BIN_SRC_DIR}/lsar" "${RESOURCES_DIR}/bin/lsar"
    chmod 755 "${RESOURCES_DIR}/bin/unar" "${RESOURCES_DIR}/bin/lsar"
    if [[ -f "${BIN_SRC_DIR}/UNAR-LICENSE.txt" ]]; then
        cp "${BIN_SRC_DIR}/UNAR-LICENSE.txt" "${RESOURCES_DIR}/bin/UNAR-LICENSE.txt"
    fi
fi

RESOURCE_BUNDLE="${RELEASE_DIR}/PaneCommander_PaneCommander.bundle"
if [[ -d "${RESOURCE_BUNDLE}" ]]; then
    cp -R "${RESOURCE_BUNDLE}" "${RESOURCES_DIR}/PaneCommander_PaneCommander.bundle"
fi

SIGN_IDENTITY="${CODESIGN_IDENTITY:-}"
if [[ -z "${SIGN_IDENTITY}" ]]; then
    if /usr/bin/security find-identity -v -p codesigning 2>/dev/null | grep -Fq '"PaneCommander Local"'; then
        SIGN_IDENTITY="PaneCommander Local"
    else
        SIGN_IDENTITY="-"
    fi
fi

echo "==> Code signing bundle (identity: ${SIGN_IDENTITY})"
if [[ -f "${RESOURCES_DIR}/bin/unar" ]]; then
    /usr/bin/codesign --force --sign "${SIGN_IDENTITY}" "${RESOURCES_DIR}/bin/unar"
fi
if [[ -f "${RESOURCES_DIR}/bin/lsar" ]]; then
    /usr/bin/codesign --force --sign "${SIGN_IDENTITY}" "${RESOURCES_DIR}/bin/lsar"
fi
/usr/bin/codesign --force --sign "${SIGN_IDENTITY}" "${APP_BUNDLE}"

echo "==> Validating bundle"
/usr/bin/plutil -lint "${CONTENTS_DIR}/Info.plist"
/usr/bin/file "${MACOS_DIR}/${APP_NAME}"
/usr/bin/codesign --verify --deep --strict "${APP_BUNDLE}"

echo ""
echo "Built: ${APP_BUNDLE}"
echo "To install into Applications:"
echo "  rm -rf /Applications/${APP_NAME}.app && cp -R \"${APP_BUNDLE}\" /Applications/"
