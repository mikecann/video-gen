$ErrorActionPreference = "Stop"

# Runs the real Windows launcher in a disposable clone with a fake Bun command,
# so it never opens a window or builds anything. Windows only.

function Assert($condition, $message) {
    if (-not $condition) { throw $message }
}

$temp = Join-Path ([System.IO.Path]::GetTempPath()) ("video-gen-launcher-" + [guid]::NewGuid())
$repo = Join-Path $temp "clone with spaces"
$bin = Join-Path $temp "bin"
$output = Join-Path $temp "output folder"
$capture = Join-Path $temp "capture.txt"
$stamp = Join-Path $repo "build\.built"
$source = Join-Path $repo "src\ui\app.ts"

New-Item -ItemType Directory -Force -Path (Join-Path $repo "src\ui"), $bin, $output | Out-Null
Copy-Item (Join-Path $PSScriptRoot "..\video-gen.vbs") $repo
Set-Content -LiteralPath $source -Value "source"
(Get-Item -LiteralPath $source).LastWriteTime = (Get-Date).AddSeconds(-60)

# The fake Bun records what it was asked to do, and "builds" by making the folder.
# A failed build uses a plain "exit": the real Bun is an .exe, and "exit /b" from
# a batch file run inside "cmd /c a && b" doesn't reach cmd's own exit code.
Set-Content -LiteralPath (Join-Path $bin "bun.cmd") -Encoding ASCII -Value @'
@echo off
>>"%CAPTURE%" echo %*
if "%*"=="run build:dev" (
    if defined FAIL_BUILD exit 1
    if not exist build mkdir build
)
'@

$env:PATH = "$bin;$env:PATH"
$env:CAPTURE = $capture

function Start-LauncherAndListBunCalls {
    if (Test-Path -LiteralPath $capture) { Remove-Item -LiteralPath $capture -Force }
    & cscript.exe //nologo (Join-Path $repo "video-gen.vbs") $output
    Assert ($LASTEXITCODE -eq 0) "The launcher exited with $LASTEXITCODE"
    # The app is started without waiting, so give its line a moment to land.
    for ($i = 0; $i -lt 100; $i++) {
        if (Test-Path -LiteralPath $capture) {
            $lines = @(Get-Content -LiteralPath $capture | ForEach-Object { $_.Trim() } | Where-Object { $_ })
            if ($lines.Count -gt 0 -and $lines[-1] -eq "run dev") { return ($lines -join ", ") }
        }
        Start-Sleep -Milliseconds 200
    }
    throw "The launcher never started the app"
}

try {
    Assert ((Start-LauncherAndListBunCalls) -eq "run build:dev, run dev") "The first launch should build"
    Assert (Test-Path -LiteralPath $stamp) "A build should leave its stamp"
    Assert ((Start-LauncherAndListBunCalls) -eq "run dev") "An up-to-date build should be reused"

    (Get-Item -LiteralPath $stamp -Force).LastWriteTime = (Get-Date).AddSeconds(-30)
    (Get-Item -LiteralPath $source).LastWriteTime = Get-Date
    Assert ((Start-LauncherAndListBunCalls) -eq "run build:dev, run dev") "Changed source should rebuild"
    Assert ((Start-LauncherAndListBunCalls) -eq "run dev") "The rebuild should be reused"

    Remove-Item -LiteralPath $stamp -Force
    Assert ((Start-LauncherAndListBunCalls) -eq "run build:dev, run dev") "A build without a stamp should rebuild"

    (Get-Item -LiteralPath $stamp -Force).LastWriteTime = (Get-Date).AddSeconds(-30)
    (Get-Item -LiteralPath $source).LastWriteTime = Get-Date
    $env:FAIL_BUILD = "1"
    Assert ((Start-LauncherAndListBunCalls) -eq "run build:dev, run dev") "A failed build should still be tried"
    Assert (-not (Test-Path -LiteralPath $stamp)) "A failed build must not leave a stamp"
    $env:FAIL_BUILD = $null
    Assert ((Start-LauncherAndListBunCalls) -eq "run build:dev, run dev") "The launch after a failed build should build again"
} finally {
    $env:FAIL_BUILD = $null
    Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host "Windows launcher checks passed."
