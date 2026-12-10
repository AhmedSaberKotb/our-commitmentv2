from pathlib import Path

root = Path(__file__).resolve().parents[1]
app_gradle = root / 'android' / 'app' / 'build.gradle.kts'
if not app_gradle.exists():
    raise SystemExit('Expected android/app/build.gradle.kts after flutter create.')
text = app_gradle.read_text(encoding='utf-8')
text = text.replace('compileSdk = flutter.compileSdkVersion', 'compileSdk = 37')

if 'isCoreLibraryDesugaringEnabled = true' not in text:
    marker = 'compileOptions {'
    if marker in text:
        text = text.replace(marker, marker + '\n        isCoreLibraryDesugaringEnabled = true', 1)
    else:
        marker = 'android {'
        if marker not in text:
            raise SystemExit('Could not locate android block in build.gradle.kts')
        text = text.replace(marker, marker + '''\n    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
''', 1)

if 'sourceCompatibility = JavaVersion.VERSION_17' not in text:
    text = text.replace('compileOptions {', 'compileOptions {\n        sourceCompatibility = JavaVersion.VERSION_17', 1)
if 'targetCompatibility = JavaVersion.VERSION_17' not in text:
    text = text.replace('compileOptions {', 'compileOptions {\n        targetCompatibility = JavaVersion.VERSION_17', 1)

if 'multiDexEnabled = true' not in text:
    marker = 'defaultConfig {'
    if marker in text:
        text = text.replace(marker, marker + '\n        multiDexEnabled = true', 1)

if 'coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")' not in text:
    dependency = 'coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")'
    if 'dependencies {' in text:
        text = text.replace('dependencies {', 'dependencies {\n    ' + dependency, 1)
    else:
        text = text.rstrip() + '\n\ndependencies {\n    ' + dependency + '\n}\n'

app_gradle.write_text(text, encoding='utf-8')

manifest = root / 'android' / 'app' / 'src' / 'main' / 'AndroidManifest.xml'
if not manifest.exists():
    raise SystemExit('Expected AndroidManifest.xml after flutter create.')
xml = manifest.read_text(encoding='utf-8')
permission = ('    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED" />\n'
             '    <uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM" />\n')
if 'android.permission.RECEIVE_BOOT_COMPLETED' not in xml:
    xml = xml.replace('    <application', permission + '    <application', 1)
elif 'android.permission.SCHEDULE_EXACT_ALARM' not in xml:
    xml = xml.replace('    <application', '    <uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM" />\n    <application', 1)
xml = xml.replace('android:label="our_commitment"', 'android:label="Our Commitment"')
receivers = '''
        <receiver
            android:exported="false"
            android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
        <receiver
            android:exported="false"
            android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED" />
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED" />
                <action android:name="android.intent.action.QUICKBOOT_POWERON" />
                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON" />
            </intent-filter>
        </receiver>
'''
if 'ScheduledNotificationReceiver' not in xml:
    xml = xml.replace('    </application>', receivers + '    </application>', 1)
manifest.write_text(xml, encoding='utf-8')
print('Android notification manifest and desugaring configuration applied.')
