# FFmpeg in Ice Screen for Android

Ice Screen for Android plays some kinds of sound (AC-3, E-AC-3, DTS, TrueHD, ALAC and others) with FFmpeg. This is the exact source of it, and everything needed to build it again.

- `ffmpeg-6.0.2-573f2b81ebd9.tar.gz`: FFmpeg's source, unchanged, from <https://github.com/FFmpeg/FFmpeg>, commit `573f2b81ebd97da81def2ba762e81b0328547004` (the release/6.0 branch).
- `native/build.sh`: the script that built the library in the app, with all the options.
- `native/ffmpeg_jni.cc` and `android/`: the bridge between FFmpeg and Android, from AndroidX Media3 1.8.0, unchanged.
- `licences/`: the license texts.

FFmpeg is used under the GNU Lesser General Public License, version 2.1 or later. Its GPL and nonfree parts are not built in (the source has them, as FFmpeg publishes it). The bridge is under the Apache License 2.0. FFmpeg is a trademark of Fabrice Bellard. Ice Screen is not made or approved by the FFmpeg project.

## Build it

You need Git Bash, Linux or macOS, and the Android NDK 27.1.12297006 (`ANDROID_HOME` must be set). No folder below may have a space in its path.

    tar xzf ffmpeg-6.0.2-573f2b81ebd9.tar.gz -C /some/work
    bash native/build.sh /some/work /some/work/ffmpeg

The four libraries (`libffmpegJNI.so`, one for each processor type) are written to `android/src/main/jniLibs`.

## Use your own version in the app

You may change FFmpeg and use the result in your copy of Ice Screen, and take the app apart as far as that needs:

1. Change the source, and build it as above.
2. Take the app's APK files from your device (`adb shell pm path <package name>`, then `adb pull`).
3. Replace `lib/<processor type>/libffmpegJNI.so` in the APK that has it with yours.
4. Align the files (`zipalign -P 16 4`) and sign all of them with a key of your own (`apksigner`), both from Android's build tools.
5. Uninstall the app and install yours (`adb install-multiple`). Android asks for this because the key is another one. Uninstalling deletes the app's data on the device.

An app signed with another key is not the copy from Google Play, so its purchase check may not pass.
