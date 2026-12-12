$ErrorActionPreference = "Stop"
$Flutter = "D:\flutter apk\flutter\bin\flutter.bat"
if (-not (Test-Path $Flutter)) {
    Write-Host "Flutter was not found at: $Flutter" -ForegroundColor Red
    Write-Host "Edit the Flutter path at the top of build_apk.ps1 if your SDK is elsewhere."
    exit 1
}
Set-Location $PSScriptRoot

# Create the standard Android Gradle wrapper/project files on first build.
if (-not (Test-Path ".\android\settings.gradle") -and -not (Test-Path ".\android\settings.gradle.kts")) {
    $manifestBackup = Join-Path $env:TEMP "tick_android_manifest.xml"
    if (Test-Path ".\android\app\src\main\AndroidManifest.xml") {
        Copy-Item ".\android\app\src\main\AndroidManifest.xml" $manifestBackup -Force
    }
    if (Test-Path ".\android") { Remove-Item ".\android" -Recurse -Force }
    & $Flutter create --platforms=android --org com.tick --project-name tick_media_manager .
    if ($LASTEXITCODE -ne 0) { throw "Flutter Android project scaffolding failed" }
    if (Test-Path $manifestBackup) {
        Copy-Item $manifestBackup ".\android\app\src\main\AndroidManifest.xml" -Force
        Remove-Item $manifestBackup -Force
    }
}

& $Flutter pub get
if ($LASTEXITCODE -ne 0) { throw "flutter pub get failed" }
& $Flutter build apk --release
if ($LASTEXITCODE -ne 0) { throw "APK build failed" }
$apk = Join-Path $PSScriptRoot "build\app\outputs\flutter-apk\app-release.apk"
if (Test-Path $apk) {
    Copy-Item $apk (Join-Path $PSScriptRoot "TICK-Media-Manager-Android.apk") -Force
    Write-Host "`nAPK created: $PSScriptRoot\TICK-Media-Manager-Android.apk" -ForegroundColor Green
} else {
    throw "Build finished but APK was not found at the expected path."
}
