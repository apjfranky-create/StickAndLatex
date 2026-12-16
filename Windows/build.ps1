$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Set-Location (Split-Path $PSScriptRoot -Parent)
$env:DOTNET_CLI_TELEMETRY_OPTOUT = '1'
$env:DOTNET_NOLOGO = '1'
python scripts/fetch.py --model-only
if ($LASTEXITCODE) { throw 'Model download failed' }
$project = 'Windows/FormulaSnip.csproj'
$version = ([xml](Get-Content -Raw $project)).Project.PropertyGroup.Version
$folder = ".build/win-$version/FormulaSnip"
$zip = ".build/FormulaSnip-$version-Windows-x64.zip"
if (Test-Path $folder) { Remove-Item -Recurse -Force $folder }
dotnet restore $project --locked-mode -r win-x64
if ($LASTEXITCODE) { throw 'Restore failed' }
dotnet publish $project --no-restore -r win-x64 -c Release -o $folder
if ($LASTEXITCODE) { throw 'Publish failed' }
Get-ChildItem $folder -Filter '*.lib' | Remove-Item
$cache = (Get-Content -Raw Windows/obj/project.assets.json | ConvertFrom-Json -AsHashtable).packageFolders.Keys | Select-Object -First 1
foreach ($pack in 'microsoft.netcore.app.runtime.win-x64','microsoft.windowsdesktop.app.runtime.win-x64') {
    $versionPath = (Get-ChildItem (Join-Path $cache $pack) -Directory | Sort-Object LastWriteTime -Descending | Select-Object -First 1).FullName
    Get-ChildItem $versionPath -File | Where-Object { $_.Name -match '^(LICENSE|THIRD-PARTY-NOTICES)' } | ForEach-Object {
        Copy-Item $_.FullName "$folder/licenses/$pack-$($_.Name)"
    }
}
foreach ($file in 'onnxruntime.dll','FormulaSnip.exe','Help.txt','model/encoder_model.onnx','model/decoder_model.onnx','model/tokenizer.json','licenses/ONNX-LICENSE.txt') {
    if (!(Test-Path "$folder/$file")) { throw "Missing $file" }
}
# Exercise the unpacked release on Windows before publishing an artifact.
Compress-Archive -Path $folder -DestinationPath $zip -Force
$check = ".build/check-$version"
if (Test-Path $check) { Remove-Item -Recurse -Force $check }
Expand-Archive -Path $zip -DestinationPath $check
$report = '.build/windows-checks.log'
$process = Start-Process -FilePath "$check/FormulaSnip/FormulaSnip.exe" -ArgumentList '--self-test Tests/equation.png .build/windows-checks.log' -Wait -PassThru
if (Test-Path $report) { Get-Content $report }
if ($process.ExitCode -ne 0 -or !(Test-Path $report)) { throw "Windows checks failed ($($process.ExitCode))" }
Get-FileHash $zip -Algorithm SHA256
