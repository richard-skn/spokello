@echo off
setlocal
set "SPOKELLO_SETUP=%~dp0Spokello-0.1.0-windows-x86_64.exe"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -Command "$ErrorActionPreference='Stop'; $file=$env:SPOKELLO_SETUP; if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne '25d9900c573214697c28feae7e51132669133c02d7051379d930d7020a19e873') { throw 'SHA-256 stimmt nicht. Installation abgebrochen.' }; $setup=Start-Process -FilePath $file -ArgumentList '/S' -PassThru -Wait; if ($setup.ExitCode -ne 0) { throw ('Installation fehlgeschlagen. Setup-Code ' + $setup.ExitCode) }; Write-Host 'Installiert. Oeffne Spokello im Startmenue.'"
exit /b %errorlevel%
