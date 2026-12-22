#pragma once
#include "../core/ReleaseUpdate.hpp"

namespace coolcat {
// Run only the fixed installer below. The command receives a numeric PID, a checked
// version and a hex digest. Paths come from the working directory, never shell text.
// Signal readiness after hash, extraction, file version and resource validation.
inline bool launchReleaseInstaller(const std::wstring& staging, const ReleaseUpdate& release) {
    wchar_t sys[MAX_PATH]{};
    UINT n = GetSystemDirectoryW(sys, MAX_PATH);
    if (!n || n >= MAX_PATH) return false;
    std::wstring shell = std::wstring(sys) + L"\\WindowsPowerShell\\v1.0\\powershell.exe";
    std::wstring command = L"\"" + shell + L"\" -NoProfile -NonInteractive -Command \""
        L"$oldPid=" + std::to_wstring(GetCurrentProcessId()) + L";$version='" +
        std::wstring(release.tag.begin()+1, release.tag.end()) + L"';$hash='" +
        std::wstring(release.sha256.begin(), release.sha256.end()) + L"';" + LR"PS(
$ErrorActionPreference = 'Stop'
$stage = [Environment]::CurrentDirectory
$root = [IO.Directory]::GetParent($stage).FullName
$exe = [IO.Path]::Combine($root, 'CoolCat.exe')
$zip = [IO.Path]::Combine($stage, 'update.zip')
$unpack = [IO.Path]::Combine($stage, 'unpacked')
$src = [IO.Path]::Combine($unpack, 'CoolCat-' + $version)
$backup = [IO.Path]::Combine($stage, 'previous')
$old = Get-Process -Id $oldPid
if ($old.Path -ne $exe -or (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $hash) { exit 1 }
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::ExtractToDirectory($zip, $unpack)
$newExe = [IO.Path]::Combine($src, 'CoolCat.exe')
if ([Diagnostics.FileVersionInfo]::GetVersionInfo($newExe).ProductVersion -ne $version) { exit 1 }
foreach ($file in @('WebView2Loader.dll','Breaker\index.html','Lottery\index.html','Resources\ArenaPacks\index.json','Resources\VisitPacks\index.json')) {
    if (![IO.File]::Exists([IO.Path]::Combine($src, $file))) { exit 1 }
}
[void][IO.Directory]::CreateDirectory($backup)
[IO.File]::WriteAllText([IO.Path]::Combine($stage, 'ready'), 'ok')
if (!$old.WaitForExit(60000)) { exit 1 }
[Environment]::CurrentDirectory = $root
Set-Location -LiteralPath $root
$installed = @()
$saved = @()
try {
    foreach ($file in [IO.Directory]::GetFiles($src, '*', [IO.SearchOption]::AllDirectories)) {
        $name = $file.Substring($src.Length + 1)
        $dst = [IO.Path]::Combine($root, $name)
        $bak = [IO.Path]::Combine($backup, $name)
        $dir = [IO.Path]::GetDirectoryName($dst)
        while ($dir -ne $root) {
            if ([IO.Directory]::Exists($dir) -and ([IO.File]::GetAttributes($dir) -band [IO.FileAttributes]::ReparsePoint)) { throw 'Linked destination' }
            $dir = [IO.Path]::GetDirectoryName($dir)
        }
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dst))
        if ([IO.File]::Exists($dst)) {
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($bak))
            [IO.File]::Move($dst, $bak)
            $saved += $name
        }
        [IO.File]::Move($file, $dst)
        $installed += $dst
    }
    [void][Diagnostics.Process]::Start($exe)
} catch {
    foreach ($f in $installed) { [IO.File]::Delete($f) }
    foreach ($name in $saved) { [IO.File]::Move([IO.Path]::Combine($backup,$name),[IO.Path]::Combine($root,$name)) }
    [void][Diagnostics.Process]::Start($exe)
    Add-Type -AssemblyName System.Windows.Forms
    [void][Windows.Forms.MessageBox]::Show('CoolCat 更新失败，已恢复旧版。请从发布页下载完整安装包。')
}
[Environment]::CurrentDirectory = $root
Set-Location -LiteralPath $root
[IO.Directory]::Delete($stage, $true)
)PS";
    command += L"\"";
    STARTUPINFOW si{};
    si.cb = sizeof(si);
    PROCESS_INFORMATION pi{};
    if (!CreateProcessW(shell.c_str(), command.data(), nullptr, nullptr, FALSE, CREATE_NO_WINDOW,
                        nullptr, staging.c_str(), &si, &pi)) return false;
    CloseHandle(pi.hThread);
    bool ready = false;
    std::wstring marker = staging + L"\\ready";
    while (WaitForSingleObject(pi.hProcess, 150) == WAIT_TIMEOUT) {
        if (GetFileAttributesW(marker.c_str()) != INVALID_FILE_ATTRIBUTES) { ready = true; break; }
    }
    CloseHandle(pi.hProcess);
    return ready;
}
} // namespace coolcat
