param([string]$Identity=$env:STORE_IDENTITY,[string]$Publisher=$env:STORE_PUBLISHER,[string]$PublisherName=$env:STORE_PUBLISHER_NAME)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
Set-Location $PSScriptRoot
node --test tests/gestures.mjs
if(!(Test-Path 'stage/app/vendor/hand_landmarker.task')){throw 'Run prepare.ps1 first.'}
./Brand.ps1
dotnet build HandRiot.csproj -c Release -o dist --nologo
New-Item -Type Directory -Force out | Out-Null
# Avoid mixing a previous preflight package with an official one.
Remove-Item out/Fingermouse-2.9.0-*-x64.msix -ErrorAction SilentlyContinue
Copy-Item dist/HandRiot.exe*,dist/Microsoft.Web.WebView2.Core.dll,dist/Microsoft.Web.WebView2.WinForms.dll stage/
$wv="$HOME/.nuget/packages/microsoft.web.webview2/1.0.3537.50"
$loader=Get-ChildItem $wv -Recurse -Filter WebView2Loader.dll | Where-Object FullName -Match 'x64' | Select-Object -First 1
Copy-Item $loader.FullName stage/
Copy-Item ../LICENSE stage/LICENSE.txt
Get-ChildItem $wv -File | Where-Object Name -Match 'LICENSE|NOTICE' | ForEach-Object {Copy-Item $_.FullName "stage/WebView2-$($_.Name)"}
Copy-Item NOTICE.txt stage/
Invoke-WebRequest 'https://www.apache.org/licenses/LICENSE-2.0.txt' -OutFile stage/Apache-2.0.txt
Copy-Item app/* stage/app/
# Map ESM files to a known Windows MIME extension on a clean installation.
Move-Item -Force stage/app/gestures.mjs stage/app/gestures.js
Move-Item -Force stage/app/ink.mjs stage/app/ink.js
Move-Item -Force stage/app/vendor/vision_bundle.mjs stage/app/vendor/vision_bundle.js
(Get-Content stage/app/main.js -Raw).Replace('.mjs','.js') | Set-Content stage/app/main.js -Encoding utf8
./Sign.ps1 stage/HandRiot.exe
if(Test-Path stage/AppxManifest.xml){Remove-Item stage/AppxManifest.xml}
& 'C:\Program Files (x86)\Inno Setup 6\ISCC.exe' /Qp Setup.iss
$exe=(Get-Item 'out/Fingermouse-2.9.0-Windows-x64.exe').FullName
./Sign.ps1 $exe
(Get-FileHash stage/HandRiot.exe).Hash | Set-Content out/installed-build.txt -Encoding ascii
$install=Join-Path $env:TEMP ("Fingermouse-"+[guid]::NewGuid().ToString('N'))
$p=Start-Process $exe -ArgumentList "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /DIR=""$install"" /NOICONS" -PassThru -Wait
if($p.ExitCode -ne 0){throw "Installation failed $($p.ExitCode)"}
if((Get-FileHash "$install/HandRiot.exe").Hash -ne (Get-FileHash stage/HandRiot.exe).Hash){throw 'Installed executable mismatch'}
Write-Host "Installer verified"
# Run the update command against the installed directory, checking the preferences surrogate survives.
Set-Content "$install/keep.txt" "unchanged"
$p=Start-Process $exe -ArgumentList "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /NOCLOSEAPPLICATIONS /DIR=""$install""" -PassThru -Wait
if($p.ExitCode -or (Get-Content "$install/keep.txt") -ne "unchanged" -or (Get-FileHash "$install/HandRiot.exe").Hash -ne (Get-FileHash stage/HandRiot.exe).Hash){throw 'Update install failed'}
Remove-Item "$install/keep.txt"
Write-Host "In-place installer verified"
$log="$env:TEMP/Fingermouse-check.txt"
Remove-Item $log -ErrorAction SilentlyContinue
$p=Start-Process "$install/HandRiot.exe" -ArgumentList '--smoke' -PassThru
if(!$p.WaitForExit(80000)){
    $p.Kill()
    throw 'WebView2 smoke test timeout'
}
if(Test-Path $log){Get-Content $log}
if($p.ExitCode -ne 0 -or !(Test-Path $log) -or (Get-Content -Raw $log) -notmatch '^PASS'){
    Get-WinEvent -FilterHashtable @{LogName='Application';StartTime=(Get-Date).AddMinutes(-4)} -MaxEvents 20 -ErrorAction SilentlyContinue | Where-Object Message -match 'Fingermouse' | Select-Object -ExpandProperty Message
    throw "App smoke failed $($p.ExitCode)"
}
Copy-Item "$env:TEMP/Fingermouse-check.png" out/Setup.png
$image=[Drawing.Image]::FromFile("$PSScriptRoot/out/Setup.png")
try {
    Write-Host "Store screenshot $($image.Width) x $($image.Height)"
    if($image.Width -lt 1366 -or $image.Height -lt 768){throw 'Store screenshot is too small'}
} finally {$image.Dispose()}
Copy-Item store/Listing.md out/
Copy-Item stage/Assets/Logo300.png out/
$p=Start-Process "$install/unins000.exe" -ArgumentList '/VERYSILENT /NORESTART' -PassThru -Wait
if($p.ExitCode -ne 0 -or (Test-Path "$install/HandRiot.exe")){throw "Uninstall failed"}
[xml]$manifest=Get-Content store/AppxManifest.xml -Raw
$kind='Preflight'
if($Identity -or $Publisher -or $PublisherName){
    if(!$Identity -or !$Publisher -or !$PublisherName -or $Identity -eq 'Fingermouse.Preview'){throw 'Supply the three Partner Center identity fields'}
    $manifest.Package.Identity.SetAttribute('Name',$Identity)
    $manifest.Package.Identity.SetAttribute('Publisher',$Publisher)
    $manifest.Package.Properties.PublisherDisplayName=$PublisherName
    $kind='Store'
}
$manifest.Save("$PSScriptRoot/stage/AppxManifest.xml")
$makeappx=(Get-ChildItem 'C:\Program Files (x86)\Windows Kits\10\bin\*\x64\makeappx.exe' | Sort-Object FullName | Select-Object -Last 1).FullName
$msix="out/Fingermouse-2.9.0-$kind-x64.msix"
& $makeappx pack /d stage /p $msix /o
& $makeappx unpack /p $msix /d "$install-check" /o
foreach($item in Get-ChildItem stage -File -Recurse){
    $relative=[IO.Path]::GetRelativePath("$PSScriptRoot/stage",$item.FullName)
    if((Get-FileHash "$install-check/$relative").Hash -ne (Get-FileHash $item.FullName).Hash){throw "MSIX validation failed: $relative"}
}
Write-Host "MSIX $kind verified"
Get-ChildItem out -File | Where-Object Extension -in '.exe','.msix' | ForEach-Object {
    "$((Get-FileHash $_.FullName).Hash)  $($_.Name)"
} | Tee-Object -FilePath out/SHA256SUMS.txt
