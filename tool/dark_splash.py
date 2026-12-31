#!/usr/bin/env python3
"""Replaces Flutter's default white launch screen with the app background colour (#0B1411)."""
import glob, os, re

COLOR = '#0B1411'
RES = 'android/app/src/main/res'

def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w') as f:
        f.write(text)

if os.path.isdir(RES):
    write(f'{RES}/values/launch_colors.xml', f'<?xml version="1.0" encoding="utf-8"?>\n<resources>\n    <color name="launch_bg">{COLOR}</color>\n</resources>\n')
    layer = ('<?xml version="1.0" encoding="utf-8"?>\n<layer-list xmlns:android="http://schemas.android.com/apk/res/android">\n'
             '    <item android:drawable="@color/launch_bg" />\n</layer-list>\n')
    for path in glob.glob(f'{RES}/drawable*/launch_background.xml'):
        write(path, layer)

    def styles(extra):
        def style(name, background):
            return (f'    <style name="{name}" parent="@android:style/Theme.Black.NoTitleBar">\n'
                    f'        <item name="android:windowBackground">{background}</item>\n{extra}    </style>\n')
        return ('<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
                + style('LaunchTheme', '@drawable/launch_background') + style('NormalTheme', '@color/launch_bg') + '</resources>\n')

    for folder in ('values', 'values-night'):
        write(f'{RES}/{folder}/styles.xml', styles(''))
    splash31 = '        <item name="android:windowSplashScreenBackground">@color/launch_bg</item>\n'
    for folder in ('values-v31', 'values-night-v31'):
        write(f'{RES}/{folder}/styles.xml', styles(splash31))

STORYBOARD = 'ios/Runner/Base.lproj/LaunchScreen.storyboard'
if os.path.isfile(STORYBOARD):
    r, g, b = (int(COLOR[i:i + 2], 16) / 255 for i in (1, 3, 5))
    with open(STORYBOARD) as f:
        s = f.read()
    s, n = re.subn(r'<color key="backgroundColor"[^>]*/>',
                   f'<color key="backgroundColor" red="{r:.4f}" green="{g:.4f}" blue="{b:.4f}" alpha="1" colorSpace="custom" customColorSpace="sRGB"/>', s)
    if n == 0:
        raise SystemExit('LaunchScreen.storyboard: background colour not found')
    write(STORYBOARD, s)
print('Dark launch screen applied.')
