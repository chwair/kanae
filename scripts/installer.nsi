; kanae installer, built with makensis /DVERSION=<version> /DVARIANT=<gui|hybrid> scripts\installer.nsi
; run from the repo root after windeployqt6 fills dist\, produces kanae-<variant>-windows-x64-<version>.exe

!ifndef VERSION
  !define VERSION "dev"
!endif
!ifndef VARIANT
  !define VARIANT "gui"
!endif
; four-part numeric version for the exe's file properties; ci passes the real
; one, since VERSION itself may be a tag name like "v1.2.3" or "dev"
!ifndef VERSION_NUM
  !define VERSION_NUM "0.0.0.0"
!endif

; nsis resolves relative paths against the script's directory, not the cwd
!define ROOT       ".."

!define APPNAME    "Kanae"
!define APPEXE     "kanae.exe"
!define REGKEY     "Software\Kanae"
!define UNINSTREG  "Software\Microsoft\Windows\CurrentVersion\Uninstall\Kanae"
!define APPPATHS   "Software\Microsoft\Windows\CurrentVersion\App Paths\${APPEXE}"
!define PROGID     "Kanae.Audio"
!define AUMID      "Kanae.Player"  ; matches setup_windows_app_identity() in src/main.rs

; mirrors AUDIO_EXTENSIONS in src/file_player.rs
!macro ForEachAudioExt MAC
  !insertmacro ${MAC} ".mp3"
  !insertmacro ${MAC} ".mp2"
  !insertmacro ${MAC} ".mp1"
  !insertmacro ${MAC} ".flac"
  !insertmacro ${MAC} ".ogg"
  !insertmacro ${MAC} ".m4a"
  !insertmacro ${MAC} ".mp4"
  !insertmacro ${MAC} ".aac"
  !insertmacro ${MAC} ".wav"
  !insertmacro ${MAC} ".aiff"
  !insertmacro ${MAC} ".aif"
  !insertmacro ${MAC} ".caf"
  !insertmacro ${MAC} ".mka"
!macroend

; registered by older installers although kanae can't play them
!macro ForEachDroppedExt MAC
  !insertmacro ${MAC} ".opus"
  !insertmacro ${MAC} ".alac"
  !insertmacro ${MAC} ".wma"
  !insertmacro ${MAC} ".ape"
!macroend

; offer kanae for this type without stealing the existing default
!macro RegisterExt EXT
  WriteRegStr HKLM "Software\Classes\${EXT}\OpenWithProgIds" "${PROGID}" ""
  WriteRegStr HKLM "Software\Classes\Applications\${APPEXE}\SupportedTypes" "${EXT}" ""
  WriteRegStr HKLM "${REGKEY}\Capabilities\FileAssociations" "${EXT}" "${PROGID}"
!macroend

!macro UnregisterExt EXT
  DeleteRegValue HKLM "Software\Classes\${EXT}\OpenWithProgIds" "${PROGID}"
  DeleteRegKey /ifempty HKLM "Software\Classes\${EXT}\OpenWithProgIds"
!macroend

; palette, mirrored from the qml theme block in qml/main.qml
!define CLR_BG      "0f0f0f"  ; clrBg
!define CLR_SURFACE "161616"  ; clrSurface
!define CLR_SURF2   "1e1e1e"  ; clrSurf2
!define CLR_BORDER  "282828"  ; clrBorder
!define CLR_TEXT    "dfdfdf"  ; clrText
!define CLR_TEXT2   "686868"  ; clrText2
!define CLR_ACCENT  "bfbfbf"  ; clrAccent

Name    "${APPNAME}"
OutFile "${ROOT}\kanae-${VARIANT}-windows-x64-${VERSION}.exe"
Unicode True
ManifestDPIAware true
; the app's own typeface
SetFont "Segoe UI" 9

InstallDir      "$PROGRAMFILES64\${APPNAME}"
InstallDirRegKey HKLM "${REGKEY}" "InstallDir"
; /DPREVIEW builds a copy that opens without elevation, only for looking at the pages
!ifdef PREVIEW
  RequestExecutionLevel user
!else
  RequestExecutionLevel admin
!endif
SetCompressor   /SOLID lzma
BrandingText    " "
ShowInstDetails   nevershow
ShowUninstDetails nevershow

VIProductVersion "${VERSION_NUM}"
VIAddVersionKey  "ProductName"     "${APPNAME}"
VIAddVersionKey  "ProductVersion"  "${VERSION}"
VIAddVersionKey  "FileVersion"     "${VERSION}"
VIAddVersionKey  "FileDescription" "${APPNAME} installer (${VARIANT})"
VIAddVersionKey  "CompanyName"     "${APPNAME}"
VIAddVersionKey  "LegalCopyright"  ""

!include "MUI2.nsh"
!include "FileFunc.nsh"
!include "WinMessages.nsh"
!include "LogicLib.nsh"

; mui sets the installer's icon itself, so a plain Icon line would be overridden
!define MUI_ICON   "${ROOT}\assets\kanae.ico"
!define MUI_UNICON "${ROOT}\assets\kanae.ico"

; artwork made from the logo by scripts/installer-art.py
!define MUI_WELCOMEFINISHPAGE_BITMAP   "${ROOT}\assets\installer\welcome-100.bmp"
!define MUI_UNWELCOMEFINISHPAGE_BITMAP "${ROOT}\assets\installer\welcome-100.bmp"
!define MUI_HEADERIMAGE
!define MUI_HEADERIMAGE_RIGHT
!define MUI_HEADERIMAGE_BITMAP   "${ROOT}\assets\installer\header-100.bmp"
!define MUI_HEADERIMAGE_UNBITMAP "${ROOT}\assets\installer\header-100.bmp"

; mui paints the header and the welcome/finish pages with these
!define MUI_BGCOLOR                   "${CLR_BG}"
!define MUI_TEXTCOLOR                 "${CLR_TEXT}"
!define MUI_INSTFILESPAGE_COLORS      "${CLR_TEXT2} ${CLR_BG}"
!define MUI_FINISHPAGE_LINK_COLOR     "${CLR_ACCENT}"

!define MUI_ABORTWARNING
!define MUI_ABORTWARNING_TEXT       "Quit the ${APPNAME} installer?"

!define MUI_WELCOMEPAGE_TITLE       "Welcome to ${APPNAME}"
!define MUI_WELCOMEPAGE_TEXT        "This installs ${APPNAME} ${VERSION} on your computer.$\r$\n$\r$\nAn earlier install in the same folder is replaced. Your library, settings and caches are kept.$\r$\n$\r$\nClose ${APPNAME} before you continue."

!define MUI_DIRECTORYPAGE_TEXT_TOP  "${APPNAME} will be installed in the folder below. To pick another one, click Browse."
!define MUI_DIRECTORYPAGE_TEXT_DESTINATION "Install folder"

!define MUI_FINISHPAGE_TITLE        "${APPNAME} is ready"
!define MUI_FINISHPAGE_TEXT         "${APPNAME} is installed. You can open audio files with it from File Explorer, or start it from the Start menu."
!define MUI_FINISHPAGE_RUN          "$INSTDIR\${APPEXE}"
!define MUI_FINISHPAGE_RUN_TEXT     "Launch ${APPNAME}"
!define MUI_FINISHPAGE_LINK         "github.com/chwair/kanae"
!define MUI_FINISHPAGE_LINK_LOCATION "https://github.com/chwair/kanae"
!define MUI_FINISHPAGE_NOREBOOTSUPPORT

; mui's colors only reach its own pages, so each page recolors the native
; controls on it as it is shown
!define MUI_PAGE_CUSTOMFUNCTION_SHOW WelcomePageShow
!insertmacro MUI_PAGE_WELCOME
!define MUI_PAGE_CUSTOMFUNCTION_SHOW DirectoryPageShow
!insertmacro MUI_PAGE_DIRECTORY
Page custom OptionsPage
!define MUI_PAGE_CUSTOMFUNCTION_SHOW InstFilesPageShow
!insertmacro MUI_PAGE_INSTFILES
!define MUI_PAGE_CUSTOMFUNCTION_SHOW FinishPageShow
!insertmacro MUI_PAGE_FINISH

!define MUI_UNCONFIRMPAGE_TEXT_TOP  "${APPNAME} will be removed from the folder below. Your library, settings and caches are left alone."
!define MUI_PAGE_CUSTOMFUNCTION_SHOW un.DirectoryPageShow
!insertmacro MUI_UNPAGE_CONFIRM
!define MUI_PAGE_CUSTOMFUNCTION_SHOW un.InstFilesPageShow
!insertmacro MUI_UNPAGE_INSTFILES

!define MUI_CUSTOMFUNCTION_GUIINIT   DarkFrame
!define MUI_CUSTOMFUNCTION_UNGUIINIT un.DarkFrame

!insertmacro MUI_LANGUAGE "English"

; theme
; windows draws themed controls in light colors whatever SetCtlColors says, so
; buttons get the system's dark theme and the controls it has none for (check
; box, group box, progress bar) lose their theme and are colored by hand.
!macro _DarkTheme HWND THEME
  System::Call 'uxtheme::SetWindowTheme(p ${HWND}, w "${THEME}", p 0)'
!macroend

!macro _Unthemed HWND
  System::Call 'uxtheme::SetWindowTheme(p ${HWND}, w "", w "")'
!macroend

; $R0 holds the inner dialog. statics are drawn transparent so they sit on the
; dialog's own background.
!macro _DarkStatic ID
  GetDlgItem $R1 $R0 ${ID}
  SetCtlColors $R1 "${CLR_TEXT}" transparent
!macroend

!macro _DarkButton PARENT ID
  GetDlgItem $R1 ${PARENT} ${ID}
  !insertmacro _DarkTheme $R1 "DarkMode_Explorer"
  ; the corners around the rounded button are painted with this, white by default
  SetCtlColors $R1 "${CLR_TEXT}" "${CLR_BG}"
!macroend

!macro _DarkPage TYPE
Function ${TYPE}DirectoryPageShow
  FindWindow $R0 "#32770" "" $HWNDPARENT
  SetCtlColors $R0 "${CLR_TEXT}" "${CLR_BG}"
  !insertmacro _DarkStatic 1006  ; blurb
  !insertmacro _DarkStatic 1023  ; space required
  !insertmacro _DarkStatic 1024  ; space available
  ; the group box's frame can't be recolored, and the blurb already says what the box is for
  GetDlgItem $R1 $R0 1020
  ShowWindow $R1 ${SW_HIDE}
  GetDlgItem $R1 $R0 1019        ; the path edit box
  !insertmacro _DarkTheme $R1 "DarkMode_CFD"
  SetCtlColors $R1 "${CLR_TEXT}" "${CLR_SURFACE}"
  !insertmacro _DarkButton $R0 1001  ; browse
FunctionEnd

Function ${TYPE}InstFilesPageShow
  FindWindow $R0 "#32770" "" $HWNDPARENT
  SetCtlColors $R0 "${CLR_TEXT}" "${CLR_BG}"
  ; the status line changes text constantly, and a transparent static never
  ; erases the old text, so it gets a solid background
  GetDlgItem $R1 $R0 1006
  SetCtlColors $R1 "${CLR_TEXT}" "${CLR_BG}"
  ; progress bar as a thin accent line on the raised surface color
  GetDlgItem $R1 $R0 1004
  !insertmacro _Unthemed $R1
  SendMessage $R1 0x0409 0 0x${CLR_ACCENT}
  SendMessage $R1 0x2001 0 0x${CLR_SURF2}
  GetDlgItem $R1 $R0 1016        ; details list
  !insertmacro _DarkTheme $R1 "DarkMode_Explorer"
  !insertmacro _DarkButton $R0 1027  ; show details
FunctionEnd
!macroend

!insertmacro _DarkPage ""
!insertmacro _DarkPage "un."

; artwork drawn for each display scale by scripts/installer-art.py. mui would
; stretch a single bitmap with a blocky nearest-pixel blit, so the one made for
; the scale in use is shown at its own size instead.
Var ArtScale

!macro _ArtCase SCALE
  ${If} $ArtScale == ${SCALE}
    File "/oname=$PLUGINSDIR\welcome.bmp" "${ROOT}\assets\installer\welcome-${SCALE}.bmp"
    File "/oname=$PLUGINSDIR\header.bmp"  "${ROOT}\assets\installer\header-${SCALE}.bmp"
  ${EndIf}
!macroend

!macro _ExtractArt
  InitPluginsDir
  ; the scale the header slot was laid out at (150 px wide at 100%), which also
  ; covers the dialog font's effect on dialog units
  GetDlgItem $R1 $HWNDPARENT 1046
  System::Call '*(i, i, i, i) p .R2'
  System::Call 'user32::GetClientRect(p R1, p R2)'
  System::Call '*$R2(i, i, i .R1, i)'
  System::Free $R2
  IntOp $R1 $R1 * 100
  IntOp $R1 $R1 / 150
  ; nearest of the drawn scales
  ${If} $R1 < 113
    StrCpy $ArtScale 100
  ${ElseIf} $R1 < 138
    StrCpy $ArtScale 125
  ${ElseIf} $R1 < 163
    StrCpy $ArtScale 150
  ${ElseIf} $R1 < 188
    StrCpy $ArtScale 175
  ${ElseIf} $R1 < 225
    StrCpy $ArtScale 200
  ${ElseIf} $R1 < 275
    StrCpy $ArtScale 250
  ${Else}
    StrCpy $ArtScale 300
  ${EndIf}
  !insertmacro _ArtCase 100
  !insertmacro _ArtCase 125
  !insertmacro _ArtCase 150
  !insertmacro _ArtCase 175
  !insertmacro _ArtCase 200
  !insertmacro _ArtCase 250
  !insertmacro _ArtCase 300
!macroend

; STM_SETIMAGE with IMAGE_BITMAP; the static sizes itself to the bitmap
!macro _SetArt CTRL FILE
  System::Call 'user32::LoadImageW(p 0, w "${FILE}", i 0, i 0, i 0, i 0x10) p .R1'
  SendMessage ${CTRL} 0x172 0 $R1
!macroend

; mui shows the welcome/finish separator (1045) again on every visit
!macro _HideWelcomeLine
  GetDlgItem $R1 $HWNDPARENT 1045
  ShowWindow $R1 ${SW_HIDE}
!macroend

; welcome/finish titles in a modest semibold, like the app's headings
!macro _TitleFont HWND
  CreateFont $R1 "Segoe UI Semibold" 12 600
  SendMessage ${HWND} ${WM_SETFONT} $R1 0
!macroend

Function WelcomePageShow
  !insertmacro _HideWelcomeLine
  !insertmacro _TitleFont $mui.WelcomePage.Title
  !insertmacro _SetArt $mui.WelcomePage.Image "$PLUGINSDIR\welcome.bmp"
FunctionEnd

; windows paints a check box in the system accent color whatever the theme, so
; the real one is hidden (mui still reads its state) and stands in as a glyph
; box from segoe mdl2 assets plus a label, both in the app's text color
Var RunBox
Var RunLabel

!define GLYPH_UNCHECKED "${U+E739}"
!define GLYPH_CHECKED   "${U+E73A}"

Function FinishPageShow
  !insertmacro _HideWelcomeLine
  !insertmacro _TitleFont $mui.FinishPage.Title
  !insertmacro _SetArt $mui.FinishPage.Image "$PLUGINSDIR\welcome.bmp"
  ${NSD_GetText} $mui.FinishPage.Run $R2
  ; check box position in page coordinates: $R4,$R5 to $R6,$R7
  System::Call '*(i, i, i, i) p .R3'
  System::Call 'user32::GetWindowRect(p $mui.FinishPage.Run, p R3)'
  System::Call 'user32::MapWindowPoints(p 0, p $mui.FinishPage, p R3, i 2)'
  System::Call '*$R3(i .R4, i .R5, i .R6, i .R7)'
  System::Free $R3
  ShowWindow $mui.FinishPage.Run ${SW_HIDE}
  IntOp $R8 $R7 - $R5
  IntOp $R8 $R8 + 4
  IntOp $R5 $R5 - 2

  nsDialogs::CreateControl STATIC ${WS_CHILD}|${WS_VISIBLE}|${SS_NOTIFY}|${SS_CENTERIMAGE} 0 $R4 $R5 $R8 $R8 ""
  Pop $RunBox
  CreateFont $R1 "Segoe MDL2 Assets" 11 400
  SendMessage $RunBox ${WM_SETFONT} $R1 1
  SetCtlColors $RunBox "${CLR_TEXT}" transparent
  ${NSD_OnClick} $RunBox FinishRunToggle

  IntOp $R3 $R4 + $R8
  IntOp $R3 $R3 + 4
  IntOp $R9 $R6 - $R3
  nsDialogs::CreateControl STATIC ${WS_CHILD}|${WS_VISIBLE}|${SS_NOTIFY}|${SS_CENTERIMAGE} 0 $R3 $R5 $R9 $R8 $R2
  Pop $RunLabel
  SendMessage $mui.FinishPage.Run ${WM_GETFONT} 0 0 $R1
  SendMessage $RunLabel ${WM_SETFONT} $R1 1
  SetCtlColors $RunLabel "${CLR_TEXT}" transparent
  ${NSD_OnClick} $RunLabel FinishRunToggle

  Call FinishRunShowState
FunctionEnd

Function FinishRunShowState
  ${NSD_GetState} $mui.FinishPage.Run $R1
  ${If} $R1 == ${BST_CHECKED}
    ${NSD_SetText} $RunBox "${GLYPH_CHECKED}"
  ${Else}
    ${NSD_SetText} $RunBox "${GLYPH_UNCHECKED}"
  ${EndIf}
FunctionEnd

Function FinishRunToggle
  Pop $R1
  ${NSD_GetState} $mui.FinishPage.Run $R1
  ${If} $R1 == ${BST_CHECKED}
    ${NSD_Uncheck} $mui.FinishPage.Run
  ${Else}
    ${NSD_Check} $mui.FinishPage.Run
  ${EndIf}
  Call FinishRunShowState
FunctionEnd

; desktop shortcut and explorer integration, drawn with the same glyph check
; boxes as the finish page. both are on unless unticked (or for a silent install)
Var OptDesktop
Var OptAssoc
Var OptDesktopBox
Var OptAssocBox

Function .onInit
  StrCpy $OptDesktop 1
  StrCpy $OptAssoc 1
FunctionEnd

!macro _OptionRow Y TEXT BOXVAR HANDLER
  ${NSD_CreateLabel} 0 ${Y} 14u 12u ""
  Pop ${BOXVAR}
  ${NSD_AddStyle} ${BOXVAR} ${SS_CENTERIMAGE}
  CreateFont $R1 "Segoe MDL2 Assets" 11 400
  SendMessage ${BOXVAR} ${WM_SETFONT} $R1 1
  SetCtlColors ${BOXVAR} "${CLR_TEXT}" transparent
  ${NSD_OnClick} ${BOXVAR} ${HANDLER}
  ${NSD_CreateLabel} 16u ${Y} 280u 12u "${TEXT}"
  Pop $R2
  ${NSD_AddStyle} $R2 ${SS_CENTERIMAGE}
  SetCtlColors $R2 "${CLR_TEXT}" transparent
  ${NSD_OnClick} $R2 ${HANDLER}
!macroend

Function OptionsPage
  !insertmacro MUI_HEADER_TEXT "Choose Options" "Choose what else the installer sets up."
  nsDialogs::Create 1018
  Pop $R0
  ${If} $R0 == error
    Abort
  ${EndIf}
  SetCtlColors $R0 "${CLR_TEXT}" "${CLR_BG}"
  !insertmacro _OptionRow 8u "Create a desktop shortcut" $OptDesktopBox DesktopToggle
  !insertmacro _OptionRow 30u "Open audio files with Kanae from File Explorer" $OptAssocBox AssocToggle
  ${NSD_CreateLabel} 16u 44u 280u 12u "Adds Kanae to Open with for the formats it plays."
  Pop $R2
  SetCtlColors $R2 "${CLR_TEXT2}" transparent
  Call OptionsShowState
  nsDialogs::Show
FunctionEnd

Function OptionsShowState
  ${If} $OptDesktop == 1
    ${NSD_SetText} $OptDesktopBox "${GLYPH_CHECKED}"
  ${Else}
    ${NSD_SetText} $OptDesktopBox "${GLYPH_UNCHECKED}"
  ${EndIf}
  ${If} $OptAssoc == 1
    ${NSD_SetText} $OptAssocBox "${GLYPH_CHECKED}"
  ${Else}
    ${NSD_SetText} $OptAssocBox "${GLYPH_UNCHECKED}"
  ${EndIf}
FunctionEnd

Function DesktopToggle
  Pop $R1
  IntOp $OptDesktop $OptDesktop ^ 1
  Call OptionsShowState
FunctionEnd

Function AssocToggle
  Pop $R1
  IntOp $OptAssoc $OptAssoc ^ 1
  Call OptionsShowState
FunctionEnd

; the outer frame: dark title bar and buttons, and the separator lines hidden,
; since the app draws no etched borders anywhere
!macro _DarkFrame
  SetCtlColors $HWNDPARENT "${CLR_TEXT}" "${CLR_BG}"
  ; DWMWA_USE_IMMERSIVE_DARK_MODE, then the windows 11 caption, border and text colors (bgr)
  System::Call 'dwmapi::DwmSetWindowAttribute(p $HWNDPARENT, i 20, *i 1, i 4)'
  System::Call 'dwmapi::DwmSetWindowAttribute(p $HWNDPARENT, i 35, *i 0x${CLR_BG}, i 4)'
  System::Call 'dwmapi::DwmSetWindowAttribute(p $HWNDPARENT, i 34, *i 0x${CLR_BORDER}, i 4)'
  System::Call 'dwmapi::DwmSetWindowAttribute(p $HWNDPARENT, i 36, *i 0x${CLR_TEXT}, i 4)'
  !insertmacro _DarkButton $HWNDPARENT 1  ; next / install
  !insertmacro _DarkButton $HWNDPARENT 2  ; cancel
  !insertmacro _DarkButton $HWNDPARENT 3  ; back
  GetDlgItem $R0 $HWNDPARENT 1035  ; line above the buttons
  ShowWindow $R0 ${SW_HIDE}
  GetDlgItem $R0 $HWNDPARENT 1036  ; line under the header
  ShowWindow $R0 ${SW_HIDE}
  !insertmacro _ExtractArt
  GetDlgItem $R0 $HWNDPARENT 1046  ; header image
  !insertmacro _SetArt $R0 "$PLUGINSDIR\header.bmp"
  GetDlgItem $R0 $HWNDPARENT 1256  ; branding text
  SetCtlColors $R0 "${CLR_TEXT2}" "${CLR_BG}"
!macroend

Function DarkFrame
  !insertmacro _DarkFrame
FunctionEnd

Function un.DarkFrame
  !insertmacro _DarkFrame
FunctionEnd

; user PATH (hybrid only)
; the hybrid build runs as a tui from a terminal, so the install dir goes on the per-user
; PATH (HKCU\Environment, never the machine-wide one) to make "kanae" work from cmd/powershell.
; the gui-only build relies on App Paths alone. the installer elevates, so HKCU is that of
; the elevated account, which may differ from the logged-in user under over-the-shoulder elevation.
!if "${VARIANT}" == "hybrid"

!include "WordFunc.nsh"
!insertmacro WordAdd
!insertmacro un.WordAdd

!define ENVREG "Environment"

; reads the existing user PATH into $0, using $2, $3 and $4 as scratch. nsis strings are capped
; at 1024 chars and ReadRegStr reports "no such value" and "value too long for the buffer" the
; same way (error flag set, $0 empty), so enumerate the key first to tell a missing Path value
; from an oversized one; if a Path value exists but the read failed, leave it completely untouched.
!macro _ReadUserPath
  StrCpy $3 0
  StrCpy $4 "0"           ; becomes "1" if a Path value exists in the key
  enum_loop:
    ClearErrors
    EnumRegValue $2 HKCU "${ENVREG}" $3
    IfErrors enum_done
    StrCmp $2 "" enum_done
    IntOp $3 $3 + 1
    StrCmp $2 "Path" 0 enum_loop
    StrCpy $4 "1"
  enum_done:

  ClearErrors
  ReadRegStr $0 HKCU "${ENVREG}" "Path"
  IfErrors 0 read_ok
    StrCmp $4 "1" 0 +3
      DetailPrint "User PATH is too long for this installer to edit; leaving it unchanged."
      Return
    StrCpy $0 ""          ; genuinely absent, safe to create
    Goto lenok
  read_ok:
  ; a value sitting at the buffer limit was probably silently truncated
  StrLen $2 $0
  IntCmp $2 1000 0 lenok 0
    DetailPrint "User PATH is too long for this installer to edit; leaving it unchanged."
    Return
  lenok:
!macroend

; $1 holds the full new PATH: the old value with one entry added or removed,
; never a value built from scratch
!macro _WriteUserPath MSG
  DetailPrint "${MSG}"
  WriteRegExpandStr HKCU "${ENVREG}" "Path" "$1"
  ; tell already-running shells and explorer to reread the environment
  SendMessage ${HWND_BROADCAST} ${WM_SETTINGCHANGE} 0 "STR:Environment" /TIMEOUT=5000
!macroend

Function AddToUserPath
  !insertmacro _ReadUserPath
  StrCmp $0 "" 0 append
    ; no user PATH exists yet, so the install dir becomes the whole value
    StrCpy $1 "$INSTDIR"
    Goto commit
  append:
    ; appends to what's already there; on a reinstall the entry is already
    ; present, so WordAdd hands back the current PATH untouched
    ${WordAdd} "$0" ";" "+$INSTDIR" $1
    ; adding can only ever grow the value, so a shorter result means something
    ; went wrong and writing it back would drop entries
    StrLen $2 $0
    StrLen $3 $1
    IntCmp $3 $2 commit done commit
  commit:
  ; nothing to write when the entry was already there
  StrCmp $1 $0 done
  !insertmacro _WriteUserPath "Adding $INSTDIR to the user PATH"
  done:
FunctionEnd

Function un.RemoveFromUserPath
  !insertmacro _ReadUserPath
  StrCmp $0 "" done
  ${un.WordAdd} "$0" ";" "-$INSTDIR" $1
  ; nothing to write when the entry was already gone
  StrCmp $1 $0 done
  !insertmacro _WriteUserPath "Removing $INSTDIR from the user PATH"
  done:
FunctionEnd

!endif

; install
Section "Kanae" SecMain
  SectionIn RO  ; required section

!ifdef PREVIEW
  ; a preview build only walks through the pages, it installs nothing
  StrCpy $0 0
  preview_loop:
    IntOp $0 $0 + 1
    DetailPrint "Extracting file $0"
    Sleep 150
    IntCmp $0 30 0 preview_loop
  Return
!endif

  ; upgrade path: clear out any previous install first so stale qt dlls and
  ; qml plugins from an older version can't be loaded by the new binary.
  ; user data is untouched (kanae keeps caches/config under %APPDATA%).
  IfFileExists "$INSTDIR\${APPEXE}" 0 +2
    RMDir /r "$INSTDIR"

  SetOutPath "$INSTDIR"
  File /r "${ROOT}\dist\*"

  ; registry: install path + add/remove programs entry
  WriteRegStr   HKLM "${REGKEY}"     "InstallDir"          "$INSTDIR"
  WriteRegStr   HKLM "${UNINSTREG}"  "DisplayName"         "${APPNAME}"
  WriteRegStr   HKLM "${UNINSTREG}"  "DisplayVersion"      "${VERSION}"
  WriteRegStr   HKLM "${UNINSTREG}"  "DisplayIcon"         "$INSTDIR\${APPEXE}"
  WriteRegStr   HKLM "${UNINSTREG}"  "Publisher"           "Kanae"
  WriteRegStr   HKLM "${UNINSTREG}"  "URLInfoAbout"        "https://github.com/chwair/kanae"
  WriteRegStr   HKLM "${UNINSTREG}"  "UninstallString"     '"$INSTDIR\Uninstall.exe"'
  WriteRegStr   HKLM "${UNINSTREG}"  "QuietUninstallString" '"$INSTDIR\Uninstall.exe" /S'
  WriteRegStr   HKLM "${UNINSTREG}"  "InstallLocation"     "$INSTDIR"
  WriteRegDWORD HKLM "${UNINSTREG}"  "NoModify"            1
  WriteRegDWORD HKLM "${UNINSTREG}"  "NoRepair"            1

  ; App Paths: lets "kanae" work from win+r and the shell's path lookup
  WriteRegStr HKLM "${APPPATHS}" ""     "$INSTDIR\${APPEXE}"
  WriteRegStr HKLM "${APPPATHS}" "Path" "$INSTDIR"

  ; PATH: lets "kanae" work from cmd/powershell, where the hybrid build's tui is
!if "${VARIANT}" == "hybrid"
  Call AddToUserPath
!endif

  ; the file type kanae hands to windows, and the verb used to launch it.
  WriteRegStr HKLM "Software\Classes\${PROGID}" ""                 "Audio File"
  WriteRegStr HKLM "Software\Classes\${PROGID}" "FriendlyTypeName" "Audio File"
  WriteRegStr HKLM "Software\Classes\${PROGID}" "AppUserModelID"   "${AUMID}"
  WriteRegStr HKLM "Software\Classes\${PROGID}\DefaultIcon"        "" "$INSTDIR\${APPEXE},0"
  WriteRegStr HKLM "Software\Classes\${PROGID}\shell\open\command" "" '"$INSTDIR\${APPEXE}" "%1"'

  ; the application itself, which is what puts kanae in the "Open with" list.
  WriteRegStr HKLM "Software\Classes\Applications\${APPEXE}" "FriendlyAppName" "${APPNAME}"
  WriteRegStr HKLM "Software\Classes\Applications\${APPEXE}" "AppUserModelID"  "${AUMID}"
  WriteRegStr HKLM "Software\Classes\Applications\${APPEXE}\DefaultIcon"        "" "$INSTDIR\${APPEXE},0"
  WriteRegStr HKLM "Software\Classes\Applications\${APPEXE}\shell\open\command" "" '"$INSTDIR\${APPEXE}" "%1"'

  ; Capabilities + RegisteredApplications is what settings > default apps reads.
  WriteRegStr HKLM "${REGKEY}\Capabilities" "ApplicationName"        "${APPNAME}"
  WriteRegStr HKLM "${REGKEY}\Capabilities" "ApplicationDescription" "A music player."
  WriteRegStr HKLM "${REGKEY}\Capabilities" "ApplicationIcon"        "$INSTDIR\${APPEXE},0"
  WriteRegStr HKLM "Software\RegisteredApplications" "${APPNAME}" "${REGKEY}\Capabilities"

  ; start from a clean type list, so an upgrade drops types kanae no longer offers
  DeleteRegKey HKLM "Software\Classes\Applications\${APPEXE}\SupportedTypes"
  DeleteRegKey HKLM "${REGKEY}\Capabilities\FileAssociations"
  !insertmacro ForEachDroppedExt UnregisterExt
  ${If} $OptAssoc == 1
    DeleteRegValue HKLM "Software\Classes\Applications\${APPEXE}" "NoOpenWith"
    !insertmacro ForEachAudioExt RegisterExt
  ${Else}
    ; without a type list the app key would offer kanae for every file, so hide it
    WriteRegStr HKLM "Software\Classes\Applications\${APPEXE}" "NoOpenWith" ""
    !insertmacro ForEachAudioExt UnregisterExt
  ${EndIf}

  ; "open with > choose another app" on a loose copy of kanae.exe leaves a
  ; per-user Applications key whose command shadows the one above and starts
  ; that old copy instead; only removed when it points somewhere else
  ReadRegStr $0 HKCU "Software\Classes\Applications\${APPEXE}\shell\open\command" ""
  StrCmp $0 "" stale_done
  StrCmp $0 '"$INSTDIR\${APPEXE}" "%1"' stale_done
    DeleteRegKey HKCU "Software\Classes\Applications\${APPEXE}"
  stale_done:

  ; tell the shell the association data changed, so it picks this up without a
  ; sign-out (SHCNE_ASSOCCHANGED, SHCNF_IDLIST)
  System::Call 'shell32::SHChangeNotify(i 0x08000000, i 0, i 0, i 0)'

  ; installed size, shown in add/remove programs.
  ${GetSize} "$INSTDIR" "/S=0K" $0 $1 $2
  IntFmt $0 "0x%08X" $0
  WriteRegDWORD HKLM "${UNINSTREG}" "EstimatedSize" $0

  ; shortcuts
  CreateDirectory "$SMPROGRAMS\${APPNAME}"
  CreateShortcut  "$SMPROGRAMS\${APPNAME}\${APPNAME}.lnk" "$INSTDIR\${APPEXE}"
  ${If} $OptDesktop == 1
    CreateShortcut "$DESKTOP\${APPNAME}.lnk" "$INSTDIR\${APPEXE}"
  ${Else}
    Delete "$DESKTOP\${APPNAME}.lnk"
  ${EndIf}

  WriteUninstaller "$INSTDIR\Uninstall.exe"
SectionEnd

; uninstall
Section "Uninstall"
  Delete "$SMPROGRAMS\${APPNAME}\${APPNAME}.lnk"
  RMDir  "$SMPROGRAMS\${APPNAME}"
  Delete "$DESKTOP\${APPNAME}.lnk"

!if "${VARIANT}" == "hybrid"
  Call un.RemoveFromUserPath
!endif

  RMDir /r "$INSTDIR"

  !insertmacro ForEachAudioExt UnregisterExt
  !insertmacro ForEachDroppedExt UnregisterExt
  DeleteRegValue HKLM "Software\RegisteredApplications" "${APPNAME}"
  DeleteRegKey HKLM "Software\Classes\${PROGID}"
  DeleteRegKey HKLM "Software\Classes\Applications\${APPEXE}"
  DeleteRegKey HKLM "${APPPATHS}"
  DeleteRegKey HKLM "${UNINSTREG}"
  DeleteRegKey HKLM "${REGKEY}"

  System::Call 'shell32::SHChangeNotify(i 0x08000000, i 0, i 0, i 0)'
SectionEnd
