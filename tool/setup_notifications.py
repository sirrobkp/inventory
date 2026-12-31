#!/usr/bin/env python3
"""Native setup needed by flutter_local_notifications on the generated android/ and ios/ folders. Safe to re-run."""
import os

def read(p):
    with open(p) as f:
        return f.read()

def write(p, s):
    with open(p, 'w') as f:
        f.write(s)

MANIFEST = 'android/app/src/main/AndroidManifest.xml'
RECEIVERS = """        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.QUICKBOOT_POWERON"/>
            </intent-filter>
        </receiver>
"""
s = read(MANIFEST)
if 'ScheduledNotificationReceiver' not in s:
    write(MANIFEST, s.replace('</application>', RECEIVERS + '    </application>', 1))

# Java 8+ time APIs on older Android ("core library desugaring")
kts = 'android/app/build.gradle.kts'
gradle = kts if os.path.isfile(kts) else 'android/app/build.gradle'
s = read(gradle)
if 'desugar_jdk_libs' not in s:
    if gradle == kts:
        s += '\nandroid {\n    compileOptions {\n        isCoreLibraryDesugaringEnabled = true\n    }\n}\n\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
    else:
        s += "\nandroid {\n    compileOptions {\n        coreLibraryDesugaringEnabled true\n    }\n}\n\ndependencies {\n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'\n}\n"
    write(gradle, s)

# Release builds shrink code; without these rules scheduled notifications fail at run time
rules = 'android/app/proguard-rules.pro'
s = read(rules) if os.path.isfile(rules) else ''
if 'com.dexterous' not in s:
    write(rules, s + '\n-keepattributes Signature,*Annotation*\n-keep class com.dexterous.** { *; }\n'
          '-keep class com.google.gson.reflect.TypeToken { *; }\n-keep class * extends com.google.gson.reflect.TypeToken\n')

# iOS: show notifications while the app is open
delegate = 'ios/Runner/AppDelegate.swift'
s = read(delegate)
if 'UNUserNotificationCenter' not in s:
    marker = 'return super.application('
    if marker not in s:
        raise SystemExit('AppDelegate.swift: could not find where to register the notification delegate')
    s = s.replace(marker, 'UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate\n    ' + marker, 1)
    write(delegate, 'import UserNotifications\n' + s)
print('Notification setup applied.')
