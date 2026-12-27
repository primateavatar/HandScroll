$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
Set-Location $PSScriptRoot
$stage = Join-Path $PSScriptRoot 'stage'
New-Item -ItemType Directory -Force -Path "$stage/app/vendor" | Out-Null
$makeappx = Get-ChildItem 'C:\Program Files (x86)\Windows Kits\10\bin\*\x64\makeappx.exe' | Sort-Object FullName | Select-Object -Last 1
if (!$makeappx) { throw "Windows 10 SDK with MakeAppx is required." }
Write-Host "Packaging tool: $($makeappx.FullName)"
$task = "$stage/app/vendor/hand_landmarker.task"
Invoke-WebRequest 'https://storage.googleapis.com/mediapipe-models/hand_landmarker/hand_landmarker/float16/1/hand_landmarker.task' -OutFile $task
Write-Host "Model SHA256: $((Get-FileHash $task).Hash)"
$vision = npm pack @mediapipe/tasks-vision@0.10.21 --ignore-scripts --silent | Select-Object -Last 1
Write-Host "Engine SHA256: $((Get-FileHash $vision).Hash)"
if ((Get-FileHash $task).Hash -ne 'FBC2A30080C3C557093B5DDFC334698132EB341044CCEE322CCF8BCF3607CDE1') { throw 'Model integrity' }
if ((Get-FileHash $vision).Hash -ne '343736570F433C0100FFC360DBE70F09CC502A5FC573F5CD95954692EDC9CFDE') { throw 'Engine integrity' }
tar -xf $vision -C "$stage/app/vendor" --strip-components 1 package/vision_bundle.mjs package/wasm
Remove-Item $vision
Get-ChildItem "$stage/app/vendor" -Recurse | Select-Object Name,Length
Get-Command iscc.exe -ErrorAction SilentlyContinue
Write-Host "Installer tools: $(Test-Path 'C:\Program Files (x86)\Inno Setup 6\ISCC.exe')"
Write-Host "WebView2: $(Test-Path 'C:\Program Files (x86)\Microsoft\EdgeWebView\Application')"

