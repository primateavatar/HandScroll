# Run on the trusted Windows release machine. No private keys enter the build folder.
param([Parameter(Mandatory=$true)][string]$Path)
$ErrorActionPreference='Stop'
if(!$env:FM_SIGN_THUMBPRINT -and !$env:FM_SIGN_METADATA -and !$env:FM_SIGN_DLIB){
    if($env:FM_REQUIRE_SIGNING -eq '1'){throw 'Windows signing identity is required'}
    Write-Warning "No signing profile. $Path is unsigned."
    return
}
$tool=(Get-ChildItem 'C:\Program Files (x86)\Windows Kits\10\bin\*\x64\signtool.exe' | Sort-Object FullName | Select-Object -Last 1).FullName
$target=(Resolve-Path $Path).Path
$timestamp='http://timestamp.acs.microsoft.com'
if($env:FM_SIGN_THUMBPRINT){
    if($env:FM_SIGN_THUMBPRINT -notmatch '^[0-9A-Fa-f]{40}$' -or $env:FM_SIGN_METADATA -or $env:FM_SIGN_DLIB){throw 'Select one signing identity'}
    $params=@('/sha1',$env:FM_SIGN_THUMBPRINT)
    $timestamp='http://timestamp.digicert.com'
}else{
    if(!$env:FM_SIGN_METADATA -or !$env:FM_SIGN_DLIB){throw 'Supply both the Artifact Signing Dlib and metadata paths'}
    $params=@('/dlib',(Resolve-Path $env:FM_SIGN_DLIB).Path,'/dmdf',(Resolve-Path $env:FM_SIGN_METADATA).Path)
}
& $tool sign /fd SHA256 /tr $timestamp /td SHA256 @params $target
if($LASTEXITCODE){throw 'Signing failed'}
& $tool verify /pa /all /tw $target
if($LASTEXITCODE){throw 'Signature verification failed'}
$sig=Get-AuthenticodeSignature $target
if($sig.Status -ne 'Valid' -or !$sig.TimeStamperCertificate -or
   $sig.SignerCertificate.Subject -notmatch '(?i)(?:^|,\s*)O="?REX MACHINA PTE\.? LTD\.?"?(?:,|$)'){
    throw 'Expected a timestamped Rex Machina publisher signature.'
}
Write-Host "Verified Authenticode publisher on $Path"
