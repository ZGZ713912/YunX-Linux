#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
root=$PWD
if [[ $(uname -s) != Linux || $(uname -m) != x86_64 ]]; then
    echo 'AppImage packaging requires Linux x86_64.' >&2
    exit 1
fi

java=${JAVA_HOME:+$JAVA_HOME/bin/}java
jdk_version=$("$java" -version 2>&1)
if [[ ! $jdk_version =~ version\ \"17[.\"] ]]; then
    echo 'Set JAVA_HOME (or PATH) to a full JDK 17 before packaging.' >&2
    exit 1
fi
if [[ -n ${JAVA_HOME:-} ]]; then
    gradle_java_home=$JAVA_HOME
else
    gradle_java_home=$(dirname -- "$(dirname -- "$(readlink -f -- "$(command -v java)")")")
fi
if [[ ! -x $gradle_java_home/bin/jpackage ]]; then
    echo 'JDK 17 must include jpackage.' >&2
    exit 1
fi

version=$(head -n 1 version.txt | tr -d '\r' | xargs)
[[ $version =~ ^[0-9]+(\.[0-9]+)*$ ]] || { echo 'Invalid version.txt' >&2; exit 1; }
mkdir -p build release
stage=$(mktemp -d "$root/build/appimage.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT

"$java" -classpath gradle/wrapper/gradle-wrapper.jar org.gradle.wrapper.GradleWrapperMain \
    --no-daemon :desktop:createDistributable "$@"

appdir=$stage/YunX-Desktop.AppDir
mkdir -p "$appdir/usr"
cp -a desktop/build/compose/binaries/main/app/YunX-Desktop/. "$appdir/usr/"
# jpackage 的 Linux 启动器在较新的 glibc 上可能崩溃；直接用同一 JDK 的 java 启动应用。
# Compose 的 jlink 镜像默认剥离原生命令，补回 java（libjli 与 JVM 已在镜像内）。
install -Dm755 "$gradle_java_home/bin/java" "$appdir/usr/lib/runtime/bin/java"
"$appdir/usr/lib/runtime/bin/java" -version
rm -- "$appdir/usr/bin/YunX-Desktop"
install -Dm755 linux/appimage/launcher "$appdir/usr/bin/YunX-Desktop"
install -m 755 linux/appimage/AppRun "$appdir/AppRun"
install -m 644 linux/appimage/yunx-desktop.desktop "$appdir/yunx-desktop.desktop"
install -m 644 desktop/src/main/resources/icon.png "$appdir/yunx-desktop.png"
ln -s yunx-desktop.png "$appdir/.DirIcon"
install -Dm644 LICENSE "$appdir/usr/share/licenses/yunx-desktop/LICENSE"

tool_version=1.9.1
tool_sha256=ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0
if [[ -n ${APPIMAGETOOL:-} ]]; then
    tool=$(realpath -- "$APPIMAGETOOL")
    ARCH=x86_64 VERSION="$version" "$tool" --no-appstream "$appdir" "$stage/YunX-Desktop.AppImage"
else
    tool="$stage/appimagetool-x86_64.AppImage"
    curl --fail --location --silent --show-error --retry 3 \
        "https://github.com/AppImage/appimagetool/releases/download/$tool_version/appimagetool-x86_64.AppImage" -o "$tool"
    printf '%s  %s\n' "$tool_sha256" "$tool" | sha256sum --check --status
    chmod +x "$tool"
    # CI 容器内不需要 FUSE。
    ARCH=x86_64 VERSION="$version" "$tool" --appimage-extract-and-run --no-appstream "$appdir" "$stage/YunX-Desktop.AppImage"
fi

name=YunX-Desktop-$version-x86_64.AppImage
mv -- "$stage/YunX-Desktop.AppImage" "release/$name"
(cd release && sha256sum -- "$name" > "$name.sha256")
printf 'AppImage: %s/release/%s\n' "$root" "$name"
