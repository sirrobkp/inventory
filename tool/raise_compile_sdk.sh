#!/usr/bin/env bash
# Some plugins are built against an old Android API level (e.g. file_picker: 34) while newer androidx libraries
# (flutter_plugin_android_lifecycle) require 36+, which fails ":plugin:checkReleaseAarMetadata".
# This appends a small block to the generated android/build.gradle(.kts) that raises every plugin module to 36.
set -euo pipefail
cd "$(dirname "$0")/.."
MARK="Kibo: raise plugin compileSdk"
if [ -f android/build.gradle.kts ]; then
  if ! grep -q "$MARK" android/build.gradle.kts; then
    cat >> android/build.gradle.kts <<'KT'

// Kibo: raise plugin compileSdk to 36 (see tool/raise_compile_sdk.sh)
subprojects {
    val kiboRaise = {
        if (name != "app") {
            val ext = extensions.findByName("android")
            if (ext != null) {
                try {
                    ext.javaClass.getMethod("setCompileSdk", Integer::class.javaObjectType).invoke(ext, 36)
                } catch (e: Exception) {
                    try {
                        ext.javaClass.getMethod("compileSdkVersion", Int::class.javaPrimitiveType).invoke(ext, 36)
                    } catch (e2: Exception) {
                    }
                }
            }
        }
    }
    if (state.executed) kiboRaise() else afterEvaluate { kiboRaise() }
}
KT
    echo "compileSdk override added to android/build.gradle.kts"
  fi
elif [ -f android/build.gradle ]; then
  if ! grep -q "$MARK" android/build.gradle; then
    cat >> android/build.gradle <<'GR'

// Kibo: raise plugin compileSdk to 36 (see tool/raise_compile_sdk.sh)
subprojects { sp ->
    def kiboRaise = {
        if (sp.name != 'app' && sp.extensions.findByName('android') != null) {
            sp.extensions.findByName('android').compileSdkVersion 36
        }
    }
    if (sp.state.executed) { kiboRaise() } else { sp.afterEvaluate { kiboRaise() } }
}
GR
    echo "compileSdk override added to android/build.gradle"
  fi
else
  echo "WARNING: android/build.gradle(.kts) not found - nothing patched"
fi
