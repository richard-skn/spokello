@echo off
setlocal
set "SPOKELLO_SETUP=%~dp0Spokello-0.1.2-windows-x86_64.exe"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -Command "$ErrorActionPreference='Stop'; $file=$env:SPOKELLO_SETUP; if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne '9c24b4cfa440ca0f30ed56bc9944054c24f3577821bde0f4d6fea9b22dbbc350') { throw 'SHA-256 stimmt nicht. Installation abgebrochen.' }; $setup=Start-Process -FilePath $file -ArgumentList '/S' -PassThru -Wait; if ($setup.ExitCode -ne 0) { throw ('Installation fehlgeschlagen. Setup-Code ' + $setup.ExitCode) }; Write-Host 'Installiert. Oeffne Spokello im Startmenue.'"
exit /b %errorlevel%
