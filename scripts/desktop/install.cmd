@echo off
setlocal
set "WHISPERLESS_SETUP=%~dp0Whisperless-0.1.0-alpha.8-windows-x86_64.exe"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -Command "$ErrorActionPreference='Stop'; $file=$env:WHISPERLESS_SETUP; if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne 'd0575f66071bcfd0ea0daa1a00e9323ec39917458a3f3fc9164545a5aecb127e') { throw 'SHA-256 stimmt nicht. Installation abgebrochen.' }; $setup=Start-Process -FilePath $file -ArgumentList '/S' -PassThru -Wait; if ($setup.ExitCode -ne 0) { throw ('Installation fehlgeschlagen. Setup-Code ' + $setup.ExitCode) }; Write-Host 'Installiert. Oeffne Whisperless im Startmenue.'"
exit /b %errorlevel%
