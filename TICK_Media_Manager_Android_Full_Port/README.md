# TICK Media Manager — Android Port

This is a native Flutter Android project based on the TICK Windows app feature list.

## Build the APK on your Windows PC

1. Extract this ZIP.
2. Open the extracted folder in File Explorer.
3. Right-click `build_apk.ps1` and choose **Run with PowerShell**.
   - Or open PowerShell in this folder and run: `powershell -ExecutionPolicy Bypass -File .\build_apk.ps1`
4. The release APK will be copied to `TICK-Media-Manager-Android.apk`.

The build script automatically creates the standard Android Gradle project files the first time it runs. It expects Flutter at `D:\flutter apk\flutter\bin\flutter.bat`. Edit the `$Flutter` variable at the top if your Flutter SDK is elsewhere.

## Working in this port
- Black + TICK green mobile interface
- Home dashboard and workspace navigation
- Direct HTTP/HTTPS file URL downloads into app-private TICK Media storage
- Download list and in-app media library
- Import local files using Android's file picker
- Local audio playback
- Local video playback with a red draggable timeline
- Basic file information
- Android-friendly storage sandbox

## Not yet implemented (not falsely advertised as working)
The Windows edition has more modules than this first Android port. These require separate Android implementations:
- Website-aware downloader / YouTube search and queue engine
- Full media converter (FFmpeg)
- Karaoke vocal separation (Demucs)
- AI image generation and image editing providers
- Advanced storage manager, backup/restore and plugin API
- Windows-only Adobe integration, Explorer "Open with", and USB portable mode

The app does not bypass website restrictions or download protected streams. The quick downloader accepts direct file URLs only.

## Notes
- Android APK compilation must run on a machine with the Android SDK and Flutter installed.
- This environment did not compile or sign an APK. The ZIP contains the editable project and build script, not a prebuilt APK.
