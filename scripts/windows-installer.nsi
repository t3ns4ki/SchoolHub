Unicode true
Name "SchoolHub ${APP_VERSION}"
OutFile "${OUTPUT_FILE}"
Icon "${ICON_FILE}"
RequestExecutionLevel user
InstallDir "$LOCALAPPDATA\Programs\SchoolHub"
InstallDirRegKey HKCU "Software\SchoolHub" "InstallDir"
SetCompressor /SOLID lzma
VIProductVersion "${PRODUCT_VERSION}"
VIAddVersionKey "ProductName" "SchoolHub"
VIAddVersionKey "FileDescription" "SchoolHub per-user installer"
VIAddVersionKey "FileVersion" "${APP_VERSION}"
!include "MUI2.nsh"
!define MUI_ABORTWARNING
!define MUI_FINISHPAGE_RUN "$INSTDIR\SchoolHub.exe"
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "Russian"
!insertmacro MUI_LANGUAGE "English"
Section "SchoolHub"
  SetShellVarContext current
  SetOutPath "$INSTDIR"
  File /r "${BUNDLE_DIR}\*.*"
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  WriteRegStr HKCU "Software\SchoolHub" "InstallDir" "$INSTDIR"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\SchoolHub" "DisplayName" "SchoolHub"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\SchoolHub" "DisplayVersion" "${APP_VERSION}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\SchoolHub" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\SchoolHub" "DisplayIcon" "$INSTDIR\SchoolHub.exe"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\SchoolHub" "UninstallString" '$\"$INSTDIR\Uninstall.exe$\"'
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\SchoolHub" "NoModify" 1
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\SchoolHub" "NoRepair" 1
  CreateDirectory "$SMPROGRAMS\SchoolHub"
  CreateShortcut "$SMPROGRAMS\SchoolHub\SchoolHub.lnk" "$INSTDIR\SchoolHub.exe"
  CreateShortcut "$SMPROGRAMS\SchoolHub\Uninstall.lnk" "$INSTDIR\Uninstall.exe"
SectionEnd
Section "Uninstall"
  SetShellVarContext current
  Delete "$SMPROGRAMS\SchoolHub\SchoolHub.lnk"
  Delete "$SMPROGRAMS\SchoolHub\Uninstall.lnk"
  RMDir "$SMPROGRAMS\SchoolHub"
  DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\SchoolHub"
  DeleteRegKey HKCU "Software\SchoolHub"
  Delete "$INSTDIR\SchoolHub.exe"
  Delete "$INSTDIR\flutter_windows.dll"
  Delete "$INSTDIR\sqlite3.dll"
  Delete "$INSTDIR\msvcp140.dll"
  Delete "$INSTDIR\vcruntime140.dll"
  Delete "$INSTDIR\vcruntime140_1.dll"
  Delete "$INSTDIR\LICENSE.txt"
  Delete "$INSTDIR\SQLite.txt"
  RMDir /r "$INSTDIR\data"
  RMDir /r "$INSTDIR\licenses"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
  ; Personal data in LocalAppData\io.github.t3ns4ki.SchoolHub is retained.
SectionEnd
