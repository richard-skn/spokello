@echo off
setlocal
set "WHISPERLESS_SETUP=%~dp0Whisperless-0.1.0-alpha.9-windows-x86_64.exe"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -Command "$ErrorActionPreference='Stop'; $file=$env:WHISPERLESS_SETUP; if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne 'e49fbde1efbf91303597969b4490a32192a18aaf3afe79cd757efcfaad7c44c5') { throw 'SHA-256 stimmt nicht. Installation abgebrochen.' }; $setup=Start-Process -FilePath $file -ArgumentList '/S' -PassThru -Wait; if ($setup.ExitCode -ne 0) { throw ('Installation fehlgeschlagen. Setup-Code ' + $setup.ExitCode) }; Write-Host 'Installiert. Oeffne Whisperless im Startmenue.'"
exit /b %errorlevel%
