$ErrorActionPreference = 'Stop'
$dir = Join-Path $env:RUNNER_TEMP 'CoolCat update test'
New-Item -Type Directory -Path $dir | Out-Null
$source = Join-Path $dir 'CoolCat-1.2.8'
$assets = @('Resources\ArenaPacks\index.json','Resources\VisitPacks\index.json','Breaker\index.html','Lottery\index.html','WebView2Loader.dll')
foreach ($name in $assets) {
    $file = Join-Path $source $name
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($file))
    [IO.File]::WriteAllText($file, 'new')
}
Add-Type -OutputAssembly "$source\CoolCat.exe" -OutputType ConsoleApplication -TypeDefinition @'
using System.IO;
[assembly: System.Reflection.AssemblyInformationalVersion("1.2.8")]
class Demo {
    public static void Main() { File.WriteAllText("restarted.txt", "updated"); }
}
'@
Add-Type -AssemblyName System.IO.Compression.FileSystem
foreach ($case in @('bad-hash','success','rollback')) {
    $root = Join-Path $dir $case
    $stage = Join-Path $root 'stage'
    [void][IO.Directory]::CreateDirectory($stage)
    Copy-Item .\CoolCat.exe $root
    $zip = Join-Path $stage 'update.zip'
    [IO.Compression.ZipFile]::CreateFromDirectory($source, $zip, 'Optimal', $true)
    $sha = (Get-FileHash $zip).Hash.ToLowerInvariant()
    if ($case -eq 'bad-hash') { $sha = '0' * 64 }
    foreach ($file in $assets) {
        $dst = Join-Path $root $file
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dst))
        [IO.File]::WriteAllText($dst, 'old')
    }
    $locked = $null
    if ($case -eq 'rollback') { $locked = [IO.File]::Open("$root\Resources\VisitPacks\index.json",'Open','Read','None') }
    $old = Start-Process -FilePath "$root\CoolCat.exe" -WorkingDirectory $root -ArgumentList $sha -PassThru
    if (!$old.WaitForExit(60000)) { throw 'Timed out staging update' }
    if ($case -eq 'bad-hash') {
        if ($old.ExitCode -ne 1 -or (Test-Path "$stage\ready")) { throw 'Accepted wrong digest' }
        Write-Host 'Rejected wrong digest'
        continue
    }
    if ($old.ExitCode -ne 0) { throw "Staging failed for $case" }
    $marker = if ($locked) { 'restored.txt' } else { 'restarted.txt' }
    for ($i = 0; $i -lt 100 -and !(Test-Path "$root\$marker"); $i++) { Start-Sleep -Milliseconds 150 }
    if ($locked) { $locked.Dispose() }
    if (!(Test-Path "$root\$marker")) { throw "Missing $marker" }
    $expected = if ($locked) { 'old' } else { 'new' }
    foreach ($file in $assets) {
        if ([IO.File]::ReadAllText("$root\$file") -ne $expected) { throw "Inconsistent $case ($file)" }
    }
    Write-Host "Passed $case"
}
