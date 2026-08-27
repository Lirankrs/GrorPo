#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd "$(dirname "$0")/.." && pwd)"
version="${1:-1.1.0}"
derived_data="${project_root}/work/ReleaseDerivedData"
artifacts_dir="${project_root}/artifacts"
app_path="${derived_data}/Build/Products/Release/GrorPo.app"
archive_path="${artifacts_dir}/GrorPo-${version}-macOS.zip"

mkdir -p "${artifacts_dir}"

xcodebuild \
  -project "${project_root}/GrorPo.xcodeproj" \
  -scheme GrorPo \
  -configuration Release \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath "${derived_data}" \
  build

codesign --force --deep --sign - "${app_path}"
rm -f "${archive_path}"
ditto -c -k --sequesterRsrc --keepParent "${app_path}" "${archive_path}"

echo "Created ${archive_path}"
echo "This build is ad-hoc signed and is not notarized."
