# -*- coding: utf-8 -*-
Target amd64-unicode
!if ${NSIS_MAX_STRLEN} != 8192
  !error "Use the matching MSYS2 UCRT64 NSIS compiler and stubs (NSIS_MAX_STRLEN=8192)."
!endif
!ifndef NSIS_CONFIG_LOG
  !error "MSYS2 UCRT64 stubs require NSIS_CONFIG_LOG=yes."
!endif
RequestExecutionLevel user
ManifestSupportedOS Win10
ManifestDPIAware true
CRCCheck force
SetCompressor /SOLID lzma
SetDatablockOptimize on
SetDateSave off
AllowSkipFiles off
Name "Spokello"
OutFile "Spokello.exe"
InstallDir "$LOCALAPPDATA\Programs\Whisperless"
VIProductVersion "${NUMERIC}"
VIAddVersionKey "ProductName" "Spokello"
VIAddVersionKey "ProductVersion" "${VERSION}"
VIAddVersionKey "FileDescription" "Spokello for Windows"
VIAddVersionKey "FileVersion" "${NUMERIC}"
VIAddVersionKey "LegalCopyright" "Spokello"

!include "MUI2.nsh"
!include "FileFunc.nsh"
!include "WinVer.nsh"
!include "x64.nsh"
!include "Win\COM.nsh"
!include "payload.nsh"

!define KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\app.whisperless.Desktop"
!define RUN "Software\Microsoft\Windows\CurrentVersion\Run"
!define PROGRAM "$INSTDIR\whisperless-gtk.exe"
!define LINK "$SMPROGRAMS\Spokello.lnk"
!define LEGACY_LINK "$SMPROGRAMS\Whisperless.lnk"
!define MUI_ICON "payload\Spokello.ico"
!define MUI_UNICON "payload\Spokello.ico"
!define MUI_WELCOMEPAGE_TITLE "Spokello ${VERSION}"
!define MUI_WELCOMEPAGE_TEXT "$(WLWelcome)"
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_INSTFILES
!define MUI_FINISHPAGE_RUN "${PROGRAM}"
!define MUI_FINISHPAGE_RUN_TEXT "$(WLRun)"
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!include "languages.nsh"

Var OldVersion
Var OldBuild
Var OldDisplayName
Var OldDisplayIcon
Var ShortcutOwned
Var Stage
Var Backup
Var InstallingUpdate
Var CreatedLink
Var StageOwned

!macro Stop MESSAGE
  MessageBox MB_OK|MB_ICONSTOP "${MESSAGE}" /SD IDOK
  SetErrorLevel 2
  Abort
!macroend

# Reject junctions and non-directories before descending into an existing tree.
!macro CheckFolder DIR ERROR
  System::Call 'kernel32::GetFileAttributesW(w "${DIR}")i.r8'
  ${If} $8 != -1
    IntOp $8 $8 & 0x410
    IntCmp $8 0x10 0 ${ERROR} ${ERROR}
  ${EndIf}
!macroend

!macro Initialize
  SetShellVarContext current
  SetRegView 64
  ${IfNot} ${IsNativeAMD64}
  ${OrIfNot} ${AtLeastWin10}
    !insertmacro Stop "$(WLRequiresWindows)"
  ${EndIf}
  System::Call 'kernel32::CreateMutexW(p 0, i 0, w "Local\app.whisperless.Desktop.Setup")p.r0 ?e'
  Pop $1
  ${If} $0 P= 0
  ${OrIf} $1 = 183
    !insertmacro Stop "$(WLSetupRunning)"
  ${EndIf}
  StrCmp $LOCALAPPDATA "" unsafe
  StrCmp $SMPROGRAMS "" unsafe
  !insertmacro CheckFolder "$LOCALAPPDATA\Programs" unsafe
  !insertmacro CheckFolders "$INSTDIR" unsafe
!macroend

!macro RequireFile FILE
  System::Call 'kernel32::GetFileAttributesW(w "${FILE}")i.r8'
  IntOp $8 $8 & 0x410
  IntCmp $8 0 0 unsafe unsafe
!macroend

!macro VerifyInstallation
  ReadRegStr $0 HKCU "${KEY}" "InstallLocation"
  StrCmp $0 "$INSTDIR" 0 unsafe
  ReadRegStr $0 HKCU "${KEY}" "UninstallString"
  StrCmp $0 '"$INSTDIR\Uninstall.exe"' 0 unsafe
  ReadRegDWORD $OldBuild HKCU "${KEY}" "Build"
  ReadRegStr $OldVersion HKCU "${KEY}" "DisplayVersion"
  StrCmp $OldVersion "" unsafe
  !insertmacro RequireFile "${PROGRAM}"
  !insertmacro RequireFile "$INSTDIR\Uninstall.exe"
  !insertmacro RequireFile "$INSTDIR\Whisperless.version"
  ClearErrors
  FileOpen $0 "$INSTDIR\Whisperless.version" r
  IfErrors unsafe
  FileRead $0 $1
  FileClose $0
  StrCmp $1 $OldVersion 0 unsafe
!macroend

Function .onInit
  # Ignore the NSIS /D override. Only the per-user location is ever managed.
  StrCpy $INSTDIR "$LOCALAPPDATA\Programs\Whisperless"
  !insertmacro Initialize
  ${GetParameters} $0
  ClearErrors
  ${GetOptions} $0 "/UPDATE" $1
  IfErrors +2
    StrCpy $InstallingUpdate 1
  IfFileExists "$INSTDIR\*.*" existing
  StrCmp $InstallingUpdate 1 unsafe
  ClearErrors
  EnumRegValue $0 HKCU "${KEY}" 0
  IfErrors 0 unsafe
  IfFileExists "${LINK}" unsafe
  Return
existing:
  !insertmacro VerifyInstallation
  ReadRegStr $OldDisplayName HKCU "${KEY}" "DisplayName"
  ReadRegStr $OldDisplayIcon HKCU "${KEY}" "DisplayIcon"
  IntCmp $OldBuild 1 +1 unsafe +1
  IntCmp $OldBuild ${BUILD} equal done unsafe
equal:
  StrCmp $InstallingUpdate 1 unsafe
  StrCmp $OldVersion "${VERSION}" 0 unsafe
done:
  Return
unsafe:
  !insertmacro Stop "$(WLUnsafeLocation)"
FunctionEnd

Function un.onInit
  StrCmp $INSTDIR "$LOCALAPPDATA\Programs\Whisperless" 0 unsafe
  !insertmacro Initialize
  !insertmacro VerifyInstallation
  StrCmp $OldBuild "${BUILD}" 0 unsafe
  StrCmp $OldVersion "${VERSION}" 0 unsafe
  Return
unsafe:
  !insertmacro Stop "$(WLUnknownInstallation)"
FunctionEnd

# Request write access without writing. Never terminate a process by name or PID.
!macro WaitForExit ERROR
  StrCpy $1 120
  wait_for_exit:
    System::Call 'kernel32::CreateFileW(w "${PROGRAM}", i 0x40000000, i 0, p 0, i 3, i 0x200000, p 0)p.r0'
    ${If} $0 P= -1
      IntOp $1 $1 - 1
      IntCmp $1 0 ${ERROR}
      Sleep 250
      Goto wait_for_exit
    ${EndIf}
    System::Call 'kernel32::CloseHandle(p r0)'
!macroend

!macro Unregister
  DeleteRegValue HKCU "${KEY}" "DisplayName"
  DeleteRegValue HKCU "${KEY}" "DisplayVersion"
  DeleteRegValue HKCU "${KEY}" "Build"
  DeleteRegValue HKCU "${KEY}" "DisplayIcon"
  DeleteRegValue HKCU "${KEY}" "InstallLocation"
  DeleteRegValue HKCU "${KEY}" "UninstallString"
  DeleteRegValue HKCU "${KEY}" "QuietUninstallString"
  DeleteRegValue HKCU "${KEY}" "NoModify"
  DeleteRegValue HKCU "${KEY}" "NoRepair"
  DeleteRegKey /ifempty HKCU "${KEY}"
!macroend

!macro Clean ROOT
  !define LABEL skip_${__COUNTER__}
  !insertmacro CheckFolders "${ROOT}" ${LABEL}
  !insertmacro RemoveFiles "${ROOT}"
  Delete "${ROOT}\Uninstall.exe"
  RMDir "${ROOT}"
  ${LABEL}:
  !undef LABEL
!macroend

# A user may have edited a Start menu link. Only touch a regular shortcut
# pointing directly at this installation, without command-line arguments.
!macro CheckShortcut FILE
  StrCpy $ShortcutOwned 0
  System::Call 'kernel32::GetFileAttributesW(w "${FILE}")i.r8'
  IntOp $8 $8 & 0x410
  ${If} $8 = 0
    !insertmacro ComHlpr_CreateInProcInstance ${CLSID_ShellLink} ${IID_IShellLink} r0 ""
    ${If} $0 P<> 0
      ${IUnknown::QueryInterface} $0 '("${IID_IPersistFile}",.r1)'
      ${If} $1 P<> 0
        ${IPersistFile::Load} $1 '("${FILE}",0).r2'
        ${If} $2 = 0
          ${IShellLink::GetPath} $0 '(.r3,${NSIS_MAX_STRLEN},0,4).r2'
          ${If} $2 = 0
          ${AndIf} $3 == "${PROGRAM}"
            ${IShellLink::GetArguments} $0 '(.r3,${NSIS_MAX_STRLEN}).r2'
            ${If} $2 = 0
            ${AndIf} $3 == ""
              StrCpy $ShortcutOwned 1
            ${EndIf}
          ${EndIf}
        ${EndIf}
        ${IUnknown::Release} $1 ""
      ${EndIf}
      ${IUnknown::Release} $0 ""
    ${EndIf}
  ${EndIf}
!macroend

# File extraction can abort before control returns to the section.
Function .onInstFailed
  ${If} $StageOwned = 1
    SetOutPath "$LOCALAPPDATA\Programs"
    !insertmacro Clean "$Stage"
  ${EndIf}
FunctionEnd

Section "Spokello"
  SetOutPath "$LOCALAPPDATA\Programs"
  StrCpy $Stage "$INSTDIR.new"
  StrCpy $Backup "$INSTDIR.previous.$OldBuild"
  System::Call 'kernel32::CreateDirectoryW(w "$Stage", p 0)i.r0'
  StrCmp $0 1 0 occupied
  StrCpy $StageOwned 1
  ClearErrors
  SetOutPath "$Stage"
  IfErrors failed
  File /r "payload\*"
  WriteUninstaller "$Stage\Uninstall.exe"
  IfErrors failed
  # Runs before GTK initialization, without opening any profile or using the network.
  ExecWait '"$Stage\whisperless-gtk.exe" --version' $0
  IfErrors failed
  StrCmp $0 0 0 failed
  SetOutPath "$LOCALAPPDATA\Programs"
  ${If} $OldVersion != ""
    !insertmacro WaitForExit busy
    ClearErrors
    Rename "$INSTDIR" "$Backup"
    IfErrors failed
  ${EndIf}
  ClearErrors
  Rename "$Stage" "$INSTDIR"
  IfErrors restore
  StrCpy $StageOwned 0

  ${If} $OldVersion == ""
    SetOutPath "$INSTDIR"
    IfFileExists "${LINK}" rollback
    CreateShortcut "${LINK}" "${PROGRAM}" "" "$INSTDIR\Spokello.ico"
    IfErrors rollback
    StrCpy $CreatedLink 1
    WriteRegStr HKCU "${KEY}" "InstallLocation" "$INSTDIR"
    WriteRegStr HKCU "${KEY}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
    WriteRegStr HKCU "${KEY}" "QuietUninstallString" '"$INSTDIR\Uninstall.exe" /S'
    WriteRegDWORD HKCU "${KEY}" "NoModify" 1
    WriteRegDWORD HKCU "${KEY}" "NoRepair" 1
  ${EndIf}
  WriteRegStr HKCU "${KEY}" "DisplayName" "Spokello"
  WriteRegStr HKCU "${KEY}" "DisplayIcon" "$INSTDIR\Spokello.ico"
  WriteRegStr HKCU "${KEY}" "DisplayVersion" "${VERSION}"
  WriteRegDWORD HKCU "${KEY}" "Build" ${BUILD}
  IfErrors rollback
  ${If} $OldVersion != ""
    # Commit the shortcut name last. A missing, changed or conflicting
    # shortcut stays untouched. Pinned old shortcuts retain their icon.
    ${If} $OldBuild < 10
    ${AndIfNot} ${FileExists} "${LINK}"
      !insertmacro CheckShortcut "${LEGACY_LINK}"
      ${If} $ShortcutOwned = 1
        ClearErrors
        Rename "${LEGACY_LINK}" "${LINK}"
        IfErrors rollback
      ${EndIf}
    ${EndIf}
    !insertmacro Clean "$Backup"
  ${EndIf}
  SetOutPath "$INSTDIR"
  # Only an explicit restart may open the app. A normal background update stays quiet.
  ${If} $InstallingUpdate = 1
  ${AndIf} ${Silent}
    ${GetParameters} $0
    ${If} $0 == "/S /UPDATE /RESTART"
      Exec '"${PROGRAM}"'
    ${EndIf}
  ${EndIf}
  SetErrorLevel 0
  Goto done

rollback:
  ${If} $OldVersion != ""
    WriteRegStr HKCU "${KEY}" "DisplayName" "$OldDisplayName"
    WriteRegStr HKCU "${KEY}" "DisplayIcon" "$OldDisplayIcon"
    WriteRegStr HKCU "${KEY}" "DisplayVersion" "$OldVersion"
    WriteRegDWORD HKCU "${KEY}" "Build" $OldBuild
  ${Else}
    StrCmp $CreatedLink 1 0 +2
      Delete "${LINK}"
    !insertmacro Unregister
  ${EndIf}
  SetOutPath "$LOCALAPPDATA\Programs"
  ClearErrors
  Rename "$INSTDIR" "$Stage"
  IfErrors recovery
  StrCpy $StageOwned 1
restore:
  ${If} $OldVersion != ""
    ClearErrors
    Rename "$Backup" "$INSTDIR"
    IfErrors recovery
  ${EndIf}
failed:
  !insertmacro Stop "$(WLFailed)"
busy:
  !insertmacro Stop "$(WLBusy)"
occupied:
  !insertmacro Stop "$(WLStageOccupied)"
recovery:
  !insertmacro Stop "$(WLRecovery)"
done:
SectionEnd

Section "Uninstall"
  SetOutPath "$LOCALAPPDATA\Programs"
  !insertmacro WaitForExit busy
  ClearErrors
  Delete "${PROGRAM}"
  IfErrors busy
  !insertmacro CheckShortcut "${LINK}"
  ${If} $ShortcutOwned = 1
    Delete "${LINK}"
  ${EndIf}
  ReadRegStr $0 HKCU "${RUN}" "Spokello"
  ${If} $0 == '"${PROGRAM}" --background'
    DeleteRegValue HKCU "${RUN}" "Spokello"
  ${EndIf}
  ReadRegStr $0 HKCU "${RUN}" "Whisperless"
  ${If} $0 == '"${PROGRAM}" --background'
    DeleteRegValue HKCU "${RUN}" "Whisperless"
  ${EndIf}
  !insertmacro Unregister
  !insertmacro RemoveFiles "$INSTDIR"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
  SetErrorLevel 0
  Goto done
busy:
  !insertmacro Stop "$(WLUninstallBusy)"
done:
SectionEnd
