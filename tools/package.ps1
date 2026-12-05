# tools/package.ps1 : 打包发布脚本（.love + Windows exe 融合 + Android 打包指引）
# 注意：本文件必须保存为 UTF-8 with BOM（Windows PowerShell 5.1 否则会按 ANSI 解析中文注释而报错）
#
# 用法（在项目根或任意位置执行）：
#   powershell -ExecutionPolicy Bypass -File tools/package.ps1
#   powershell -ExecutionPolicy Bypass -File tools/package.ps1 -Fuse
#   powershell -ExecutionPolicy Bypass -File tools/package.ps1 -Fuse -LoveExe "C:\Program Files\LOVE\love.exe"
#
# 产出：
#   dist/NapoleonWar.love        # 可直接拖到 love.exe 上运行 / 上传
#   dist/NapoleonWar/NapoleonWar.exe   # -Fuse 时融合生成（需本机 love.exe；图标见 -IconHint）
#
param(
    [switch]$Fuse,
    [string]$LoveExe = "",
    [string]$OutDir = "dist"
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$name = "NapoleonWar"
$outDirAbs = Join-Path $root $OutDir

# 只打包运行所需文件（docs / tools / dist / screenshots / .git / .trae 等一律不进包）
$include = @("main.lua", "conf.lua", "src", "assets", "mods", "dlc", "campaigns",
             "SourceHanSansSC-Regular.ttf")   # 中文字体必须进包，否则只显示方框

Write-Host "[1/4] 收集文件 ..."
$staging = Join-Path ([System.IO.Path]::GetTempPath()) ("napw_love_" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $staging -Force | Out-Null
foreach ($item in $include) {
    $src = Join-Path $root $item
    if (Test-Path $src) {
        Copy-Item $src -Destination $staging -Recurse -Force
        Write-Host "      + $item"
    }
}
# 开发临时文件（无头测试 / 调试脚本）不进入发布包
Get-ChildItem $staging -Recurse -Force -File |
    Where-Object { $_.Name -like ".p*test*.lua" -or $_.Name -like ".*_test.lua" -or $_.Name -eq ".dbg.lua" } |
    Remove-Item -Force

# LÖVE 要求 main.lua 位于包根
if (-not (Test-Path (Join-Path $staging "main.lua"))) {
    Remove-Item $staging -Recurse -Force
    throw "打包失败：main.lua 不在包根（请检查 include 列表与项目结构）"
}

Write-Host "[2/4] 生成 .love ..."
New-Item -ItemType Directory -Path $outDirAbs -Force | Out-Null
Add-Type -AssemblyName System.IO.Compression            # ZipArchive / ZipArchiveMode
Add-Type -AssemblyName System.IO.Compression.FileSystem # ZipFile / ZipFileExtensions
$loveFile = Join-Path $outDirAbs "$name.love"
$tmpZip = Join-Path $outDirAbs "$name.zip"
if (Test-Path $tmpZip) { Remove-Item $tmpZip -Force }
if (Test-Path $loveFile) { Remove-Item $loveFile -Force }
# LÖVE 的 .love 就是 zip（main.lua 在包根），且条目名必须用正斜杠：
# PS 5.1 的 Compress-Archive 与 .NET Framework 的 CreateFromDirectory 都会写反斜杠（非标准 zip，
# LÖVE/PhysFS 解包子目录会失败）→ 这里手工逐条写入，条目名统一替换为 '/'。
$fs = [System.IO.File]::Open($tmpZip, [System.IO.FileMode]::Create)
$archive = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Create)
Get-ChildItem $staging -Recurse -File | Sort-Object FullName | ForEach-Object {
    $rel = $_.FullName.Substring($staging.Length + 1).Replace('\', '/')
    [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
        $archive, $_.FullName, $rel, [System.IO.Compression.CompressionLevel]::Optimal) | Out-Null
}
$archive.Dispose()
$fs.Dispose()
Move-Item $tmpZip $loveFile -Force
Remove-Item $staging -Recurse -Force

Write-Host "[3/4] 校验 .love ..."
$zip = [System.IO.Compression.ZipFile]::OpenRead($loveFile)
$entries = @($zip.Entries)
$zip.Dispose()
$hasMain = @($entries | Where-Object { $_.FullName -eq "main.lua" }).Count -gt 0
$hasConf = @($entries | Where-Object { $_.FullName -eq "conf.lua" }).Count -gt 0
$hasSrc  = @($entries | Where-Object { $_.FullName -like "src/*" }).Count -gt 0
$hasDocs = @($entries | Where-Object { $_.FullName -like "docs/*" }).Count -gt 0
$sizeKB  = [math]::Round((Get-Item $loveFile).Length / 1KB, 1)
if (-not ($hasMain -and $hasConf -and $hasSrc)) {
    throw "打包校验失败：入口文件缺失（main.lua=$hasMain conf.lua=$hasConf src=$hasSrc）"
}
if ($hasDocs) { Write-Warning "包内出现 docs/，请检查 include 列表" }
Write-Host "      条目 $($entries.Count) 个 / $sizeKB KB / main.lua 位于包根 ✓"

Write-Host "[4/4] 产物说明"
if ($Fuse) {
    if (-not $LoveExe) {
        foreach ($cand in @(
            "$env:ProgramFiles\LOVE\love.exe",
            "${env:ProgramFiles(x86)}\LOVE\love.exe",
            (Join-Path $root "tools\love.exe")
        )) {
            if (Test-Path $cand) { $LoveExe = $cand; break }
        }
    }
    if ($LoveExe -and (Test-Path $LoveExe)) {
        $exeDir = Join-Path $outDirAbs $name
        if (Test-Path $exeDir) { Remove-Item $exeDir -Recurse -Force }
        New-Item -ItemType Directory -Path $exeDir -Force | Out-Null
        $exeOut = Join-Path $exeDir "$name.exe"

        # 先复制 love.exe 并写入图标，再追加 .love 数据。
        # 注意：rcedit 会重写 PE 资源并丢弃 overlay，必须在追加游戏数据之前执行。
        Copy-Item $LoveExe -Destination $exeOut -Force
        $rcedit = Get-Command rcedit -ErrorAction SilentlyContinue
        $rceditPath = if ($rcedit) { $rcedit.Source } else {
            Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet\Packages" -Recurse -Filter rcedit.exe -ErrorAction SilentlyContinue |
                Select-Object -First 1 -ExpandProperty FullName
        }
        if ($rceditPath -and (Test-Path $rceditPath)) {
            & $rceditPath $exeOut --set-icon (Join-Path $root "assets\icon.ico") | Out-Null
            $iconSize = (Get-Item $exeOut).Length
            Write-Host "      图标已写入（$iconSize bytes）"
        }
        $baseBytes = [System.IO.File]::ReadAllBytes($exeOut)
        $gameBytes = [System.IO.File]::ReadAllBytes($loveFile)
        [System.IO.File]::WriteAllBytes($exeOut, $baseBytes + $gameBytes)

        # 只带运行必需的 DLL，避免把 lovec.exe / LÖVE 卸载器等无关文件发给玩家
        $loveDir = Split-Path -Parent $LoveExe
        foreach ($dll in @("love.dll", "lua51.dll", "mpg123.dll", "msvcp120.dll", "msvcr120.dll", "OpenAL32.dll", "SDL2.dll")) {
            $src = Join-Path $loveDir $dll
            if (Test-Path $src) { Copy-Item $src -Destination $exeDir -Force }
        }
        $loveLicense = Join-Path $loveDir "license.txt"
        if (Test-Path $loveLicense) { Copy-Item $loveLicense -Destination (Join-Path $exeDir "LOVE-LICENSE.txt") -Force }
        $gameLicense = Join-Path $root "LICENSE"
        if (Test-Path $gameLicense) { Copy-Item $gameLicense -Destination (Join-Path $exeDir "LICENSE.txt") -Force }

        # 便携版压缩包（解压即可玩，不需要安装 LÖVE）
        $portableZip = Join-Path $outDirAbs "$name-Windows-Portable.zip"
        if (Test-Path $portableZip) { Remove-Item $portableZip -Force }
        Compress-Archive -Path (Join-Path $exeDir "*") -DestinationPath $portableZip -Force

        Write-Host "      exe: $exeOut（运行库 DLL 已复制）"
        Write-Host "      portable: $portableZip"
    } else {
        Write-Warning "未找到 love.exe（可用 -LoveExe 指定路径）；已跳过融合，仅产出 .love"
    }
} else {
    Write-Host "      仅 .love：$loveFile（加 -Fuse 可同时生成 Windows exe）"
}
Write-Host ""
Write-Host "Android 打包（Windows 已验证，Phase 3b-2）："
Write-Host "  1. 安装 JDK 17、Android SDK 34、NDK 25.2.9519653、CMake 3.22.1"
Write-Host "  2. git clone --branch 11.5a --recurse-submodules https://github.com/love2d/love-android C:\love-android-11.5a"
Write-Host "  3. powershell -ExecutionPolicy Bypass -File tools/build-android.ps1 -LoveAndroidPath C:\love-android-11.5a"
Write-Host "  4. 产出 dist/android/NapoleonWar-Android-<版本>-debug.apk（release 包需另行签名）"
Write-Host "  详见 docs/MOBILE_UI.md Phase 3b-2"