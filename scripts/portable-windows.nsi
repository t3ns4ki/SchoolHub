Unicode true
Name "SchoolHub 0.2"
OutFile "${OUTPUT_FILE}"
Icon "${ICON_FILE}"
RequestExecutionLevel user
SilentInstall silent
AutoCloseWindow true
SetCompressor zlib
VIProductVersion "0.2.0.7"
VIAddVersionKey "ProductName" "SchoolHub"
VIAddVersionKey "FileDescription" "SchoolHub 0.2 portable launcher"
VIAddVersionKey "FileVersion" "0.2.0"
VIAddVersionKey "LegalCopyright" "SchoolHub contributors"
!include "FileFunc.nsh"
Var Params
Section
  InitPluginsDir
  SetOutPath "$PLUGINSDIR\SchoolHub"
  File /r "${BUNDLE_DIR}\*.*"
  ${GetParameters} $Params
  ClearErrors
  ExecWait '"$PLUGINSDIR\SchoolHub\SchoolHub.exe" $Params' $0
  IfErrors launch_failed
  SetErrorLevel $0
  Goto done
launch_failed:
  MessageBox MB_OK|MB_ICONSTOP "SchoolHub could not start. Extract the ZIP edition and run SchoolHub.exe."
  SetErrorLevel 1
done:
SectionEnd
