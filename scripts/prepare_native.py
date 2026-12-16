"""Apply the existing app identity and camera permissions to generated Capacitor projects."""
from pathlib import Path
import plistlib
import shutil
import sys

if sys.argv[1] == 'ios':
    ios = Path('ios/App/App')
    plist = ios / 'Info.plist'
    with plist.open('rb') as stream:
        info = plistlib.load(stream)
    info['NSCameraUsageDescription'] = 'Камера нужна для сканирования QR-кода визы.'
    info['NSPhotoLibraryUsageDescription'] = 'Выберите фотографию для электронного паспорта.'
    info['NSPhotoLibraryAddUsageDescription'] = 'Сохранение фотографии электронного паспорта.'
    with plist.open('wb') as stream:
        plistlib.dump(info, stream)
    shutil.copyfile('native/ios/VisaEm/Assets.xcassets/AppIcon.appiconset/icon.png',
                    ios / 'Assets.xcassets/AppIcon.appiconset/AppIcon-512@2x.png')

elif sys.argv[1] == 'android':
    android = Path('android/app/src/main')
    manifest = android / 'AndroidManifest.xml'
    content = manifest.read_text()
    content = content.replace('<uses-permission android:name="android.permission.INTERNET" />',
                              '<uses-permission android:name="android.permission.INTERNET" />\n'
                              '    <uses-permission android:name="android.permission.CAMERA" />\n'
                              '    <uses-feature android:name="android.hardware.camera" android:required="false" />')
    manifest.write_text(content)
    for path in Path('native/android/app/src/main/res').glob('mipmap-*/ic_launcher.png'):
        shutil.copyfile(path, android / 'res' / path.parent.name / path.name)
else:
    raise SystemExit('Specify ios or android')
print('Applied native camera declarations and approved application icons')
