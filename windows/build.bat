@echo off
setlocal
cd /d "%~dp0"
python ..\tools\windows-pack\breaker.py . || exit /b 1

echo ==> Building CoolCat.exe (Windows native C++17 / Win32 + GDI+ + Raw Input)...

set "VC_MSVC="
set "VC_GNU="
if exist VectorCat.obj (
    set "VC_MSVC=/DCOOLCAT_VECTOR VectorCat.obj bcrypt.lib"
    set "VC_GNU=-DCOOLCAT_VECTOR VectorCat.obj -lbcrypt"
) else (
    echo Classic-only developer build. For live skins see docs/windows-animation.md.
)

where cl >nul 2>nul
if %ERRORLEVEL%==0 (
    rc /nologo /fo PaperIcons.res PaperIcons.rc || exit /b 1
    cl /nologo /IWebView2SDK /std:c++17 /O2 /MT /EHsc /utf-8 /bigobj /DUNICODE /D_UNICODE /D_WIN32_WINNT=0x0A00 /DWINVER=0x0A00 ^
       /W3 %VC_MSVC% src\main.cpp PaperIcons.res /Fe:CoolCat.exe ^
       /link /SUBSYSTEM:WINDOWS,10.0 /MANIFEST:EMBED /MANIFESTINPUT:app.manifest ^
       user32.lib gdi32.lib gdiplus.lib shell32.lib advapi32.lib winhttp.lib wtsapi32.lib dwmapi.lib ws2_32.lib dnsapi.lib iphlpapi.lib ole32.lib oleaut32.lib windowscodecs.lib shlwapi.lib comdlg32.lib imm32.lib uuid.lib winmm.lib
    if %ERRORLEVEL% neq 0 exit /b %ERRORLEVEL%
    del /q main.obj PaperIcons.res 2>nul
    echo ==> Built successfully with MSVC: %~dp0CoolCat.exe
    exit /b 0
)

where g++ >nul 2>nul
if %ERRORLEVEL%==0 (
    windres PaperIcons.rc -O coff -o PaperIcons.obj || exit /b 1
    g++ -IWebView2SDK -std=c++17 -O2 -mwindows -municode -DUNICODE -D_UNICODE -D_WIN32_WINNT=0x0A00 -DWINVER=0x0A00 -static ^
        src\main.cpp PaperIcons.obj %VC_GNU% -o CoolCat.exe ^
        -luser32 -lgdi32 -lgdiplus -lshell32 -ladvapi32 -lwinhttp -lwtsapi32 -ldwmapi -lws2_32 -ldnsapi -liphlpapi -lole32 -loleaut32 -lwindowscodecs -lshlwapi -lcomdlg32 -limm32 -luuid -lwinmm
    if %ERRORLEVEL% neq 0 exit /b %ERRORLEVEL%
    echo ==> Built successfully with MinGW: %~dp0CoolCat.exe
    exit /b 0
)

echo [ERROR] Neither MSVC (cl.exe) nor MinGW (g++.exe) found in PATH.
echo Please run from "x64 Native Tools Command Prompt for VS" or install Visual Studio Build Tools.
exit /b 1
