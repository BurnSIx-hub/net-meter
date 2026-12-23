# Builds NetMeter.exe: tests, compiles, then embeds the icon and the fonts.
#   -Blood  folder with bin\blood.exe     -Llvm  folder with bin\clang.exe
#   -Cache  where Blood keeps its cache and temporary files
param(
    [string]$Blood = 'D:\Tools\blood',
    [string]$Llvm = 'D:\Tools\llvm',
    [string]$Cache = 'D:\DevCache\blood',
    [string]$Out = "$PSScriptRoot\NetMeter.exe"
)
$ErrorActionPreference = 'Stop'
$env:LOCALAPPDATA = "$Cache\appdata"
$env:XDG_CACHE_HOME = "$Cache\appdata"
$env:BLOOD_OBJ_CACHE = "$Cache\appdata\objs"
$env:BLOOD_PKG_CACHE = "$Cache\appdata\pkgs"
$env:TEMP = "$Cache\tmp"
$env:TMP = "$Cache\tmp"
$env:BLOOD_CC = "$Llvm\bin\clang.exe"
$env:PATH = "$Blood\bin;$Llvm\bin;$env:PATH"
$build = "$PSScriptRoot\build"
New-Item -ItemType Directory -Force $env:TEMP, $env:LOCALAPPDATA, $build | Out-Null

function Invoke-Checked([string]$Folder, [string]$Program, [string[]]$Arguments) {
    Push-Location $Folder
    try {
        & $Program @Arguments
        if ($LASTEXITCODE -ne 0) { throw "$Program $($Arguments -join ' ') failed: $LASTEXITCODE" }
    }
    finally { Pop-Location }
}

# The version is written in two places; an update relies on them being equal.
$inCode = [regex]::Match((Get-Content "$PSScriptRoot\app\settings.blood" -Raw), 'VERSION: str = "([\d.]+)"').Groups[1].Value
$inPackage = [regex]::Match((Get-Content "$PSScriptRoot\app\package.blood" -Raw), 'version: "([\d.]+)"').Groups[1].Value
if (-not $inCode -or $inCode -ne $inPackage) { throw "version mismatch: settings.blood '$inCode', package.blood '$inPackage'" }

Invoke-Checked "$PSScriptRoot\app" 'blood' @('test')
Invoke-Checked "$PSScriptRoot\app" 'blood' @('build', 'netmeter.main', '--release', '-o', "$build\NetMeter.exe")
Invoke-Checked "$PSScriptRoot\packer" 'blood' @('build', 'packer.main', '-o', "$build\packer.exe")
Invoke-Checked $build "$build\NetMeter.exe" @('--icon', "$build\icon.ico")

# The order must match face() in app\fonts.blood.
$fonts = 'russoone', 'play', 'tektur', 'kellyslab', 'oswald', 'comfortaa', 'orbitron',
    'handjet', 'pressstart2p', 'dseg7', 'ruslandisplay' | ForEach-Object { "$PSScriptRoot\fonts\$_.ttf" }
Copy-Item "$build\NetMeter.exe" "$build\packed.exe" -Force
Invoke-Checked $build "$build\packer.exe" (@("$build\packed.exe", "$build\icon.ico") + $fonts)

# Draws everything into files without opening windows; tight.txt lists labels that
# do not fit and fonts that Windows replaced. It must be empty.
Remove-Item "$build\tight.txt" -ErrorAction SilentlyContinue
Start-Process "$build\packed.exe" -ArgumentList '--samples', "`"$build`"" -Wait
$problems = Get-Content "$build\tight.txt" -Raw -Encoding UTF8
if ($problems) { throw "drawing check failed: $problems" }
Copy-Item "$build\packed.exe" $Out -Force

# Everything a release needs: the program, update.txt for the built-in updater and an archive with licences.
$release = "$build\release"
if (Test-Path $release) { Remove-Item $release -Recurse -Force }
New-Item -ItemType Directory -Force "$release\NetMeter\licenses" | Out-Null
Copy-Item "$build\packed.exe" "$release\NetMeter.exe"
Copy-Item "$build\packed.exe" "$release\NetMeter\NetMeter.exe"
Copy-Item "$PSScriptRoot\fonts\*-OFL.txt" "$release\NetMeter\licenses"
$sum = (Get-FileHash "$release\NetMeter.exe" -Algorithm SHA256).Hash.ToLower()
[IO.File]::WriteAllText("$release\update.txt", "version=$inCode`nsha256=$sum`n")
Compress-Archive "$release\NetMeter" "$release\NetMeter-$inCode.zip"
Write-Host "version $inCode, sha256 $sum"
Write-Host "ready: $Out ($([math]::Round((Get-Item $Out).Length / 1MB, 2)) MB)"
