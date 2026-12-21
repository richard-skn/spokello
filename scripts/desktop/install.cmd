@echo off
setlocal
set "SPOKELLO_SETUP=%~dp0Spokello-0.1.1-windows-x86_64.exe"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -Command "$ErrorActionPreference='Stop'; $file=$env:SPOKELLO_SETUP; if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne 'c42c1d4a58126cff465b37dff947adca8e3649beae88fdf39e4d3cf888866c6b') { throw 'SHA-256 stimmt nicht. Installation abgebrochen.' }; $setup=Start-Process -FilePath $file -ArgumentList '/S' -PassThru -Wait; if ($setup.ExitCode -ne 0) { throw ('Installation fehlgeschlagen. Setup-Code ' + $setup.ExitCode) }; Write-Host 'Installiert. Oeffne Spokello im Startmenue.'"
exit /b %errorlevel%
