# tools/build-android.ps1 : 打包 Android APK（Windows + love-android 11.5a）
# 注意：本文件保存为 UTF-8 with BOM（Windows PowerShell 5.1 才能正确解析中文注释）
#
# 前置：
#   JDK 17 / Android SDK 34 / NDK 25.2.9519653 / CMake 3.22.1
#   git clone --branch 11.5a --recurse-submodules https://github.com/love2d/love-android C:\love-android-11.5a
#
# 用法：
#   powershell -ExecutionPolicy Bypass -File tools/build-android.ps1
#   powershell -ExecutionPolicy Bypass -File tools/build-android.ps1 -BuildType release
#   powershell -ExecutionPolicy Bypass -File tools/build-android.ps1 -LoveAndroidPath D:\love-android -SdkRoot D:\Android\Sdk
#
# 产出：
#   dist/android/NapoleonWar-Android-<版本>-debug.apk   （debug 签名，可直接安装）
#   dist/android/NapoleonWar-Android-<版本>-release-unsigned.apk（需用 apksigner 签名后分发）

param(
    [string]$LoveAndroidPath = "C:\love-android-11.5a",
    [ValidateSet("debug", "release")]
    [string]$BuildType = "debug",
    [string]$SdkRoot = "",
    [string]$OutDir = "dist\android",
    [string]$Version = "1.9.0"
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$outDirAbs = Join-Path $root $OutDir

# ---------- 环境检查 ----------
if (-not (Test-Path (Join-Path $LoveAndroidPath "gradlew.bat"))) {
    throw "未找到 love-android：$LoveAndroidPath（需 11.5a 分支并初始化子模块）"
}
if (-not (Test-Path (Join-Path $LoveAndroidPath "love\src\jni\love\src\common\version.h"))) {
    throw "love-android 子模块不完整，请执行：git submodule update --init --recursive"
}
if (-not $SdkRoot) {
    $SdkRoot = $env:ANDROID_HOME
    if (-not $SdkRoot) { $SdkRoot = $env:ANDROID_SDK_ROOT }
    if (-not $SdkRoot) { $SdkRoot = Join-Path $env:LOCALAPPDATA "Android\Sdk" }
}
if (-not (Test-Path (Join-Path $SdkRoot "platforms\android-34"))) {
    throw "Android SDK 34 未安装：$SdkRoot"
}
if (-not (Test-Path (Join-Path $SdkRoot "ndk\25.2.9519653"))) {
    throw "NDK 25.2.9519653 未安装：$SdkRoot"
}

$javaHome = $env:JAVA_HOME
if (-not $javaHome -or -not (Test-Path (Join-Path $javaHome "bin\java.exe"))) {
    $javaHome = "C:\Program Files\Java\jdk-17"
}
if (-not (Test-Path (Join-Path $javaHome "bin\java.exe"))) {
    throw "未找到 JDK 17，请设置 JAVA_HOME"
}

# ---------- 生成 game.love（复用 Windows 打包脚本，保证条目使用正斜杠）----------
Write-Host "[1/5] 生成 game.love ..."
& (Join-Path $PSScriptRoot "package.ps1") -OutDir $OutDir
$loveFile = Join-Path $outDirAbs "NapoleonWar.love"
if (-not (Test-Path $loveFile)) { throw "打包失败：未生成 $loveFile" }

$assetsDir = Join-Path $LoveAndroidPath "app\src\main\assets"
New-Item -ItemType Directory -Force -Path $assetsDir | Out-Null
Copy-Item $loveFile (Join-Path $assetsDir "game.love") -Force
Write-Host "      game.love → $assetsDir"

# ---------- 应用图标 ----------
Write-Host "[2/5] 生成 Android 图标 ..."
Add-Type -AssemblyName System.Drawing
$iconSrc = Join-Path $root "assets\icon.png"
if (Test-Path $iconSrc) {
    $src = [System.Drawing.Image]::FromFile($iconSrc)
    $sizes = @{
        "drawable-mdpi" = 48; "drawable-hdpi" = 72; "drawable-xhdpi" = 96
        "drawable-xxhdpi" = 144; "drawable-xxxhdpi" = 192
    }
    foreach ($key in $sizes.Keys) {
        $size = $sizes[$key]
        $bmp = New-Object System.Drawing.Bitmap($size, $size)
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $g.DrawImage($src, 0, 0, $size, $size)
        $g.Dispose()
        $destDir = Join-Path $LoveAndroidPath "app\src\main\res\$key"
        New-Item -ItemType Directory -Force -Path $destDir | Out-Null
        $bmp.Save((Join-Path $destDir "love.png"), [System.Drawing.Imaging.ImageFormat]::Png)
        $bmp.Dispose()
    }
    $src.Dispose()
    Write-Host "      已生成 5 个密度图标"
}

# ---------- 固定横屏（SDL 会按初始窗口宽高推断方向，竖屏启动会锁成竖屏）----------
Write-Host "[3/5] 检查横屏方向修复 ..."
$gameActivity = Join-Path $LoveAndroidPath "love\src\main\java\org\love2d\android\GameActivity.java"
if (-not (Test-Path $gameActivity)) { throw "未找到 GameActivity.java" }
$java = [System.IO.File]::ReadAllText($gameActivity)
if ($java -notmatch "setOrientationBis") {
    if ($java -notmatch "import android\.content\.pm\.ActivityInfo;") {
        $java = $java.Replace(
            "import android.content.pm.ApplicationInfo;",
            "import android.content.pm.ActivityInfo;`r`nimport android.content.pm.ApplicationInfo;")
    }
    $override = @"
    @Override
    public void setOrientationBis(int w, int h, boolean resizable, String hint) {
        // 本作固定横屏：忽略 SDL 按初始窗口尺寸推断出的方向
        setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE);
    }

"@
    $java = [regex]::Replace(
        $java,
        "(\s*@Override\s*\r?\n\s*protected void onNewIntent\(Intent intent\))",
        $override + '$1',
        1)
    [System.IO.File]::WriteAllText($gameActivity, $java, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "      已写入 setOrientationBis → SENSOR_LANDSCAPE"
} else {
    Write-Host "      已存在横屏修复，跳过"
}

# ---------- Gradle 构建 ----------
Write-Host "[4/5] Gradle 构建（$BuildType）..."
$env:JAVA_HOME = $javaHome
$env:ANDROID_HOME = $SdkRoot
$env:ANDROID_SDK_ROOT = $SdkRoot
$env:PATH = (Join-Path $javaHome "bin") + ";" + $env:PATH

$task = "assembleEmbedNoRecordDebug"
if ($BuildType -eq "release") { $task = "assembleEmbedNoRecordRelease" }

Push-Location $LoveAndroidPath
try {
    & (Join-Path $LoveAndroidPath "gradlew.bat") $task --no-daemon
    if ($LASTEXITCODE -ne 0) { throw "Gradle 构建失败（exit $LASTEXITCODE）" }
} finally {
    Pop-Location
}

# ---------- 复制产物 ----------
Write-Host "[5/5] 复制 APK ..."
$apkDir = Join-Path $LoveAndroidPath "app\build\outputs\apk\embedNoRecord\$BuildType"
$apk = Get-ChildItem $apkDir -Filter "*.apk" -File -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $apk) { throw "构建成功但未找到 APK：$apkDir" }

$suffix = $BuildType
if ($BuildType -eq "release") { $suffix = "release-unsigned" }
$target = Join-Path $outDirAbs ("NapoleonWar-Android-" + $Version + "-" + $suffix + ".apk")
Copy-Item $apk.FullName $target -Force

$sizeMB = [math]::Round((Get-Item $target).Length / 1MB, 2)
Write-Host ""
Write-Host "APK: $target（$sizeMB MB）"
if ($BuildType -eq "release") {
    Write-Host "提示：release 包未签名，需用 apksigner + 固定 keystore 签名后才能分发/升级。"
}
