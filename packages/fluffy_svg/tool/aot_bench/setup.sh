#!/bin/bash
# Makes and builds the Linux benchmark app that run.sh drives (profile and
# release) in $AOT_BENCH_APP (default ~/.cache/brownfox_svg_aot): one Flutter
# app that times fluffy_svg, flutter_svg and jovial_svg on this package's
# corpus, one renderer per process. Needs Flutter with Linux desktop support.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/../../../.." && pwd)"
app="${AOT_BENCH_APP:-$HOME/.cache/brownfox_svg_aot}"
corpus="$here/../corpus"
mkdir -p "$app"
if [ ! -d "$app/linux" ]; then
  (cd "$app" && flutter create --platforms=linux --project-name aotbench --org dev.aotbench .)
fi
cat > "$app/pubspec.yaml" <<YAML
name: aotbench
publish_to: none
environment:
  sdk: ^3.10.0
dependencies:
  flutter:
    sdk: flutter
  fluffy_svg:
    path: $repo/packages/fluffy_svg
  flutter_svg: 2.3.2
  jovial_svg: 1.1.31
dependency_overrides:
  fluffy_core:
    path: $repo/packages/fluffy_core
  fluffy_css:
    path: $repo/packages/fluffy_css
  fluffy_html:
    path: $repo/packages/fluffy_html
flutter:
  assets:
    - assets/icons/
    - assets/badges/
    - assets/illustrations/
YAML
mkdir -p "$app/assets/icons" "$app/assets/badges" "$app/assets/illustrations"
find "$corpus/lumide_icons" -name '*.svg' | while read -r file; do
  cp "$file" "$app/assets/icons/$(basename "$file")"
done
cp "$corpus"/badges/*.svg "$app/assets/badges/"
cp "$corpus"/illustrations/*.svg "$app/assets/illustrations/"
cp "$here/main.dart" "$app/lib/main.dart"
# The window is the 600 by 600 the frame scenes are drawn in.
sed -i 's/gtk_window_set_default_size(window, [0-9]*, [0-9]*)/gtk_window_set_default_size(window, 600, 600)/' \
  "$app/linux/runner/my_application.cc"
cd "$app"
flutter pub get
for mode in profile release; do
  "$repo/tool/mem_cap.sh" --cap 10G flutter build linux --$mode
done
