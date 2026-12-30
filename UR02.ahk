#Requires AutoHotkey v2.0
#SingleInstance Force
#UseHook
#NoTrayIcon
Persistent

; =====================================================================
;  UR02WIN — control the Windows desktop with a Ugoos UR02 Bluetooth remote
;
;  Run with AutoHotkey64_UIA.exe (UI Access) — the installer and the autostart
;  shortcut do this. The focus frame (UR02-highlight.ahk) is started automatically.
;  Only this file is meant to be started; UR02-highlight.ahk is its helper.
;  Settings and log: %APPDATA%\UR02.
; =====================================================================

; ---------------------------- TUNABLES -------------------------------
MOUSE_TIMEOUT_MS := 750      ; how long "mouse mode" lasts after the last air-mouse movement
KODI_EXE         := ["kodi.exe"]   ; programs that get the Kodi profile (see KodiActions)
USE_UI_ACCESS    := true     ; relaunch with UI Access if started without it

HOLD_DELAY_MS    := 500      ; hold OK/arrows: delay before auto-repeat starts
HOLD_RATE_MS     := 33       ; hold: key auto-repeat interval
WHEEL_RATE_MS    := 100      ; hold wheel / rocker actions: repeat interval
HOLD_SAFETY_MS   := 5000     ; no "release" from the remote for this long → release the key ourselves

KILL_EXE         := "kodi.exe"
LONG_CLOSE_MS    := 1000     ; Power held this long → Alt+F4 (in Kodi: force-close the process)
DOUBLE_MS        := 350      ; Power: after release wait this long for a second press (×2 = exit), otherwise Escape
LONG_BEEP        := false    ; short beep when a long Power press fires
KODI_CLOSE_WAIT_MS := 5000   ; Kodi still running this long after a double Power → force-close

AUTO_DESKTOP_FOCUS := true   ; a window closed and focus went nowhere / to the taskbar → move it to the desktop icons
REMOTE_ACTIVE_MS := 1800000  ; automatic focus fixes run only this long after the last remote press,
                             ; and never once another keyboard / mouse has been used since (5.0)
MOUSE_DRIFT_MIN  := 2        ; remote air-mouse moves smaller than this (|dx|+|dy|) do not count as "mouse mode"
TRAY_POPUP_TTL_MS := 300000  ; OK on a tray icon: how long Home keeps checking for the popup it opened

PASS_DELAY_MS    := 50       ; media keys NOT from the remote are passed on after this delay

REMOTE_VID := 0x0508         ; Ugoos UR02 (1288)
REMOTE_PID := 0x1980         ; (6528)

CFG_DIR        := A_AppData "\UR02"
INI_FILE       := CFG_DIR "\UR02.ini"
LOG_FILE       := CFG_DIR "\UR02-debug.log"
CAPTURE_REQUEST := CFG_DIR "\UR02-capture.request"
HIGHLIGHT_FILE := A_ScriptDir "\UR02-highlight.ahk"   ; focus frame — started and stopped together with this script
ICON_FILE      := A_ScriptDir "\ur02.ico"
MAP_FILE       := A_ScriptDir "\remote-map.png"         ; remote picture for the settings window
AUTOSTART_LNK  := A_Startup "\UR02.lnk"
VERSION        := IniRead(A_ScriptDir "\release.ini", "UR02", "Version", "?")
OLD_START      := VerCompare(A_OSVersion, "10.0.18362") < 0   ; Windows 10 before 1903: Start = ShellExperienceHost

; ------------------------- RELAUNCH WITH UI ACCESS ---------------------
if USE_UI_ACCESS && !InStr(A_AhkPath, "_UIA") {
    try {
        Run('*UIAccess "' A_ScriptFullPath '"')
        ExitApp()
    }
    ; UI Access not available (AutoHotkey not installed for all users) — run without it
}

; ------------------------------- STATE ---------------------------------
FirstRun        := !FileExist(INI_FILE)
try DirCreate(CFG_DIR)
if FirstRun || IniRead(INI_FILE, "main", "version", "") != VERSION
    try IniWrite(VERSION, INI_FILE, "main", "version")
DEBUG           := IniRead(INI_FILE, "main", "debug", "0") = "1"
DebugLines      := []
LogPending      := []
CapturePending  := []
CapturePath     := ""
LogWriteError   := ""
DevCache        := Map()
MouseModeOn     := false
LastRemoteMouse := 0
LastRemotePress := 0         ; last button press on the remote
LastForeignInput := 0        ; last input from any other keyboard / mouse
DriftSince      := 0         ; air-mouse diagnostics: continuous movement without a button press
DriftLast       := 0
DriftX          := 0
DriftY          := 0
DriftLogged     := 0
TrayActivation  := 0         ; OK on a tray icon: {origin, tick, popups} — see TrayPopupOpen()
LastStation     := 0
LastCarouselTick := 0        ; last Home (carousel) press — its own focus changes are not intercepted
LastFg          := 0         ; last foreground window (to detect "window closed")
ZeroFgSince     := 0         ; since when there is no foreground window at all
LastApp         := 0         ; last two app windows — for focus recovery "back where it came from"
PrevApp         := 0
Stations        := ["Desktop", "Taskbar", "Tray"]
DownUsage       := 0         ; remote button currently held down
DownTick        := 0
Held            := ""        ; what is being held: {kind: "key"|"action", what, start}
RemoteTick      := Map()     ; usage → time of the last press on the remote
KeyState        := Map()     ; state of intercepted media keys (see "remote-only suppression")
PowerPending    := false     ; Power released, waiting for a second press (DOUBLE_MS)
PowerSkipRelease := false    ; Power release already handled (double or long press)
HighlightPid    := 0
TrayHwnd        := 0
HomePending     := false
HomeFromMenu    := false
HomeFromTray    := false
TrayMenuAt      := 0
TrayMenuFromOverflow := false
OverflowMenuIcon := 0
TrayMenuOwner   := 0
TraySurface     := 0
TrayFocusCallback := 0
MenuPending     := false
FocusReturn     := 0
ForeignInputAt  := Map()
SettingsGui     := ""

; Assignable colored buttons: usage → {key in INI, label key in strings}
ColorButtons := Map(
    0x0196, {ini: "red",    label: "row_red"},      ; red    (globe / "Browser")
    0x0221, {ini: "purple", label: "row_purple"},   ; purple (magnifier / "Search")
    0x0183, {ini: "green",  label: "row_green"}     ; green  (note / "Music")
)
AppPath   := Map()
MouseLeft := "start"         ; mouse mode ←: "start" | "back" | "none"
RockerMode := "volume"       ; black volume rocker: "volume" | "pages" | "wheel"
LoadConfig()

; ------------------------------ STRINGS --------------------------------
; [English, Russian] — chosen by the Windows UI language
LangIdx := LangIndex()
S := Map(
    "title",        ["UR02WIN {1} — Button settings", "UR02WIN {1} — Настройка клавиш"],
    "tray_tip",     ["UR02WIN {1} — remote control", "UR02WIN {1} — пульт"],
    "tray_settings",["Button settings", "Настройка клавиш"],
    "tray_autostart",["Start with Windows", "Автозапуск"],
    "tray_debug",   ["Debug log", "Отладка"],
    "tray_openlog", ["Open log", "Открыть лог"],
    "log_error",    ["Unable to open the UR02WIN log.", "Не удалось открыть журнал UR02WIN."],
    "row_power",    ["Power (red): press — Esc, double click — close window, hold (1+ sec) — close window; on the desktop — PC shutdown menu",
                     "Питание (красная): нажатие — Esc, двойной клик — закрыть окно, удержание (1+ сек) — закрыть окно, на рабочем столе — меню выключения ПК"],
    "row_airmouse", ["Air mouse on / off", "Аэромышь вкл / выкл"],
    "row_mute",     ["Mute (Windows)", "Без звука (Windows)"],
    "row_bksp",     ["Backspace (Windows)", "Backspace (Windows)"],
    "row_dpad",     ["Remote mode: arrows and Enter; hold = the key is held down (auto-repeat, long press in apps)",
                     "Режим пульта: стрелки и Enter; удержание — как зажатая клавиша (автоповтор, долгое нажатие в программах)"],
    "row_dpad2",    ["Mouse mode: OK = left click, up/down = mouse wheel, right = right click, left =", "Режим мыши: ОК — ЛКМ, вверх/вниз — колесо мыши, вправо — ПКМ, влево —"],
    "left_start",   ["Start menu", "меню Пуск"],
    "left_back",    ["Back", "Назад"],
    "left_none",    ["Nothing", "ничего"],
    "row_back",     ["Browser Back (Windows media “Back”)", "Browser Back («Назад» Windows media)"],
    "row_menu",     ["Context menu.", "Контекстное меню."],
    "row_menu_hold1",["Hold to open or close the", "Удержание открывает или закрывает"],
    "row_menu_hold2",["Windows touch keyboard", "клавиатуру Windows"],
    "row_menu_hold3",[".", "."],
    "row_home",     ["Home: desktop → taskbar → tray. Hold to switch windows.", "Домик: рабочий стол → панель задач → трей. Удержание — выбор окна."],
    "row_vol",      ["Black rocker:", "Чёрная качель:"],
    "rocker_volume",["Volume Up / Down", "Громкость + / −"],
    "rocker_pages", ["PgUp / PgDn", "PgUp / PgDn"],
    "rocker_wheel", ["Mouse Wheel Up / Down", "Колесо мыши вверх / вниз"],
    "row_mic",      ["This button sends nothing to Windows; it cannot be reassigned or used.", "Кнопка ничего не передаёт в Windows, переназначить или использовать нельзя."],
    "row_rocker",   ["Grey rocker: free; teach it the IR volume commands of your TV or receiver.", "Серая качель: свободна; обучите её ИК-командам громкости телевизора или ресивера."],
    "row_red",      ["Red:", "Красная:"],
    "row_purple",   ["Purple:", "Фиолетовая:"],
    "row_prevnext", ["Previous / next track (Windows media)", "Предыдущий / следующий трек (Windows media)"],
    "row_play",     ["Play / pause (Windows media)", "Пауза / воспроизведение (Windows media)"],
    "row_green",    ["Green:", "Зелёная:"],
    "browse",       ["Browse…", "Обзор…"],
    "clear_tip",    ["Clear", "Очистить"],
    "not_assigned", ["(not assigned)", "(не назначено)"],
    "close",        ["Close", "Закрыть"],
    "pick_title",   ["Choose a program or a shortcut", "Выберите программу или ярлык"],
    "pick_filter",  ["Programs and shortcuts (*.exe; *.lnk)", "Программы и ярлыки (*.exe; *.lnk)"],
    "not_found",    ["File not found:`n{1}", "Файл не найден:`n{1}"],
    "kill_failed",  ["Could not close {1}", "Не удалось закрыть {1}"],
    "help",         ["<b>Buttons</b> <n>12</n> <n>13</n> <n>16</n> can be assigned to any program — an .exe or .lnk file. If it is already open, the button switches to it; an unassigned button opens this window.`n<b>Grey Power button</b>: teach it the IR power command of your TV or receiver; otherwise it duplicates the red one — it sends the same command to Windows and cannot be reassigned.`n<b>Home</b>: on the desktop — move between the desktop, taskbar and tray panels. Menu ☰ opens the context menu. Home or Power returns to the shortcut from a context menu.`n<b>Kodi</b> (detected by its process) has its own profile: in mouse mode “right” opens the context menu and “left” is “Back”. Home returns to the main window and simply exits information and context dialogs. Power: double click — normal Kodi exit, hold — kill the process, even if hung.`nBy default UR02WIN starts with Windows (to turn this off, right-click the tray icon and uncheck “Start with Windows”) and runs with UI Access, so the buttons also work in administrator windows. Settings and log are kept in %APPDATA%\UR02.",
                     "<b>Кнопки</b> <n>12</n> <n>13</n> <n>16</n> назначаются на любую программу — файлы .exe или .lnk. Если программа открыта, кнопка переключает на неё; без назначения открывает это окно.`n<b>Серая кнопка Power</b>: обучите её ИК-команде включения телевизора или ресивера, иначе она дублирует красную — в Windows передаёт ту же команду, переназначить её нельзя.`n<b>Домик</b>: на рабочем столе — переход между панелями: рабочий стол, панель задач, трей. Меню ☰ вызывает ПКМ. Возврат из ПКМ-меню обратно на ярлык — Домик или Power.`n<b>Kodi</b> (определяется по процессу) имеет свой профиль: в режиме мыши «вправо» — контекстное меню, «влево» — «Назад». Домик возвращает в главное окно, а из информационных и контекстных окон просто выходит. Power: двойной клик — штатный выход из Kodi, удержание — завершение процесса, включая зависший.`nПо умолчанию UR02WIN запускается вместе с Windows (отключить: правый клик по значку в трее → снять галочку «Автозапуск») и работает с UI Access: нажатия срабатывают в том числе в окнах администратора. Настройки и лог хранятся в %APPDATA%\UR02."]
)

; ---------------------------- BUTTON TABLE -----------------------------
; usage → {name, normal, mouse}
; normal — action in normal mode, mouse — in mouse mode (if absent, same as normal).
; An action is a Send string or a function.
; Arrows and Enter are held like a real keyboard (with auto-repeat); the wheel in mouse mode repeats.
;   Back ← (0x0224) is not intercepted: Windows itself turns it into "Back" (everywhere, including Kodi).
;   Grey ⌫ is a plain Backspace from the keyboard part of the remote — not touched.
;   The microphone sends nothing to Windows over Bluetooth.
Actions := Map(
    0x0042, {name: "Up",     normal: "{Up}",      mouse: "{WheelUp}"},
    0x0043, {name: "Down",   normal: "{Down}",    mouse: "{WheelDown}"},
    0x0044, {name: "Left",   normal: "{Left}",    mouse: MouseLeftAction},     ; mouse mode: user's choice
    0x0045, {name: "Right",  normal: "{Right}",   mouse: "{Click Right}"},
    0x0041, {name: "OK",     normal: "{Enter}"},
    0x0040, {name: "Menu",   normal: MenuDown},
    0x0223, {name: "Home",   normal: HomeDown},
    0x0030, {name: "Power",  normal: PowerDown},                          ; ×1 Escape, ×2 exit, hold — Alt+F4 (see POWER)
    0x0196, {name: "Red",    normal: () => LaunchButton(0x0196)},
    0x0221, {name: "Purple", normal: () => LaunchButton(0x0221)},
    0x0183, {name: "Green",  normal: () => LaunchButton(0x0183)},
    0x00E9, {name: "Volume +", normal: () => RockerAction(true)},
    0x00EA, {name: "Volume −", normal: () => RockerAction(false)}
)

; Kodi profile. Mouse mode: the D-pad duplicates working buttons — → = Menu (≡), ← = Back (←), ↑↓ = wheel.
; Buttons not listed here (Power, colored) use the common table above.
KodiActions := Map(
    0x0040, {name: "Menu",   normal: "{AppsKey}"},
    0x0042, {name: "Up",     normal: "{Up}",    mouse: "{WheelUp}"},
    0x0043, {name: "Down",   normal: "{Down}",  mouse: "{WheelDown}"},
    0x0044, {name: "Left",   normal: "{Left}",  mouse: "{Browser_Back}"},
    0x0045, {name: "Right",  normal: "{Right}", mouse: "{AppsKey}"},
    0x0041, {name: "OK",     normal: "{Enter}"},
    0x0223, {name: "Home",   normal: KodiHome, onRelease: true} ; F12 → ActivateWindow(Home), см. KodiHome()
)

; Known codes handled by Windows itself (the script does not touch them)
KnownNames := Map(
    0x0224, "Back ← (native)",
    0x00CD, "Play/Pause (native)",
    0x00B5, "Next track (native)",
    0x00B6, "Previous track (native)",
    0x00E2, "Mute (native)",
    0x009C, "Grey rocker ↑ (unused)",
    0x009D, "Grey rocker ↓ (unused)"
)

; Which keys Windows makes from the remote's buttons (for "remote-only suppression" at the end of the file)
KeyUsages := Map(
    "Launch_Media",   [0x0183],
    "Browser_Home",   [0x0223, 0x0196],
    "Browser_Search", [0x0221],
    "Volume_Up",      [0x00E9],
    "Volume_Down",    [0x00EA]
)

; ------------------------------ RAW INPUT ------------------------------
CoordMode("ToolTip", "Screen")
RawGui := Gui(, "UR02-Main")                     ; hidden; the installer closes UR02 via WM_CLOSE to this window
RawGui.OnEvent("Close", (*) => ExitApp())

OnError(LogUnhandledError)       ; never show a modal error box: it steals focus from the remote (5.0)
TraceInput("Started build=" VERSION " windows=" A_OSVersion " debug=" DEBUG " UIAccess=" (InStr(A_AhkPath, "_UIA") ? 1 : 0)
    " uptime=" (A_TickCount // 1000) "s", true)
CheckCaptureRequest()
SetTimer(CheckCaptureRequest, 250)
SetTimer(FlushLog, 200)

RegisterRaw(0x0C, 0, true)      ; Consumer Control — the main remote buttons
RegisterRaw(0x01, 0x02)         ; mouse — detects air-mouse mode
RegisterRaw(0x01, 0x06)         ; keyboard — only for the debug log (grey ⌫ etc.)

OnMessage(0x00FF, OnRawInput)       ; WM_INPUT
OnMessage(0x00FE, OnDeviceChange)   ; WM_INPUT_DEVICE_CHANGE
OnMessage(0x8056, TrayCommand)
SetTimer(CheckMouseMode, 500)
SetTimer(WatchForeground, 300)
SetTimer(WatchTraySurface, 55)

if IniRead(INI_FILE, "main", "autostart", "1") = "1"
    WriteAutostart()
StartHighlight()
SetTimer(CheckTray, 2000)
OnExit(OnScriptExit)

if FirstRun
    OpenSettings()
return

; =====================================================================
;                               FUNCTIONS
; =====================================================================

T(key, args*) => Format(S[key][LangIdx], args*)

; 1 = English, 2 = Russian — by the Windows UI language
LangIndex() {
    prim := DllCall("GetUserDefaultUILanguage", "UShort") & 0x3FF
    return prim = 0x19 ? 2 : 1
}

LoadConfig() {
    global MouseLeft, RockerMode
    for usage, b in ColorButtons
        AppPath[usage] := IniRead(INI_FILE, "buttons", b.ini, "")
    MouseLeft := IniRead(INI_FILE, "mouse", "left", "start")
    RockerMode := IniRead(INI_FILE, "rocker", "mode", "volume")
    if RockerMode != "volume" && RockerMode != "pages" && RockerMode != "wheel"
        RockerMode := "volume"
}

RegisterRaw(page, usage, pageOnly := false) {
    static RIDEV_PAGEONLY := 0x20, RIDEV_INPUTSINK := 0x100, RIDEV_DEVNOTIFY := 0x2000
    rid := Buffer(8 + A_PtrSize, 0)
    NumPut("UShort", page,  rid, 0)
    NumPut("UShort", usage, rid, 2)
    NumPut("UInt", RIDEV_INPUTSINK | RIDEV_DEVNOTIFY | (pageOnly ? RIDEV_PAGEONLY : 0), rid, 4)
    NumPut("Ptr", RawGui.Hwnd, rid, 8)
    if !DllCall("RegisterRawInputDevices", "Ptr", rid, "UInt", 1, "UInt", rid.Size)
        Log(Format("RegisterRawInputDevices failed for 0x{:04X}/0x{:02X} (error {})", page, usage, A_LastError))
}

OnRawInput(wParam, lParam, *) {
    global LastForeignInput
    static HDR := 8 + 2 * A_PtrSize      ; sizeof(RAWINPUTHEADER)
    sz := 0
    DllCall("GetRawInputData", "Ptr", lParam, "UInt", 0x10000003, "Ptr", 0, "UInt*", &sz, "UInt", HDR)
    if !sz
        return
    buf := Buffer(sz, 0)
    if DllCall("GetRawInputData", "Ptr", lParam, "UInt", 0x10000003, "Ptr", buf, "UInt*", &sz, "UInt", HDR, "Int") <= 0
        return
    rtype := NumGet(buf, 0, "UInt")
    hDev  := NumGet(buf, 8, "Ptr")
    if !hDev
        return
    if rtype = 0 {
        buttons := NumGet(buf, HDR + 4, "UShort")
        if buttons & 4
            RememberPointerMenu()
    }
    dev := GetDev(hDev)
    if !dev.remote {
        ; Any real input from another keyboard / mouse: UR02 stops all automatic focus
        ; fixes until the remote is pressed again (see RemoteDriving).
        if rtype = 1 || (rtype = 0 && (NumGet(buf, HDR + 4, "UShort") || NumGet(buf, HDR + 12, "Int")
            || NumGet(buf, HDR + 16, "Int")))
            LastForeignInput := A_TickCount
        if (DEBUG || CapturePath) && rtype <= 1
            TraceForeignInput(rtype)
        return
    }
    switch rtype {
        case 0: HandleMouse(buf, HDR)
        case 1: HandleKeyboard(buf, HDR)
        case 2:
            sizeHid := NumGet(buf, HDR, "UInt")
            count   := NumGet(buf, HDR + 4, "UInt")
            Loop count
                HandleHid(dev, buf, HDR + 8 + (A_Index - 1) * sizeHid, sizeHid)
    }
}

; ------------------------- PRESS / RELEASE ----------------------------
HandleHid(dev, buf, off, len) {
    global DownUsage, DownTick, LastRemotePress
    hex := BufToHex(buf, off, len)
    if dev.page != 0x0C || len < 3 {
        Log(Format("HID 0x{:04X}/0x{:02X}: {}", dev.page, dev.usage, hex))
        return
    }
    usage := NumGet(buf, off + 1, "UShort")   ; byte 0 is the Report ID (0x02)
    if !usage || usage != DownUsage
        TraceState(Format("HID usage=0x{:04X} previous=0x{:04X}", usage, DownUsage))
    if !usage {                               ; 02 00 00 … — button released
        OnRelease()
        return
    }
    RemoteTick[usage] := A_TickCount
    LastRemotePress := A_TickCount
    if usage = DownUsage                      ; repeat from the remote while held — we do our own auto-repeat
        return
    if DownUsage                              ; a new button without releasing the previous one
        OnRelease()
    DownUsage := usage
    DownTick  := A_TickCount
    OnPress(usage, hex)
}

OnPress(usage, hex) {
    global Held, TrayActivation
    kodi := ActiveIn(KODI_EXE)
    if !kodi && usage >= 0x0041 && usage <= 0x0045 {
        if MenuContext() {
            if TraySurface && TraySurface.phase = "pending"
                WatchTraySurface()
            TraceState(Format("action=menu navigation usage=0x{:04X}", usage))
            static menuArrows := ["Up", "Down", "Left", "Right"]
            if usage = 0x0041
                SendEvent("{Enter}")
            else
                StartHold("menu", menuArrows[usage - 0x0041])
            return
        }
        if SystemTrayFlyout() {
            ; System panels: plain keyboard everywhere, one exception — the panel was
            ; opened from the volume (speaker) tray icon: OK = Mute, all four arrows =
            ; volume (→/↑ = up, ←/↓ = down, same as the slider's mouse wheel).
            ; Everywhere else (network toggles/list) arrows navigate as usual.
            if MouseModeOn
                SetMouseMode(false)
            if TrayVolumeMode() {
                if usage = 0x0041 {
                    TraceState("action=mute on volume panel")
                    Send("{Volume_Mute}")
                } else if usage = 0x0042 || usage = 0x0045   ; Up / Right = volume up
                    StartHold("action", "{Volume_Up}")
                else                                           ; Down / Left = volume down
                    StartHold("action", "{Volume_Down}")
            } else if usage = 0x0041
                SendEvent("{Enter}")
            else {
                static systemArrows := ["Up", "Down", "Left", "Right"]
                StartHold("system", systemArrows[usage - 0x0041])
            }
            return
        }
        if usage = 0x0041 && CurrentStation() = 3 && OnTaskbar() {
            ; OK on a tray icon. Remember which shell popups are visible right now
            ; (before Enter is sent): whatever new appears later was opened by this
            ; icon, even if it never takes focus (language / IME flyout). Home checks it.
            origin := CaptureTrayOrigin()
            TrayActivation := {origin: origin, tick: A_TickCount, popups: PopupSnapshot()}
            if origin {
                origin.volume := IsVolumeIcon(origin)
                TraceState(Format("tray icon volume={} name={} id={}", origin.volume,
                    origin.HasOwnProp("name") ? origin.name : "",
                    origin.HasOwnProp("id") ? origin.id : ""))
                ArmTraySurface(origin, "system")
            }
        }
    }
    if kodi && KodiActions.Has(usage) {
        act := KodiActions[usage]
        useMouse := MouseModeOn
        tag := useMouse ? " [Kodi, mouse]" : " [Kodi]"
    } else if Actions.Has(usage) {
        act := Actions[usage]
        useMouse := MouseModeOn && !kodi
        tag := useMouse ? " [mouse]" : ""
    } else {
        Log(Format("↓ {} 0x{:04X}   raw {}", KnownNames.Get(usage, "UNKNOWN"), usage, hex))
        return
    }
    a := (useMouse && act.HasOwnProp("mouse")) ? act.mouse : act.normal
    isStr := Type(a) = "String"
    Log(Format("↓ {} (0x{:04X}){} → {}   [{}]", act.name, usage, tag, isStr ? a : "action", ActiveExe()))
    if act.HasOwnProp("onRelease") {
        target := WinActive("A")
        if target && ActiveIn(KODI_EXE, target)
            Held := {kind: "profileRelease", what: a, window: target, kodi: true}
    } else if isStr && RegExMatch(a, "^\{(Up|Down|Left|Right|Enter)\}$", &m)
        StartHold("key", m[1], kodi)
    else if isStr && (a = "{WheelUp}" || a = "{WheelDown}")
        StartHold("action", a, kodi)
    else {
        if isStr && a = "{Click Right}"
            RememberPointerMenu()
        Do(a)
    }
}

OnRelease() {
    global DownUsage
    if DownUsage
        Log(Format("↑ released after {} ms", A_TickCount - DownTick))
    if IsObject(Held) && Held.kind = "profileRelease" {
        if WinActive(Held.window) && ActiveIn(KODI_EXE, Held.window)
            Do(Held.what)
    } else if DownUsage = 0x0030
        PowerUp()
    else if DownUsage = 0x0223
        HomeUp()
    else if DownUsage = 0x0040
        MenuUp()
    ReleaseHeld()
    DownUsage := 0
}

; Hold: the key stays down while the remote button is held; auto-repeat like a real keyboard
StartHold(kind, what, kodi := false) {
    global Held := {kind: kind, what: what, start: A_TickCount, window: GuiFocus().window, kodi: kodi}
    if kind = "key"
        Send("{" what " down}")
    else if kind = "menu" || kind = "system"
        SendEvent("{" what " down}")
    else if kind = "action"
        Send(what)
    SetTimer(HoldRepeat, -HOLD_DELAY_MS)
}

HoldRepeat() {
    global DownUsage
    if !IsObject(Held)
        return
    if (Held.kodi && !ActiveIn(KODI_EXE))
        || (!Held.kodi && Held.kind = "key" && Held.window != GuiFocus().window) {
        ReleaseHeld()
        return
    }
    if A_TickCount - Held.start > HOLD_SAFETY_MS {
        Log("hold: no release from the remote — releasing")
        ReleaseHeld()
        DownUsage := 0
        return
    }
    if Held.kind = "key" {
        Send("{" Held.what " down}")
        SetTimer(HoldRepeat, -HOLD_RATE_MS)
    } else if Held.kind = "menu" || Held.kind = "system" {
        if (Held.kind = "menu" && !MenuContext()) || (Held.kind = "system" && !SystemTrayFlyout()) {
            ReleaseHeld()
            return
        }
        SendEvent("{" Held.what " down}")
        SetTimer(HoldRepeat, -HOLD_RATE_MS)
    } else {
        Send(Held.what)
        SetTimer(HoldRepeat, -WHEEL_RATE_MS)
    }
}

ReleaseHeld() {
    global Held
    SetTimer(HoldRepeat, 0)
    if IsObject(Held) {
        if Held.kind = "key"
            Send("{" Held.what " up}")
        else if Held.kind = "menu" || Held.kind = "system"
            SendEvent("{" Held.what " up}")
    }
    Held := ""
}

; Mouse mode ←: user's choice in the settings window
MouseLeftAction() {
    TraceState("mouse-left configured action=" MouseLeft)
    switch MouseLeft {
        case "start": Send("^{Esc}")
        case "back":  Send("{Browser_Back}")
    }
}

; Black volume rocker: user's choice applies in remote, mouse and Kodi modes
RockerAction(up) {
    kodi := ActiveIn(KODI_EXE)
    TraceState("rocker configured action=" RockerMode " direction=" (up ? "up" : "down"))
    switch RockerMode {
        case "pages": StartHold("key", up ? "PgUp" : "PgDn", kodi)
        case "wheel": StartHold("action", up ? "{WheelUp}" : "{WheelDown}", kodi)
        default:      StartHold("action", up ? "{Volume_Up}" : "{Volume_Down}", kodi)
    }
}

; ------------- POWER: ×1 Escape, ×2 exit, hold 1 s — Alt+F4 -------------
; In menus, the switcher and the on-screen keyboard, the press dismisses the surface immediately.
; Otherwise, the action is chosen after the press:
;  • held for LONG_CLOSE_MS → long press (no Escape is sent);
;  • released → wait DOUBLE_MS: a second press → double, none → single.
; ×1:          Escape, including Kodi (uses the active window's own binding).
; ×2 (exit):   Kodi — "Close", force-close if still running after KODI_CLOSE_WAIT_MS; hung — force-close at once;
;              desktop / taskbar — nothing; other windows — "Close".
; hold:        Kodi (active or hung) — force-close the process at once;
;              desktop / taskbar — Alt+F4 = shutdown menu (OK confirms, Power cancels);
;              other windows — "Close".
; "Close" = WM_SYSCOMMAND/SC_CLOSE — like Alt+F4 but bypassing the keyboard
; (programs that swallow keys, e.g. the YouTube TV interface, cannot block it).
PowerDown() {
    global PowerPending, PowerSkipRelease
    if DismissNavigation() {
        PowerPending := false
        PowerSkipRelease := true
        SetTimer(PowerSingle, 0)
        return
    }
    if PowerPending {                         ; second press while waiting → double
        PowerPending := false
        SetTimer(PowerSingle, 0)
        PowerSkipRelease := true
        PowerDouble()
        return
    }
    PowerSkipRelease := false
    SetTimer(PowerLong, -LONG_CLOSE_MS)
}

PowerUp() {
    global PowerPending, PowerSkipRelease
    SetTimer(PowerLong, 0)
    if PowerSkipRelease {                     ; double or long press — already handled
        PowerSkipRelease := false
        return
    }
    PowerPending := true
    SetTimer(PowerSingle, -DOUBLE_MS)
}

PowerSingle() {
    global PowerPending := false
    if DismissNavigation()
        return
    Log("Power ×1 → Escape")
    Send("{Escape}")
}

PowerDouble() {
    if DismissNavigation()
        return
    st := KodiState()
    if st = "hung" {
        Log("Power ×2 → Kodi is hung, force-closing")
        KillApp(KILL_EXE)
    } else if st = "active" {
        Log("Power ×2 → close Kodi (force-close after " KODI_CLOSE_WAIT_MS " ms)")
        CloseActive()
        SetTimer(KodiCloseWatch, -KODI_CLOSE_WAIT_MS)
    } else if !WinExist("A") || OnDesktop() || OnTaskbar() {
        Log("Power ×2 → desktop, nothing to do")
    } else {
        Log("Power ×2 → close window   [" ActiveExe() "]")
        CloseActive()
    }
}

PowerLong() {
    global PowerSkipRelease
    if DownUsage != 0x0030
        return
    PowerSkipRelease := true
    if DismissNavigation()
        return
    if LONG_BEEP
        SoundBeep(1200, 100)
    st := KodiState()
    if st = "hung" || st = "active" {
        Log("Power held → Kodi: force-closing the process")
        KillApp(KILL_EXE)
    } else if !WinExist("A") || OnDesktop() || OnTaskbar() {
        Log("Power held → Alt+F4 (shutdown menu)")
        Send("!{F4}")
    } else {
        Log("Power held → close window   [" ActiveExe() "]")
        CloseActive()
    }
}

; Kodi state: none — not running; hung — no window / "Not responding" ghost / window not responding;
; active — foreground and responding; background — running, another window is active.
KodiState() {
    if !ProcessExist(KILL_EXE)
        return "none"
    ghost := false
    try ghost := WinActive("ahk_class Ghost") && InStr(WinGetTitle("A"), "Kodi")
    if ghost || !WinExist("ahk_exe " KILL_EXE)
        return "hung"
    if hwnd := WinActive("ahk_exe " KILL_EXE)
        return DllCall("IsHungAppWindow", "Ptr", hwnd) ? "hung" : "active"
    return "background"
}

CloseActive() {
    if hwnd := WinExist("A")
        try PostMessage(0x0112, 0xF060, 0, , "ahk_id " hwnd)   ; WM_SYSCOMMAND, SC_CLOSE
}

KodiCloseWatch() {
    if ProcessExist(KILL_EXE) {
        Log(KILL_EXE " still running after " KODI_CLOSE_WAIT_MS " ms — force-closing")
        KillApp(KILL_EXE)
    }
}

; Force-close, like "End task" in Task Manager
KillApp(exe) {
    Log("force-closing " exe)
    Loop 5 {
        pid := ProcessExist(exe)
        if !pid
            break
        try ProcessClose(pid)
        Sleep(200)
    }
    if ProcessExist(exe)
        try RunWait('taskkill /F /T /IM "' exe '"', , "Hide")
    if ProcessExist(exe)
        Notify(T("kill_failed", exe))
}

; Kodi Home: built-in ActivateWindowAndFocus(10000,9000,0) — opens the Home
; window and focuses the main menu control (id 9000 in Estuary MOD V2) on its
; top entry. Synthetic browser_home proved undeliverable to Kodi (4.0 field
; test), so we send plain F12, bound via userdata\keymaps\ur02-home.xml.
KodiHome() {
    Send("{F12}")
}

; ------------------------------ MOUSE MODE -----------------------------
HandleMouse(buf, off) {
    global LastRemoteMouse, DriftSince, DriftLast, DriftX, DriftY, DriftLogged
    btn := NumGet(buf, off + 4, "UShort")
    dx  := NumGet(buf, off + 12, "Int")
    dy  := NumGet(buf, off + 16, "Int")
    now := A_TickCount
    ; Sub-pixel gyro noise must not keep "mouse mode" alive (5.0).
    if btn || Abs(dx) + Abs(dy) >= MOUSE_DRIFT_MIN {
        LastRemoteMouse := now
        if !MouseModeOn
            SetMouseMode(true)
    }
    if btn {
        DriftSince := 0
        Log(Format("remote mouse: buttons 0x{:04X}", btn))
        return
    }
    ; Diagnostics only: the air mouse keeps moving for a long time with no button pressed —
    ; typically a drifting gyro, the cursor creeps into a screen corner by itself.
    ; UR02 never moves the cursor; this line in the log tells whether the remote does.
    if !(dx || dy)
        return
    if !DriftSince || now - DriftLast > 1000
        DriftSince := now, DriftX := 0, DriftY := 0
    DriftLast := now, DriftX += dx, DriftY += dy
    if now - DriftSince > 10000 && now - DriftLogged > 30000 && now - LastRemotePress > 10000 {
        DriftLogged := now
        TraceInput(Format("remote air mouse: moving {} s without buttons, sum dx={} dy={} (gyro drift?)",
            (now - DriftSince) // 1000, DriftX, DriftY), true)
    }
}

HandleKeyboard(buf, off) {
    msg := NumGet(buf, off + 8, "UInt")
    if msg != 0x100 && msg != 0x104           ; key down only
        return
    vk := NumGet(buf, off + 6, "UShort")
    sc := NumGet(buf, off, "UShort")
    Log(Format("remote keyboard: {} (VK 0x{:02X}, SC 0x{:02X})", GetKeyName(Format("vk{:02X}", vk)), vk, sc))
}

SetMouseMode(on) {
    global MouseModeOn := on
    Log(on ? "mouse mode: ON" : "mouse mode: off")
    UpdateFramePause()
}

UpdateFramePause() {
    prev := DetectHiddenWindows(true)         ; tell the frame to hide / show
    try PostMessage(0x8055, MouseModeOn, 0, , "UR02-Highlight ahk_class AutoHotkeyGUI")
    DetectHiddenWindows(prev)
}

CheckMouseMode() {
    if MouseModeOn && (A_TickCount - LastRemoteMouse > MOUSE_TIMEOUT_MS)
        SetMouseMode(false)
}

; ---------------------------- FRAME, EXIT -----------------------------
StartHighlight() {
    global HighlightPid
    if !FileExist(HIGHLIGHT_FILE) {
        Log("frame: not found " HIGHLIGHT_FILE)
        return
    }
    command := Format('"{1}" "{2}" {3} {4} {5} "{6}" "{7}" "{8}" "{9}" "{10}"',
        A_AhkPath, HIGHLIGHT_FILE, ProcessExist(), RawGui.Hwnd, TrayFlags(),
        T("tray_tip", VERSION), T("tray_settings"), T("tray_autostart"), T("tray_debug"), T("tray_openlog"))
    try Run(command, , , &HighlightPid)
}

CheckTray() {
    global TrayHwnd
    if HighlightPid && ProcessExist(HighlightPid)
        return
    ; The input process must never own a modal native tray menu.
    TrayHwnd := 0
    if FileExist(HIGHLIGHT_FILE)
        StartHighlight()
}

TrayCommand(action, sender, _, hwnd) {
    global TrayHwnd
    pid := 0
    if hwnd != RawGui.Hwnd || !HighlightPid
        return
    if !DllCall("GetWindowThreadProcessId", "Ptr", sender, "UInt*", &pid) || pid != HighlightPid
        return
    TrayHwnd := sender
    switch action {
        case 0:
            UpdateTrayChecks()
            UpdateFramePause()
        case 1: OpenSettings()
        case 2: ToggleDebug()
        case 3: OpenLog()
        case 4: ExitApp()
        case 5: ListLines()
        case 6: Reload()
        case 7: Edit()
        case 8: Suspend(-1)
        case 9:
            if !A_IsPaused && TraySurface
                ReturnToTrayOrigin(TraySurface.origin)
            if !A_IsPaused && FocusReturn
                FocusReturn.pauseAfter := true
            else
                Pause(-1)
        case 10: ToggleAutostart()
    }
}

OpenLog(*) {
    try {
        DirCreate(CFG_DIR)
        TraceInput("Opened log build=" VERSION " debug=" DEBUG, true)
        FlushLog()
        if LogWriteError
            throw Error(LogWriteError)
        Run('"' A_WinDir '\System32\notepad.exe" "' LOG_FILE '"')
    } catch as e
        MsgBox(T("log_error") "`n" LOG_FILE "`n`n" e.Message, "UR02WIN", "Icon!")
}

Notify(message) {
    if !TrayHwnd {
        TrayTip(message, "UR02WIN")
        return
    }
    SendChildData(1, StrPtr(message), 2 * (StrLen(message) + 1))
}

SendChildData(kind, payload, size) {
    if !TrayHwnd
        return false
    data := Buffer(3 * A_PtrSize, 0)
    NumPut("UPtr", kind, "UInt", size, data)
    NumPut("Ptr", payload, data, 2 * A_PtrSize)
    return DllCall("SendMessageTimeoutW", "Ptr", TrayHwnd, "UInt", 0x004A, "Ptr", RawGui.Hwnd,
        "Ptr", data, "UInt", 2, "UInt", 200, "Ptr", 0)  ; WM_COPYDATA
}

OnScriptExit(*) {
    StopTrayFocusWatch(FocusReturn)
    if TrayFocusCallback
        CallbackFree(TrayFocusCallback)
    ReleaseHeld()                             ; never leave a key held down
    TraceInput("Stopped build=" VERSION, true)
    FlushLog()
    if HighlightPid
        try ProcessClose(HighlightPid)
}

; ------------------------------- DEVICES -------------------------------
OnDeviceChange(wParam, lParam, *) {
    DevCache.Clear()                          ; handles change after a Bluetooth reconnect
    if DEBUG || CapturePath
        TraceInput("Raw Input device change " wParam)
}

; Device info (cached): is it the remote, which HID usage page
GetDev(hDev) {
    if DevCache.Has(hDev)
        return DevCache[hDev]
    d := {remote: false, page: 0, usage: 0}
    info := Buffer(32, 0), sz := 32
    NumPut("UInt", 32, info, 0)
    if DllCall("GetRawInputDeviceInfo", "Ptr", hDev, "UInt", 0x2000000B, "Ptr", info, "UInt*", &sz, "Int") > 0
        && NumGet(info, 4, "UInt") = 2 {      ; RIM_TYPEHID
        d.page   := NumGet(info, 20, "UShort")
        d.usage  := NumGet(info, 22, "UShort")
        d.remote := NumGet(info, 8, "UInt") = REMOTE_VID && NumGet(info, 12, "UInt") = REMOTE_PID
    }
    if !d.remote                              ; mouse / keyboard — check the device name
        d.remote := RegExMatch(GetDevName(hDev), Format("i)VID&[0-9A-F]*?{:04X}.*PID&{:04X}", REMOTE_VID, REMOTE_PID)) > 0
    DevCache[hDev] := d
    return d
}

GetDevName(hDev) {
    sz := 0
    DllCall("GetRawInputDeviceInfo", "Ptr", hDev, "UInt", 0x20000007, "Ptr", 0, "UInt*", &sz)
    if !sz
        return ""
    buf := Buffer(sz * 2 + 2, 0)
    DllCall("GetRawInputDeviceInfo", "Ptr", hDev, "UInt", 0x20000007, "Ptr", buf, "UInt*", &sz)
    return StrGet(buf, "UTF-16")
}

ActiveExe(window := "A") {
    try return WinGetProcessName(window)
    catch
        return "?"
}

ActiveClass(window := "A") {
    try return WinGetClass(window)
    catch
        return "?"
}

ActiveIn(list, window := "A") {
    exe := ActiveExe(window)
    for e in list
        if exe = e                            ; case-insensitive: Kodi.exe = kodi.exe
            return true
    return false
}

Do(a) {
    if Type(a) = "String"
        Send(a)
    else
        a()
}

; ----------------------- WINDOWS 10 / 11 / LTSC ------------------------
; Checks cover all versions at once; the ones that do not apply simply never match.
OnDesktop() => WinActive("ahk_class Progman") || WinActive("ahk_class WorkerW")
OnTaskbar() => WinActive("ahk_class Shell_TrayWnd") || WinActive("ahk_class Shell_SecondaryTrayWnd")
; Start menu: StartMenuExperienceHost.exe (Windows 10 1903+ / 11), ShellExperienceHost.exe (Windows 10 1809 / LTSC 2019).
; On 1903+ ShellExperienceHost hosts tray flyouts, not Start — counting it as Start there made
; Home treat a flyout as "Start open" (5.0).
StartOpen() => WinActive("ahk_exe StartMenuExperienceHost.exe")
    || (OLD_START && WinActive("ahk_exe ShellExperienceHost.exe"))
; Tray overflow: NotifyIconOverflowWindow (Windows 10), TopLevelWindowForOverflowXamlIsland (Windows 11)
TrayOverflowOpen() => WinActive("ahk_class NotifyIconOverflowWindow") || WinActive("ahk_class TopLevelWindowForOverflowXamlIsland")
; System surfaces are grouped by their Windows shell implementation, never by an
; individual icon name.  The generic Windows 10 CoreWindow is accepted only while
; a tray-origin transition is armed, so an unrelated ShellExperienceHost window
; cannot be mistaken for a tray flyout.
SystemTraySurface() {
    hwnd := WinActive("A")
    if !hwnd
        return 0
    try cls := WinGetClass(hwnd), exe := WinGetProcessName(hwnd)
    catch
        return 0
    if cls = "ControlCenterWindow" && (exe = "ShellHost.exe" || exe = "ShellExperienceHost.exe")
        return {window: hwnd, kind: "quick"}
    ; NOTE: XamlExplorerHostIslandWindow_WASDK is deliberately NOT a tray surface —
    ; on Win11 that is the taskbar jump list, and Home there must just close it.
    if RegExMatch(cls, "i)^(InputSwitcher|LanguageFlyout|InputSwitchWindow)$")
        return {window: hwnd, kind: "simple"}
    if ((TraySurface && TraySurface.origin.area = "main") || (FocusReturn && FocusReturn.destination = 3))
        && cls = "Windows.UI.Core.CoreWindow"
        && RegExMatch(exe, "i)^(ShellExperienceHost|TextInputHost)\.exe$")
        return {window: hwnd, kind: "win10"}
    return 0
}

SystemTrayFlyout() {
    surface := SystemTraySurface()
    return surface ? surface.window : 0
}

VisibleTrayOverflow() {
    static classes := ["TopLevelWindowForOverflowXamlIsland", "NotifyIconOverflowWindow"]
    for cls in classes {
        for hwnd in WinGetList("ahk_class " cls " ahk_exe explorer.exe") {
            if !DllCall("IsWindowVisible", "Ptr", hwnd) || DllCall("IsIconic", "Ptr", hwnd)
                continue
            cloaked := 0
            if DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd, "UInt", 14,
                "UInt*", &cloaked, "UInt", 4, "Int") = 0 && cloaked
                continue
            return hwnd
        }
    }
    return 0
}

SwitcherOpen() => WinActive("ahk_class MultitaskingViewFrame")
    || WinActive("ahk_class XamlExplorerHostIslandWindow ahk_exe explorer.exe")
    || WinActive("ahk_class TaskSwitcherWnd")

; Win11 taskbar jump list (right-click menu of a taskbar icon) — NOT a tray surface.
JumpListOpen() => WinActive("ahk_class XamlExplorerHostIslandWindow_WASDK ahk_exe explorer.exe")

; Win11 shell flyouts (tray icon context menu, calendar/clock, language/input
; switcher) — ShellExperienceHost / TextInputHost windows, any class. NOT the
; Start menu (that's StartMenuExperienceHost.exe on Win11). Home there must close
; the flyout and stay, instead of running the desktop carousel.
ShellFlyoutOpen() => WinActive("ahk_exe ShellExperienceHost.exe") || WinActive("ahk_exe TextInputHost.exe")

IsTaskbarWindow(hwnd) {
    if !hwnd
        return false
    try return !!RegExMatch(WinGetClass(hwnd), "^(Shell_TrayWnd|Shell_SecondaryTrayWnd)$")
    return false
}

RememberPointerMenu() {
    global TrayMenuAt := 0, TrayMenuFromOverflow := false, OverflowMenuIcon := 0
    hit := PointerTarget()
    if !hit
        return
    if hit.root && hit.root = VisibleTrayOverflow() {
        TrayMenuFromOverflow := true
        TrayMenuAt := A_TickCount
        OverflowMenuIcon := ReadOverflowIcon(hit.root, hit.point)
        if OverflowMenuIcon
            ArmTraySurface(OverflowMenuIcon, "menu")
        return
    }
    if OnNotificationArea(hit) {
        TrayMenuAt := A_TickCount
        if origin := CaptureTrayOrigin(hit.point)
            ArmTraySurface(origin, "menu")
    }
}

PointerTarget() {
    point := Buffer(8)
    if !DllCall("GetCursorPos", "Ptr", point)
        return 0
    xy := NumGet(point, "Int64")
    child := DllCall("WindowFromPoint", "Int64", xy, "Ptr")
    root := DllCall("GetAncestor", "Ptr", child, "UInt", 2, "Ptr")
    hit := {root: root, point: xy, x: NumGet(point, "Int"), y: NumGet(point, 4, "Int")}
    if DllCall("GetPhysicalCursorPos", "Ptr", point)
        hit.point := NumGet(point, "Int64")
    return hit
}

OnNotificationArea(hit) {
    if !IsTaskbarWindow(hit.root)
        return false
    notify := DllCall("FindWindowExW", "Ptr", hit.root, "Ptr", 0, "Str", "TrayNotifyWnd", "Ptr", 0, "Ptr")
    rect := Buffer(16)
    if !notify || !DllCall("GetWindowRect", "Ptr", notify, "Ptr", rect)
        return LastStation = 3
    return hit.x >= NumGet(rect, "Int") && hit.x < NumGet(rect, 8, "Int")
        && hit.y >= NumGet(rect, 4, "Int") && hit.y < NumGet(rect, 12, "Int")
}

InTrayMenu(menu) {
    if TraySurface && TraySurface.phase = "active"
        return true
    if TrayOverflowOpen() || SystemTrayFlyout()
        return true
    fg := GuiFocus()
    if menu
        return !!(VisibleTrayOverflow() || (TrayHwnd && menu.owner = TrayHwnd)
            || (TrayMenuAt && A_TickCount - TrayMenuAt < 1500))
    if fg.window && fg.window = TrayMenuOwner && (!fg.focus || fg.focus = fg.window)
        return true
    if fg.window && fg.window = fg.focus
        try return WinGetClass(fg.window) = "NotificationIconWindowClass" && !!VisibleTrayOverflow()
    return false
}

ArmTraySurface(origin, expected := "any") {
    global TraySurface
    if !origin || (TraySurface && TraySurface.phase = "active")
        return false                   ; do not clobber a live session (4.03: tray click thrash)
    TraySurface := {origin: origin, expected: expected, phase: "pending", started: A_TickCount,
        window: 0, kind: "", closedAt: 0}
    TraceState("tray surface armed area=" origin.area " expected=" expected)
    return true
}

ClearTraySurface() {
    global TraySurface := 0
}

; Volume panel mode: the panel was opened by OK on the volume (speaker) tray icon, so
; arrows = media keys. (The UIA slider lookup of 4.06–4.12 never matched on Win11 —
; GetFocusedElement returns the InputSite — and was removed in 5.0.)
TrayVolumeMode() => TraySurface && TraySurface.origin && TraySurface.origin.HasOwnProp("volume")
    && TraySurface.origin.volume

WindowShown(hwnd) {
    if !hwnd || !DllCall("IsWindow", "Ptr", hwnd) || !DllCall("IsWindowVisible", "Ptr", hwnd)
        return false
    cloaked := 0
    return DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd, "UInt", 14,
        "UInt*", &cloaked, "UInt", 4, "Int") != 0 || !cloaked
}

WatchTraySurface() {
    global TraySurface
    if !TraySurface || FocusReturn
        return
    session := TraySurface
    now := A_TickCount
    menu := MenuContext()
    shell := SystemTraySurface()
    if session.phase = "pending" {
        if menu {
            session.phase := "active"
            session.kind := "menu"
            session.window := menu.popup ? menu.popup : menu.owner
            TraceState("tray surface opened kind=menu area=" session.origin.area)
        } else if shell {
            session.phase := "active"
            session.kind := shell.kind
            session.window := shell.window
            TraceState("tray surface opened kind=" shell.kind " area=" session.origin.area)
        } else if now - session.started > (session.expected = "system" ? 2500 : 1500)
            ClearTraySurface()
        return
    }
    foreground := GuiFocus().window
    open := session.kind = "menu" ? !!menu
        : (shell || (WindowShown(session.window) && foreground
            && DllCall("GetAncestor", "Ptr", foreground, "UInt", 3, "Ptr") = session.window))
    if open {
        session.closedAt := 0
        return
    }
    if !session.closedAt {
        session.closedAt := now
        return
    }
    if now - session.closedAt < 80
        return
    origin := session.origin
    if !RemoteDriving() {                     ; closed by a mouse / keyboard, not the remote: leave focus alone
        TraceState("tray surface closed by other input; not restoring")
        ClearTraySurface()
        return
    }
    TraceState("tray surface closed; restoring source area=" origin.area)
    ReturnToTrayOrigin(origin)
}

ReturnToTrayOrigin(origin, menu := 0, dismiss := false) {
    ClearTraySurface()
    BeginTrayReturn(menu, dismiss,
        origin.area = "overflow" && !origin.HasOwnProp("areaOnly") ? origin : 0,
        origin.area = "main" && !origin.HasOwnProp("areaOnly") ? origin : 0)
}

HomeDown() {
    global HomePending := true, HomeFromMenu := false, HomeFromTray := false
    if !FocusReturn {
        menu := MenuContext()
        HomeFromMenu := !!menu
        HomeFromTray := InTrayMenu(menu)
    }
    SetTimer(HomeLong, -HOLD_DELAY_MS)
}

HomeUp() {
    if HomePending
        RunHome(A_TickCount - DownTick >= HOLD_DELAY_MS)
}

HomeLong() {
    if HomePending && DownUsage = 0x0223
        RunHome(true)
}

RunHome(long) {
    global HomePending, HomeFromMenu, HomeFromTray, LastCarouselTick
    SetTimer(HomeLong, 0)
    HomePending := false
    wasMenu := HomeFromMenu
    wasTray := HomeFromTray
    HomeFromMenu := false
    HomeFromTray := false
    if ActiveIn(KODI_EXE)
        return
    if FocusReturn
        return                       ; no Home queueing: one press = one step (4.03)
    trayPopup := TrayPopupOpen()     ; checked (and consumed) on every Home, used below
    menu := MenuContext()
    inTray := InTrayMenu(menu)
    trayOrigin := TraySurface ? TraySurface.origin : 0
    if DEBUG || CapturePath
        TraceState(Format("Home release long={} fromTray={} fromMenu={} currentTray={}", long, wasTray,
            wasMenu, !!inTray))
    if wasTray || inTray {
        if trayOrigin
            ReturnToTrayOrigin(trayOrigin, menu, menu || wasMenu)
        else
            BeginTrayReturn(menu, menu || wasMenu, menu || wasMenu ? OverflowMenuIcon : 0)
        return
    }
    if menu || wasMenu || JumpListOpen() || ShellFlyoutOpen() {
        ; Close the surface, stay where we are — one press = one step (4.05).
        ; Replaces the old transition-to-desktop and the tray hijack of taskbar menus.
        LastCarouselTick := A_TickCount
        SendEvent("{Escape}")
        return
    }
    ; A popup opened by OK on a tray icon is still on screen. The language / IME flyout
    ; never takes focus — the foreground stays the taskbar (logs of 10.12), so neither
    ; WinActive nor GetForegroundWindow sees it; TrayPopupOpen() compares the shell popups
    ; visible now with the snapshot taken at OK. Close it and stay on the icon.
    ; (5.0: replaces the icon-name / 2.5 s timeout / foreground checks of 4.10–4.12,
    ; which fell through to the carousel → desktop "every other time".)
    if trayPopup {
        LastCarouselTick := A_TickCount
        TraceState(Format("Home: closing popup {:X} opened from the tray icon", trayPopup))
        SendEvent("{Escape}")
        ClearTraySurface()
        return
    }
    if long {
        LastCarouselTick := A_TickCount
        SendEvent("^!{Tab}")
        return
    }
    if DEBUG || CapturePath
        TraceState("Home → carousel from class=" ActiveClass() " exe=" ActiveExe())
    CyclePanels()
}

MenuDown() {
    global MenuPending := true
    SetTimer(MenuLong, -HOLD_DELAY_MS)
}

MenuUp() {
    global MenuPending, TrayMenuAt, TrayMenuFromOverflow, OverflowMenuIcon
    SetTimer(MenuLong, 0)
    if !MenuPending
        return
    if ActiveIn(KODI_EXE) {
        MenuPending := false
        return
    }
    if A_TickCount - DownTick >= HOLD_DELAY_MS {
        MenuLong()
        return
    }
    MenuPending := false
    overflow := TrayOverflowOpen()
    TrayMenuFromOverflow := !!overflow
    TrayMenuAt := CurrentStation() = 3 ? A_TickCount : 0
    OverflowMenuIcon := overflow ? ReadOverflowIcon(overflow) : 0
    origin := CaptureTrayOrigin()
    if origin {
        ArmTraySurface(origin, "menu")
        if origin.area = "overflow"
            OverflowMenuIcon := origin
    }
    Send("{AppsKey}")
}

MenuLong() {
    global MenuPending
    if !MenuPending || DownUsage != 0x0040
        return
    MenuPending := false
    SetTimer(MenuLong, 0)
    if ActiveIn(KODI_EXE)
        Log("touch keyboard: not in Kodi")
    else if MenuContext() {
        Log("touch keyboard: a menu is open — closing it first")
        SendEvent("{Escape}")
    } else if FocusReturn
        Log("touch keyboard: skipped, focus transition in progress")
    else
        ToggleTouchKeyboard()
}

GuiFocus(thread := 0) {
    info := Buffer(24 + 6 * A_PtrSize, 0)
    NumPut("UInt", info.Size, info, 0)
    ok := DllCall("GetGUIThreadInfo", "UInt", thread, "Ptr", info)
    return {window: DllCall("GetForegroundWindow", "Ptr"),
        focus: ok ? NumGet(info, 8 + A_PtrSize, "Ptr") : 0,
        menu: ok && (NumGet(info, 4, "UInt") & 0x1C) ? NumGet(info, 8 + 3 * A_PtrSize, "Ptr") : 0}
}

MenuContext() {
    fg := GuiFocus()
    if fg.menu
        return {owner: fg.menu, popup: 0}
    if !fg.window
        return 0
    thread := DllCall("GetWindowThreadProcessId", "Ptr", fg.window, "Ptr", 0, "UInt")
    for popup in WinGetList("ahk_class #32768") {
        if thread && thread = DllCall("GetWindowThreadProcessId", "Ptr", popup, "Ptr", 0, "UInt")
            return {owner: GuiFocus(thread).menu, popup: popup}
    }
    if ActiveExe(fg.window) = "explorer.exe" {
        root := fg.focus ? DllCall("GetAncestor", "Ptr", fg.focus, "UInt", 2, "Ptr") : 0
        for hwnd in [fg.window, root] {
            if hwnd && !IsTaskbarWindow(hwnd) {
                try {
                    if WinGetClass(hwnd) = "Xaml_WindowedPopupClass"
                        return {owner: 0, popup: hwnd}
                }
            }
        }
    }
    return 0
}

DismissNavigation() {
    global LastCarouselTick
    if ActiveIn(KODI_EXE)
        return false
    menu := MenuContext()
    if TraySurface && (TraySurface.phase = "active" || menu || SystemTrayFlyout()) {
        ReturnToTrayOrigin(TraySurface.origin, menu, !!menu)
        return true
    }
    if menu && (VisibleTrayOverflow()
        || (TrayMenuFromOverflow && TrayMenuAt && A_TickCount - TrayMenuAt < 1500)) {
        BeginTrayReturn(menu, true, OverflowMenuIcon)
        return true
    }
    if menu || TrayOverflowOpen() || SwitcherOpen() || JumpListOpen() {
        LastCarouselTick := A_TickCount
        SendEvent("{Escape}")
        return true
    }
    return false
}

; Focus transition back to the tray (source icon / hidden-icons panel / notification area).
; The desktop never goes through here: Home → desktop is FocusDesktop() (4.0).
BeginTrayReturn(menu := 0, fromMenu := false, overflowIcon := 0, trayOrigin := 0) {
    global FocusReturn, LastCarouselTick
    if FocusReturn || ActiveIn(KODI_EXE)
        return
    ReleaseHeld()
    now := A_TickCount
    LastCarouselTick := now
    FocusReturn := {menu: menu, waitMenu: fromMenu, until: now + 1150, destination: 3,
        clearedAt: 0, nextCancel: now, cancelCount: 0, requested: false, dismissedShell: false, dismissedOverflow: false,
        dismissedFlyout: false, icon: overflowIcon, origin: trayOrigin, iconAttemptAt: 0,
        originAttemptAt: 0, reopenedOverflow: false, trayHook: 0, trayRequestTick: 0, trayFocusEvent: 0}
    TraceState(Format("transition begin destination=tray menu={}", !!fromMenu))
    SetTimer(AdvanceFocusReturn, 40)
}

AdvanceFocusReturn() {
    if !(job := FocusReturn)
        return
    if ActiveIn(KODI_EXE) {
        EndFocusReturn(false, "cancelled: Kodi is active")
        return
    }
    now := A_TickCount
    if now >= job.until {
        EndFocusReturn(false, "timed out waiting for " (job.waitMenu ? "menu dismissal" : "target focus"))
        return
    }
    if job.waitMenu {
        if active := MenuContext() {
            job.clearedAt := 0
            if !job.menu
                job.menu := active
            if now >= job.nextCancel && job.cancelCount < 3 {
                job.nextCancel := now + 105
                job.cancelCount += 1
                sameOwner := job.menu.owner && active.owner = job.menu.owner
                TraceState(Format("menu cancel attempt={} owner={:X} popup={:X} matchesOwner={}",
                    job.cancelCount, active.owner, active.popup, !!sameOwner))
                if sameOwner && job.cancelCount = 2
                    DllCall("PostMessageW", "Ptr", active.owner, "UInt", 0x001F, "Ptr", 0, "Ptr", 0)
                else if sameOwner || (job.menu.popup && active.popup = job.menu.popup)
                    SendEvent("{Escape}")
            }
            return
        }
        if !job.clearedAt {
            job.clearedAt := now
            return
        }
        if now - job.clearedAt < 45
            return
        job.waitMenu := false
    } else if MenuContext()
        return

    if (StartOpen() && !SystemTrayFlyout()) || SwitcherOpen() {
        if !job.dismissedShell {
            job.dismissedShell := true
            SendEvent("{Escape}")
        }
        return
    }
    if job.icon && AdvanceOverflowIconReturn(job, now)
        return
    if !job.requested {
        if SystemTrayFlyout() {
            if !job.dismissedFlyout {
                job.dismissedFlyout := true
                WatchTrayFocus(job)
                TraceState("action=Escape for system tray flyout")
                SendEvent("{Escape}")
            }
            return
        }
        if job.dismissedFlyout && !job.origin && TrayFocusConfirmed(job) {
            EndFocusReturn(true)
            return
        }
        if !job.dismissedOverflow && TrayOverflowOpen() {
            job.dismissedOverflow := true
            TraceState("action=Escape for focused hidden-icons panel")
            SendEvent("{Escape}")
            return
        }
        if job.origin && job.origin.area = "main" {
            if RestoreTrayIcon(job.origin) {
                EndFocusReturn(true, "source icon")
                return
            }
            WatchTrayFocus(job)
            job.requested := true
            job.originAttemptAt := now
            TraceState("action=Win+B before restoring source icon")
            SendEvent("#b")
            return
        }
        ; After a foreign icon menu closes, Explorer's flyout can still be marked visible.
        ; Win+B hands control back to the notification area through the shell.
        WatchTrayFocus(job)
        job.requested := true
        TraceState("action=Win+B")
        SendEvent("#b")
    } else if TrayFocusConfirmed(job) {
        if job.origin && job.origin.area = "main" {
            if RestoreTrayIcon(job.origin) {
                EndFocusReturn(true, "source icon")
                return
            }
            if now - job.originAttemptAt < 220
                return
            TraceState("source icon could not be refocused; keeping main tray focus")
        }
        EndFocusReturn(true)
    }
}

WatchTrayFocus(job) {
    global TrayFocusCallback
    if !TrayFocusCallback
        TrayFocusCallback := CallbackCreate(TrayFocusChanged, "Fast", 7)
    job.trayFocusEvent := 0
    job.trayRequestTick := A_TickCount & 0xFFFFFFFF
    ; EVENT_OBJECT_FOCUS, delivered on this script's thread while the transition is pending.
    if !job.trayHook
        job.trayHook := DllCall("SetWinEventHook", "UInt", 0x8005, "UInt", 0x8005, "Ptr", 0,
            "Ptr", TrayFocusCallback, "UInt", 0, "UInt", 0, "UInt", 0, "Ptr")
}

TrayFocusChanged(hook, event, hwnd, objectId, childId, threadId, eventTick) {
    job := FocusReturn
    if job && job.trayHook = hook && hwnd
        && ((eventTick - job.trayRequestTick) & 0xFFFFFFFF) < 0x80000000
        job.trayFocusEvent := hwnd
}

TrayFocusConfirmed(job) {
    fg := GuiFocus()
    if !IsTaskbarWindow(fg.window) || !fg.focus
        return false
    if fg.focus = job.trayFocusEvent
        return true
    ; Win11: the focus hwnd is a XAML InputSite child of the taskbar and can keep
    ; the same value across panels, so no new focus event arrives. Accept any
    ; focused child of the taskbar, otherwise tray transitions time out forever.
    return DllCall("IsChild", "Ptr", fg.window, "Ptr", fg.focus)
}

NativeTrayFocus(fg) {
    if !IsTaskbarWindow(fg.window) || !fg.focus
        return false
    notify := DllCall("FindWindowExW", "Ptr", fg.window, "Ptr", 0, "Str", "TrayNotifyWnd", "Ptr", 0, "Ptr")
    return notify && (fg.focus = notify || DllCall("IsChild", "Ptr", notify, "Ptr", fg.focus))
}

StopTrayFocusWatch(job) {
    if job && job.trayHook
        DllCall("UnhookWinEvent", "Ptr", job.trayHook)
}

EndFocusReturn(confirmed, reason := "", atOverflowIcon := false) {
    global FocusReturn, LastCarouselTick, LastStation, LastFg, TrayMenuAt, TrayMenuOwner, TrayMenuFromOverflow, OverflowMenuIcon
    job := FocusReturn
    FocusReturn := 0
    StopTrayFocusWatch(job)
    if confirmed {
        TrayMenuAt := 0
        TrayMenuOwner := 0
        TrayMenuFromOverflow := false
        OverflowMenuIcon := 0
        ClearTraySurface()
    }
    LastCarouselTick := A_TickCount
    SetTimer(AdvanceFocusReturn, 0)
    if !job
        return
    if job.HasOwnProp("pauseAfter")
        SetTimer(() => Pause(true), -1)
    target := job.destination = 3 ? "tray" : "desktop"
    TraceState(Format("transition end destination={} confirmed={} {}", target, confirmed, reason))
    if !confirmed {
        Log("Home: " target " focus transition " reason)
        return
    }
    LastStation := job.destination
    LastFg := GuiFocus().window
    Log("Home: " target " focus confirmed")
}

; Touch keyboard (long Menu ≡): only toggles the native Windows touch keyboard; keys are
; clicked with the air mouse (4.08). ITipInvocation::Toggle needs TabTip.exe to be running
; (the COM class is "no launch"): if it is not, start it and toggle once it is up — before
; 5.0 the first long press after boot only started TabTip and showed nothing.
ToggleTouchKeyboard() {
    static lastToggle := 0
    if A_TickCount - lastToggle < 700
        return
    lastToggle := A_TickCount
    if TipToggle() {
        Log("touch keyboard: toggled")
        return
    }
    file := EnvGet("CommonProgramFiles") "\microsoft shared\ink\TabTip.exe"
    if !FileExist(file) {
        Log("touch keyboard: TabTip.exe not found")
        return
    }
    try Run('"' file '"')
    Log("touch keyboard: TabTip started, toggling when ready")
    SetTimer(TipRetry.Bind(1), -350)
}

TipRetry(attempt) {
    if TipToggle()
        Log("touch keyboard: toggled after start (attempt " attempt ")")
    else if attempt < 4
        SetTimer(TipRetry.Bind(attempt + 1), -350)
    else
        Log("touch keyboard: could not toggle")
}

TipToggle() {
    try {
        tip := ComObject("{4CE576FA-83DC-4F88-951C-9D0782B4E376}", "{37C994E7-432B-4834-A2F7-DCE1F13B834B}")
        ComCall(3, tip, "Ptr", DllCall("GetDesktopWindow", "Ptr"))   ; ITipInvocation::Toggle
        return true
    }
    return false
}

; -------------------------- PANEL CAROUSEL ----------------------------
; Home: desktop → taskbar → tray → desktop …
; From a regular program or from an open Start menu — start with the desktop.
CyclePanels() {
    global LastStation, LastCarouselTick := A_TickCount
    next := Mod(CurrentStation(), 3) + 1
    switch next {
        case 1: FocusDesktop()
        case 2:
            TraceState("action=Win+T")
            Send("#t")
        case 3: BeginTrayReturn()
    }
    if next < 3 {
        LastStation := next
        Log("Home → " Stations[next])
    }
}

; Straight to the desktop icons (no transition state machine): minimize all,
; then activate the desktop list and focus it. Win+M, unlike Win+D, is not a toggle.
FocusDesktop() {
    if StartOpen() {
        SendEvent("{Escape}")
        Sleep(150)                          ; let the Start menu finish closing
    }
    SendEvent("#m")
    Sleep(200)
    if lv := DesktopListView() {
        WinActivate("ahk_id " DllCall("GetAncestor", "Ptr", lv, "UInt", 2, "Ptr"))
        ControlFocus(lv)
    }
}

CurrentStation() {
    if StartOpen()
        return 0
    if TrayOverflowOpen()
        return 3
    if OnTaskbar()
        return (LastStation = 3 || NativeTrayFocus(GuiFocus())) ? 3 : 2
    if OnDesktop()
        return 1
    return 0
}

; Desktop icon list: under Progman, or under a WorkerW window (depends on Windows version / wallpaper mode)
DesktopListView() {
    try return ControlGetHwnd("SysListView321", "ahk_class Progman")
    for hwnd in WinGetList("ahk_class WorkerW")
        try return ControlGetHwnd("SysListView321", hwnd)
    return 0
}

; ----------------- FOCUS BACK TO THE DESKTOP AFTER A WINDOW CLOSES -----------------
; A window closed and Windows gave focus to the taskbar / nobody / the desktop with no icon focused —
; move the focus to the desktop icons so the arrows work right away.
; Not interfering: in mouse mode, for 2 s after the Home carousel, while renaming an icon,
; and never once another keyboard / mouse has been used after the last remote press (5.0) —
; UR02 only fixes focus for the remote, it must not act on its own while you use a mouse.
RemoteDriving() => LastRemotePress && LastForeignInput <= LastRemotePress
    && A_TickCount - LastRemotePress < REMOTE_ACTIVE_MS

WatchForeground() {
    global LastFg, ZeroFgSince, TrayMenuAt, TrayMenuOwner, LastApp, PrevApp
    if FocusReturn || TraySurface
        return
    if menu := MenuContext() {
        if menu.owner && InTrayMenu(menu)
            TrayMenuOwner := menu.owner
        if TrayMenuAt && A_TickCount - TrayMenuAt < 1500
            TrayMenuAt := A_TickCount
        ZeroFgSince := 0
        return
    }
    if TrayMenuOwner {
        current := GuiFocus()
        if current.window != TrayMenuOwner || (current.focus && current.focus != current.window)
            TrayMenuOwner := 0
    }
    if !AUTO_DESKTOP_FOCUS
        return
    ; A context menu is open (e.g. a tray icon menu opened with ≡): the program that owns it often makes
    ; a hidden window foreground or none at all — this is NOT "focus went nowhere". Do not touch anything.
    if TrayOverflowOpen() || SystemTrayFlyout() || StartOpen() || SwitcherOpen() {
        ZeroFgSince := 0
        return
    }
    fg := DllCall("GetForegroundWindow", "Ptr")   ; also counts hidden windows (WinExist("A") does not)
    if fg && IsAppWindow(fg) && fg != LastApp {
        PrevApp := LastApp
        LastApp := fg
    }
    if !RemoteDriving() {
        ZeroFgSince := 0
        LastFg := fg
        return
    }
    if !fg {                                  ; no foreground window — wait to see what Windows activates
        if !ZeroFgSince
            ZeroFgSince := A_TickCount
        else if A_TickCount - ZeroFgSince > 700 && !MouseModeOn && A_TickCount - LastCarouselTick >= 2000 {
            ZeroFgSince := 0
            RecoverFocus("no foreground window")
        }
        return
    }
    ZeroFgSince := 0
    prev := LastFg
    LastFg := fg
    if MouseModeOn || A_TickCount - LastCarouselTick < 2000
        return
    if OnDesktop() {
        if !GuiFocus().focus                 ; desktop active, but the icons have no focus
            FocusDesktopIcons("desktop without focus")
        return
    }
    if fg != prev && OnTaskbar() && prev && !WinExist("ahk_id " prev) && prev = LastApp && !NativeTrayFocus(GuiFocus())
        RecoverFocus("window closed, focus went to the taskbar")
}

FocusDesktopIcons(why) {
    global LastFg, LastStation, LastCarouselTick
    if !(lv := DesktopListView())
        return
    try {
        top := DllCall("GetAncestor", "Ptr", lv, "UInt", 2, "Ptr")
        WinActivate("ahk_id " top)
        ControlFocus(lv, "ahk_id " top)
        LastFg := top
        LastStation := 1
        LastCarouselTick := A_TickCount
    }
    Log("Desktop focus recovery: " why)
}

; Ordinary app window — tracked so focus recovery can return to where the user
; came from instead of always jumping to the desktop (4.05).
IsAppWindow(hwnd) {
    if !DllCall("IsWindowVisible", "Ptr", hwnd)
        return false                   ; hidden menu-owner windows are not apps
    try cls := WinGetClass("ahk_id " hwnd), exe := WinGetProcessName("ahk_id " hwnd)
    catch
        return false
    if RegExMatch(cls, "^(Progman|WorkerW|Shell_TrayWnd|Shell_SecondaryTrayWnd|XamlExplorerHostIslandWindow_WASDK|NotifyIconOverflowWindow|TopLevelWindowForOverflowXamlIsland)$")
        return false
    return !RegExMatch(exe, "i)^(explorer|ShellExperienceHost|ShellHost|StartMenuExperienceHost|TextInputHost|SearchHost|AutoHotkey.*)\.exe$")
}

; Window closed and focus went to the taskbar / nowhere: prefer the previous app
; (the one before the closed window), fall back to the desktop icons.
RecoverFocus(why) {
    global LastFg, LastApp, PrevApp
    for hwnd in [LastApp, PrevApp] {
        ; Visible and not minimized only: WinActivate would restore a window the user minimized.
        if hwnd && DllCall("IsWindow", "Ptr", hwnd) && DllCall("IsWindowVisible", "Ptr", hwnd)
            && !DllCall("IsIconic", "Ptr", hwnd) {
            try WinActivate("ahk_id " hwnd)
            catch
                continue
            LastFg := hwnd
            Log("focus → previous app (" why ")")
            return
        }
    }
    FocusDesktopIcons(why)
}

; -------------------------- COLORED BUTTONS ----------------------------
; Not assigned → open the settings window. Program already open → switch to it, otherwise start it.
LaunchButton(usage) {
    path := AppPath.Get(usage, "")
    if path = "" {
        OpenSettings()
        return
    }
    if !FileExist(path) {
        Notify(T("not_found", path))
        return
    }
    exe := TargetExe(path)
    if exe != "" && WinExist("ahk_exe " exe) {
        WinActivate()
        Log("switching to " exe)
        return
    }
    SplitPath(path, , &dir)
    try Run('"' path '"', dir)
    Log("starting assigned application " (exe != "" ? exe : "(shortcut)"))
}

; File name of the program behind an .exe or a shortcut (.lnk)
TargetExe(path) {
    SplitPath(path, &name, , &ext)
    if ext = "lnk" {
        target := ""
        try FileGetShortcut(path, &target)
        if target = ""
            return ""
        SplitPath(target, &name, , &ext)
    }
    return ext = "exe" ? name : ""
}

; --------------------------- SETTINGS WINDOW ---------------------------
; Left: the remote with numbered markers (remote-map.png). Right: what each number does;
; assignable buttons (orange) have their controls right in the row. Changes apply and save immediately.
OpenSettings() {
    global SettingsGui
    if IsObject(SettingsGui) {
        SettingsGui.Show()
        return
    }
    g := Gui("-MinimizeBox", T("title", VERSION))
    g.BackColor := "FFFFFF"
    g.MarginX := 14, g.MarginY := 12
    g.SetFont("s9", "Segoe UI")
    g.OnEvent("Close", (*) => g.Hide())
    g.OnEvent("Escape", (*) => g.Hide())

    ; Available screen space in logical px (a 1080p TV at 150 % scaling leaves only ~640 px of height)
    MonitorGetWorkArea(MonitorGetPrimary(), &waLeft, &waTop, &waRight, &waBottom)
    k := 96 / A_ScreenDPI
    availH := (waBottom - waTop) * k - 40                          ; minus the title bar
    availW := (waRight - waLeft) * k - 40
    X := 262, Y0 := 16                                             ; right column: badges and texts
    W := Max(620, Min(820, Floor(availW - X - 28)))                ; wider on wide screens = fewer wrapped lines

    ; Pass 1: create every control at y = 0 and measure each row (texts wrap, so heights differ).
    ; Pass 2 (below): spread the rows over the available height.
    rows := [
        [1,  "row_power"],  [2,  "row_airmouse"], [3,  "row_mute"],   [4,  "row_bksp"],
        [5,  "row_dpad"],   [6,  "row_back"],     [7,  "row_menu"],   [8,  "row_home"],
        [9,  "row_vol"],    [10, "row_mic"],      [11, "row_rocker"], [12, "row_red"],
        [13, "row_purple"], [14, "row_prevnext"], [15, "row_play"],   [16, "row_green"]
    ]
    colorRow := Map(12, 0x0196, 13, 0x0221, 16, 0x0183)
    laid := []                                                     ; per row: {h, ctrls: [[ctrl, dy]...]}
    for r in rows {
        n := r[1], ctrls := []
        assign := n = 5 || n = 9 || colorRow.Has(n)
        g.SetFont("bold")
        ctrls.Push([g.AddText(Format("x{} y0 w24 h22 Center 0x200 Background{}", X, assign ? "FFB300" : "E9E9E9"), n), 0])
        g.SetFont("norm")
        if colorRow.Has(n) {
            usage := colorRow[n]
            g.SetFont("bold")
            ctrls.Push([g.AddText(Format("x{} y0 w100 h22 0x200", X + 32), T(r[2])), 0])
            g.SetFont("norm")
            ed := g.AddEdit(Format("x{} y0 w{} h22 ReadOnly -TabStop", X + 136, W - 136 - 128), DisplayPath(AppPath[usage]))
            ctrls.Push([ed, 0])
            b1 := g.AddButton(Format("x{} y0 w86 h24", X + W - 120), T("browse"))
            b1.OnEvent("Click", PickApp.Bind(usage, ed))
            b2 := g.AddButton(Format("x{} y0 w30 h24", X + W - 30), "×")
            b2.OnEvent("Click", ClearApp.Bind(usage, ed))
            ctrls.Push([b1, -1], [b2, -1])
            h := 24
        } else if n = 5 {
            ; line 1: remote mode; line 2: mouse mode, ending with the drop-down for ←
            t1 := g.AddText(Format("x{} y0 w{}", X + 32, W - 32), T("row_dpad"))
            t1.GetPos(, , , &h1)
            t2 := g.AddText(Format("x{} y0", X + 32), T("row_dpad2"))
            t2.GetPos(, , &w2)
            leftOpts := ["start", "back", "none"]
            dd := g.AddDropDownList(Format("x{} y0 w146", X + 32 + w2 + 6), [T("left_start"), T("left_back"), T("left_none")])
            for i, o in leftOpts
                if o = MouseLeft
                    dd.Value := i
            if !dd.Value
                dd.Value := 1
            dd.OnEvent("Change", (c, *) => SetMouseLeft(leftOpts[c.Value]))
            ctrls.Push([t1, 3], [t2, h1 + 9], [dd, h1 + 5])
            h := h1 + 5 + 24
        } else if n = 7 {
            t1 := g.AddText(Format("x{} y0", X + 32), T("row_menu"))
            t1.GetPos(, , &w1, &h1)
            t2 := g.AddText(Format("x{} y0", X + 32 + w1 + 4), T("row_menu_hold1"))
            t2.GetPos(, , &w2, &h2)
            g.SetFont("bold")
            t3 := g.AddText(Format("x{} y0", X + 32 + w1 + w2 + 8), T("row_menu_hold2"))
            t3.GetPos(, , &w3, &h3)
            g.SetFont("norm")
            t4 := g.AddText(Format("x{} y0", X + 32 + w1 + w2 + w3 + 12), T("row_menu_hold3"))
            ctrls.Push([t1, 3], [t2, 3], [t3, 3], [t4, 3])
            h := Max(22, Max(h1, h2, h3) + 3)
        } else if n = 9 {
            tx := g.AddText(Format("x{} y0", X + 32), T(r[2]))
            tx.GetPos(, , &tw)
            rockerOpts := ["volume", "pages", "wheel"]
            dd := g.AddDropDownList(Format("x{} y0 w190", X + 32 + tw + 6), [T("rocker_volume"), T("rocker_pages"), T("rocker_wheel")])
            for i, o in rockerOpts
                if o = RockerMode
                    dd.Value := i
            if !dd.Value
                dd.Value := 1
            dd.OnEvent("Change", (c, *) => SetRockerMode(rockerOpts[c.Value]))
            ctrls.Push([tx, 3], [dd, 0])
            h := 27
        } else {
            tx := g.AddText(Format("x{} y0 w{}", X + 32, W - 32), T(r[2]))
            tx.GetPos(, , , &th)
            ctrls.Push([tx, 3])
            h := Max(22, th + 3)
        }
        laid.Push({h: h, ctrls: ctrls})
    }

    ; Help: a read-only rich edit, so labels can be bold grey and numbers look like the badges on the picture
    helpCtl := AddRichHelp(g, 14, X + W - 14, T("help"), "Segoe UI")
    helpH := helpCtl.h
    g.SetFont("s9 cDefault")
    closeBtn := g.AddButton(Format("x{} y0 w110 h28 Default", X + W - 110), T("close"))
    closeBtn.OnEvent("Click", (*) => g.Hide())

    ; Pass 2: gap between rows — as much as fits, 4…14 px
    rowsSum := 0
    for L in laid
        rowsSum += L.h
    fixedH := Y0 + rowsSum + 14 + helpH + 8 + 28 + 12
    GAP := Max(4, Min(14, Floor((availH - fixedH) / 15)))
    y := Y0
    for L in laid {
        for c in L.ctrls {
            c[1].GetPos(&cx)
            c[1].Move(cx, y + c[2])
        }
        y += L.h + GAP
    }
    rowsBottom := y - GAP
    y := rowsBottom + 14
    helpCtl.ctl.Move(14, y, , helpH)
    y += helpH
    closeBtn.Move(X + W - 110, y + 8)

    ; remote-map.png is 232×631, the remote itself spans y 4…624: stretch it over rows 1…16
    if FileExist(MAP_FILE) {
        span := rowsBottom - Y0
        ph := Round(span * 631 / 620), pw := Round(ph * 232 / 631)
        if pw > 232                                                ; very tall layout: keep the column width
            pw := 232, ph := Round(232 * 631 / 232)
        g.AddPicture(Format("x{} y{} w{} h{}", 14 + (232 - pw) // 2, Y0 - Round(4 * ph / 631), pw, ph), MAP_FILE)
    }

    SetWindowIcon(g.Hwnd)
    SettingsGui := g
    g.Show("AutoSize")
}

; Help text in a read-only RichEdit. Markup in the string: `n = new paragraph,
; <b>…</b> = bold label, a darker shade of the grey Power button, <n>…</n> = number badge (yellow, as on the picture).
; Returns {ctl, h}: h = text height in GUI units.
AddRichHelp(g, x, w, text, font) {
    static loaded := DllCall("LoadLibrary", "Str", "Msftedit.dll", "Ptr")
    ctl := g.Add("Custom", Format("ClassRICHEDIT50W x{} y0 w{} h400 +0x804 -0x10000", x, w))   ; ES_MULTILINE | ES_READONLY, no tab stop
    SendMessage(0x0443, 0, 0xFFFFFF, ctl)                       ; EM_SETBKGNDCOLOR: white

    rtf := ""
    Loop Parse text {
        c := A_LoopField, o := Ord(c)
        if c = "\" || c = "{" || c = "}"
            rtf .= "\" c
        else if c = "`n"
            rtf .= "\par "
        else if o > 127
            rtf .= "\u" (o > 32767 ? o - 65536 : o) "?"
        else
            rtf .= c
    }
    rtf := StrReplace(rtf, "<b>", "{\b\cf1 "), rtf := StrReplace(rtf, "</b>", "}")
    rtf := StrReplace(rtf, "<n>", "{\b\cf3\highlight2\~"), rtf := StrReplace(rtf, "</n>", "\~}")
    rtf := "{\rtf1\ansi\deff0{\fonttbl{\f0 " font ";}}"
         . "{\colortbl;\red122\green125\blue123;\red255\green179\blue0;\red26\green26\blue26;\red68\green68\blue68;}"
         . "\f0\fs18\cf4\sa120 " rtf "}"

    ste := Buffer(8, 0), NumPut("UInt", 0, "UInt", 0, ste)      ; SETTEXTEX {ST_DEFAULT, CP_ACP} — the RTF is pure ASCII
    buf := Buffer(StrPut(rtf, "CP0")), StrPut(rtf, buf, "CP0")
    SendMessage(0x0461, ste.Ptr, buf.Ptr, ctl)                  ; EM_SETTEXTEX

    ; Height: top of the last line + one line, in physical px → GUI units
    lines := SendMessage(0x00BA, 0, 0, ctl)                     ; EM_GETLINECOUNT
    idx := SendMessage(0x00BB, lines - 1, 0, ctl)               ; EM_LINEINDEX
    pt := Buffer(8, 0)
    SendMessage(0x00D6, pt.Ptr, idx, ctl)                       ; EM_POSFROMCHAR (RichEdit: wParam = POINTL*)
    lastTop := NumGet(pt, 4, "Int") * 96 / A_ScreenDPI
    return {ctl: ctl, h: Ceil(lastTop + 20)}
}

; Remote icon for the title bar AND the taskbar button (otherwise the taskbar shows the green AutoHotkey icon).
; Both sizes, scaled for DPI, plus the window class icons that the taskbar falls back to.
SetWindowIcon(hwnd) {
    if !FileExist(ICON_FILE)
        return
    s := Round(16 * A_ScreenDPI / 96), b := Round(32 * A_ScreenDPI / 96)
    try {
        hSmall := LoadPicture(ICON_FILE, "w" s " h" s, &t1)
        hBig   := LoadPicture(ICON_FILE, "w" b " h" b, &t2)
        SendMessage(0x0080, 0, hSmall, hwnd)                                 ; WM_SETICON, ICON_SMALL
        SendMessage(0x0080, 1, hBig, hwnd)                                   ; WM_SETICON, ICON_BIG
        DllCall("SetClassLongPtr", "Ptr", hwnd, "Int", -34, "Ptr", hSmall)   ; GCLP_HICONSM
        DllCall("SetClassLongPtr", "Ptr", hwnd, "Int", -14, "Ptr", hBig)     ; GCLP_HICON
    }
}

DisplayPath(p) => p = "" ? T("not_assigned") : p

PickApp(usage, ed, *) {
    p := FileSelect(1 + 2 + 32, A_ProgramFiles "\", T("pick_title"), T("pick_filter"))   ; 32 = keep .lnk as is
    if p = ""
        return
    AppPath[usage] := p
    IniWrite(p, INI_FILE, "buttons", ColorButtons[usage].ini)
    ed.Value := DisplayPath(p)
    Log("button assignment changed: " ColorButtons[usage].ini)
}

ClearApp(usage, ed, *) {
    AppPath[usage] := ""
    IniWrite("", INI_FILE, "buttons", ColorButtons[usage].ini)
    ed.Value := DisplayPath("")
}

SetMouseLeft(v) {
    global MouseLeft := v
    IniWrite(v, INI_FILE, "mouse", "left")
}

SetRockerMode(v) {
    global RockerMode := v
    IniWrite(v, INI_FILE, "rocker", "mode")
}

; -------------------------------- DEBUG --------------------------------
; Unhandled runtime error: write it to the log instead of a modal box (a modal box takes
; the focus, and the remote then drives the box instead of Windows). The thread ends.
LogUnhandledError(e, mode) {
    try msg := Format("ERROR {}: {} {} (line {}, {})", Type(e), e.Message, e.Extra, e.Line, e.What)
    catch
        msg := "ERROR " (IsObject(e) ? Type(e) : e)
    try ReleaseHeld()
    TraceInput(msg, true)
    return 1
}

TraceForeignInput(type) {
    now := A_TickCount
    if now - ForeignInputAt.Get(type, -3000) < 2000
        return
    ForeignInputAt[type] := now
    fg := GuiFocus()
    TraceInput(Format("external {} activity; window={:X} focus={:X} menu={:X} held={}",
        type = 1 ? "keyboard" : "mouse button", fg.window, fg.focus, fg.menu,
        IsObject(Held) ? Held.kind : "-"))
}

TraceState(msg) {
    if !DEBUG && !CapturePath
        return
    fg := GuiFocus()
    TraceInput(Format("{} fg={:X} exe={} focus={:X} menu={:X} mouse={} held={}",
        msg, fg.window, fg.window ? ActiveExe(fg.window) : "-", fg.focus, fg.menu,
        MouseModeOn, Held ? Held.kind : "-"))
}

TraceInput(msg, always := false) {
    if !always && !DEBUG && !CapturePath
        return
    line := FormatTime(A_NowUTC, "yyyy-MM-dd'T'HH:mm:ss") "." A_MSec "Z tick=" (A_TickCount & 0xFFFFFFFF) " " msg "`n"
    if always || DEBUG
        LogPending.Push(line)
    if CapturePath
        CapturePending.Push(line)
}

CheckCaptureRequest() {
    global CapturePath
    request := ""
    if FileExist(CAPTURE_REQUEST)
        try request := Trim(FileRead(CAPTURE_REQUEST, "UTF-8"), " `t`r`n")
    path := RegExMatch(request, "^([1-9]\d*) (\d{14}-\d+)$", &session)
        && ProcessExist(Integer(session[1])) ? CFG_DIR "\UR02-capture-" session[1] "-" session[2] ".log" : ""
    if path = CapturePath
        return
    if CapturePath {
        TraceInput("Capture ended")
        FlushLog()
    }
    CapturePath := path
    if CapturePath {
        HideTip()
        TraceState("Capture started build=" VERSION " windows=" A_OSVersion)
    }
}

FlushLog() {
    global LogPending, CapturePending, LogWriteError
    if !LogPending.Length && !CapturePending.Length
        return
    Critical("On")
    standard := LogPending, capture := CapturePending, path := CapturePath
    LogPending := [], CapturePending := []
    Critical("Off")
    if standard.Length {
        try {
            WriteLogBatch(LOG_FILE, standard)
            LogWriteError := ""
        } catch as e
            LogWriteError := e.Message
    }
    if path && capture.Length
        try WriteLogBatch(path, capture)
}

WriteLogBatch(path, lines) {
    batch := ""
    for line in lines
        batch .= line
    FileAppend(batch, path, "UTF-8")
}

Log(msg) {
    TraceInput(msg)
    if !DEBUG || CapturePath
        return
    line := FormatTime(, "HH:mm:ss") "." A_MSec "  " msg
    DebugLines.Push(line)
    while DebugLines.Length > 12
        DebugLines.RemoveAt(1)
    txt := ""
    for l in DebugLines
        txt .= (A_Index > 1 ? "`n" : "") l
    if MenuContext() || ActiveIn(KODI_EXE) || ActiveIsFullscreen()
        HideTip()                             ; never draw over menus or full-screen programs
    else {
        ToolTip(txt, 10, 10, 20)
        SetTimer(HideTip, -15000)
    }
}

HideTip() => ToolTip(, , , 20)

; The active window covers its whole monitor (desktop and taskbar excluded)
ActiveIsFullscreen() {
    hwnd := WinExist("A")
    return hwnd && !OnDesktop() && !OnTaskbar() && WindowCoversMonitor(hwnd)
}

WindowCoversMonitor(hwnd) {
    try {
        WinGetPos(&x, &y, &w, &h, hwnd)
        hMon := DllCall("MonitorFromWindow", "Ptr", hwnd, "UInt", 2, "Ptr")
        mi := Buffer(40, 0), NumPut("UInt", 40, mi, 0)
        if !DllCall("GetMonitorInfo", "Ptr", hMon, "Ptr", mi)
            return false
        mL := NumGet(mi, 4, "Int"), mT := NumGet(mi, 8, "Int"), mR := NumGet(mi, 12, "Int"), mB := NumGet(mi, 16, "Int")
        return x <= mL && y <= mT && x + w >= mR && y + h >= mB
    }
    return false
}

; ------------------------------ AUTOSTART ------------------------------
WriteAutostart() {
    executable := RegExReplace(A_AhkPath, "i)(?<!_UIA)\.exe$", "_UIA.exe")
    if !FileExist(executable)
        executable := A_AhkPath
    try DirCreate(A_Startup)
    try FileCreateShortcut(executable, AUTOSTART_LNK, A_ScriptDir, '"' A_ScriptFullPath '"',
        "UR02WIN — remote control", ICON_FILE)
    catch as e {
        TraceInput("autostart: could not create the shortcut — " e.Message, true)
        return
    }
    ; Windows keeps its own on/off switch for Startup-folder items (Task Manager → Startup apps,
    ; Settings → Apps → Startup). Once switched off there, recreating the shortcut does not help
    ; and UR02 silently never starts. UR02's own "Start with Windows" wins: re-enable it (5.0).
    key := "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder"
    try {
        v := RegRead(key, "UR02.lnk", "")
        if StrLen(v) >= 2 && Mod(Integer("0x" SubStr(v, 1, 2)), 2) {     ; odd first byte = disabled
            RegWrite("020000000000000000000000", "REG_BINARY", key, "UR02.lnk")
            TraceInput("autostart: was switched off in Windows Startup apps — switched back on", true)
        }
    }
}

ToggleAutostart(*) {
    if FileExist(AUTOSTART_LNK) {
        try FileDelete(AUTOSTART_LNK)
    } else
        WriteAutostart()
    IniWrite(FileExist(AUTOSTART_LNK) ? "1" : "0", INI_FILE, "main", "autostart")
    UpdateTrayChecks()
}

TrayFlags() => (DEBUG ? 1 : 0) | (FileExist(AUTOSTART_LNK) ? 2 : 0)

UpdateTrayChecks() {
    if TrayHwnd {
        DllCall("PostMessageW", "Ptr", TrayHwnd, "UInt", 0x8057, "Ptr", TrayFlags(), "Ptr", RawGui.Hwnd)
        return
    }
    if DEBUG
        A_TrayMenu.Check(T("tray_debug"))
    else
        A_TrayMenu.Uncheck(T("tray_debug"))
    if FileExist(AUTOSTART_LNK)
        A_TrayMenu.Check(T("tray_autostart"))
    else
        A_TrayMenu.Uncheck(T("tray_autostart"))
}

ToggleDebug(*) {
    global DEBUG := !DEBUG
    IniWrite(DEBUG ? "1" : "0", INI_FILE, "main", "debug")
    TraceInput("Debug logging " (DEBUG ? "enabled" : "disabled"), true)
    FlushLog()
    UpdateTrayChecks()
    if !DEBUG
        HideTip()
}

BufToHex(buf, off, len) {
    s := ""
    Loop len
        s .= Format("{:02x}", NumGet(buf, off + A_Index - 1, "UChar"))
    return s
}

; ============ REMOTE-ONLY SUPPRESSION OF SYSTEM ACTIONS ============
; Windows turns some remote buttons into media keys (Home → browser, green → media player…).
; We intercept such a key and check via Raw Input where it came from:
;   from the remote     → suppress it (our own action already ran for that button code);
;   from another device → pass it on after PASS_DELAY_MS at send level 1, so other
;                         AutoHotkey scripts and Windows itself still receive it.
; Our own hotkeys are at input level 1 so they never catch our own pass-through.
#InputLevel 1
Launch_Media::SuppressDown("Launch_Media")
Launch_Media up::SuppressUp("Launch_Media")
Browser_Search::SuppressDown("Browser_Search")
Browser_Search up::SuppressUp("Browser_Search")
Browser_Home::SuppressDown("Browser_Home")    ; suppressed in Kodi too — see KodiHome()
Browser_Home up::SuppressUp("Browser_Home")
Volume_Up::SuppressDown("Volume_Up")
Volume_Up up::SuppressUp("Volume_Up")
Volume_Down::SuppressDown("Volume_Down")
Volume_Down up::SuppressUp("Volume_Down")
#InputLevel 0

SuppressDown(key) {
    st := KeyState.Get(key, "")
    if st = "forward" {                       ; auto-repeat of a key already passed on
        SendFwd("{" key " down}")
        return
    }
    if st != ""                               ; decision pending or the key is suppressed
        return
    t := A_TickCount
    if FromRemote(key, t) {
        KeyState[key] := "suppress"
        return
    }
    KeyState[key] := "pending"                ; Raw Input from the remote may arrive slightly after the hotkey
    SetTimer(() => DecideKey(key, t), -PASS_DELAY_MS)
}

DecideKey(key, t) {
    st := KeyState.Get(key, "")
    if st != "pending" && st != "pending-up"
        return
    if FromRemote(key, t) {
        KeyState[key] := (st = "pending-up") ? "" : "suppress"
        return
    }
    SendFwd("{" key " down}")
    if st = "pending-up" {
        SendFwd("{" key " up}")
        KeyState[key] := ""
    } else
        KeyState[key] := "forward"
}

SuppressUp(key) {
    st := KeyState.Get(key, "")
    if st = "forward" {
        SendFwd("{" key " up}")
        KeyState[key] := ""
    } else if st = "pending"
        KeyState[key] := "pending-up"         ; released before the decision — release after it
    else
        KeyState[key] := ""
}

FromRemote(key, t) {
    for u in KeyUsages[key]
        if RemoteTick.Has(u) && RemoteTick[u] >= t - 300
            return true
    return false
}

SendFwd(keys) {
    SendLevel(1)
    Send(keys)
    SendLevel(0)
}

; ====================== TRAY: UI AUTOMATION HELPERS ======================
; Bound calls to the shell's UI Automation providers on the input thread.
TrayAutomation() {
    static uia := 0, failedAt := 0
    ; The provider is created once and reused. If creation failed (ShellHost busy,
    ; e.g. right after Kodi closes), retry after a cooldown instead of giving up forever.
    if !uia && A_TickCount - failedAt >= 2000 {
        try {
            bounded := ComObject("{E22AD333-B25F-460C-83D0-0581107395C9}", "{34723AFF-0C9D-49D0-9896-7AB52DF8CD8A}")
            ComCall(61, bounded, "UInt", 250) ; IUIAutomation2::put_ConnectionTimeout
            ComCall(63, bounded, "UInt", 250) ; IUIAutomation2::put_TransactionTimeout
            uia := bounded
        } catch {
            failedAt := A_TickCount
            TraceState("tray UI Automation unavailable; using shell keyboard focus")
        }
    }
    return uia
}

TrayString(element, slot) {
    value := 0
    try {
        ComCall(slot, element, "Ptr*", &value)
        return value ? StrGet(value, "UTF-16") : ""
    } finally {
        if value
            DllCall("oleaut32\SysFreeString", "Ptr", value)
    }
}

ReadOverflowIcon(window, point := "") => ReadTrayIcon(window, point, "overflow")

CaptureTrayOrigin(point := "") {
    if point != "" {
        control := DllCall("WindowFromPhysicalPoint", "Int64", point, "Ptr")
        window := DllCall("GetAncestor", "Ptr", control, "UInt", 2, "Ptr")
    } else
        window := GuiFocus().window
    if window && window = VisibleTrayOverflow()
        area := "overflow"
    else if IsTaskbarWindow(window) && (point != "" || CurrentStation() = 3)
        area := "main"
    else
        return 0
    icon := ReadTrayIcon(window, point, area)
    return icon ? icon : {area: area, window: window, areaOnly: true}
}

; Volume (speaker) tray icon, by its UIA name / id captured at OK — the only icon
; whose panel gets special keys (OK = Mute, arrows = volume). Confirmed in the 4.10 logs:
; "Том DENON-AVR (… Audio): 70%".
IsVolumeIcon(icon) {
    if !icon || icon.HasOwnProp("areaOnly")
        return false
    hay := (icon.HasOwnProp("name") ? icon.name : "") " " (icon.HasOwnProp("id") ? icon.id : "")
    return RegExMatch(hay, "i)volume|громкост|звук|speaker|динамик|наушник|headphone|audio|аудио|output|выход|音量|声|^том") > 0
}

; Visible, not cloaked top-level windows big enough to be a flyout / panel (tooltips are
; smaller; UR02's own windows and tooltips are skipped). Used as a before/after snapshot
; around OK on a tray icon — independent of focus, icon names, the host process and timeouts
; (the Win11 language flyout never takes focus, its host process is not known for sure).
PopupSnapshot() {
    static skip := "^(Shell_TrayWnd|Shell_SecondaryTrayWnd|Progman|WorkerW|tooltips_class32|SysShadow)$"
    own := ProcessExist()
    found := Map()
    for hwnd in WinGetList() {
        if !WindowShown(hwnd)
            continue
        try {
            pid := WinGetPID(hwnd)
            if pid = own || (HighlightPid && pid = HighlightPid)
                continue
            if RegExMatch(WinGetClass(hwnd), skip)
                continue
            WinGetPos(, , &w, &h, hwnd)
            if w >= 120 && h >= 80
                found[hwnd] := true
        }
    }
    return found
}

; Home: is a popup that was opened by the last OK on a tray icon still on screen?
; Consumed by every Home press, so the next press runs the carousel as usual.
TrayPopupOpen() {
    global TrayActivation
    act := TrayActivation
    TrayActivation := 0
    if !act || A_TickCount - act.tick > TRAY_POPUP_TTL_MS || !OnTaskbar()
        return 0
    for hwnd in PopupSnapshot()
        if !act.popups.Has(hwnd)
            return hwnd
    return 0
}

TrayAreaRect(window, area) {
    target := window
    if area = "main" {
        notify := DllCall("FindWindowExW", "Ptr", window, "Ptr", 0, "Str", "TrayNotifyWnd", "Ptr", 0, "Ptr")
        if notify
            target := notify
    }
    rect := Buffer(16, 0)
    nativeDpi := DllCall("SetThreadDpiAwarenessContext", "Ptr", -4, "Ptr")
    try return DllCall("GetWindowRect", "Ptr", target, "Ptr", rect) ? rect : 0
    finally {
        if nativeDpi
            DllCall("SetThreadDpiAwarenessContext", "Ptr", nativeDpi, "Ptr")
    }
}

ReadTrayIcon(window, point := "", area := "overflow") {
    control := point = "" ? GuiFocus().focus : DllCall("WindowFromPhysicalPoint", "Int64", point, "Ptr")
    if control && DllCall("IsChild", "Ptr", window, "Ptr", control) {
        try {
            if WinGetClass(control) = "Button" {
                TraceState("tray icon target captured by native control area=" area)
                return {area: area, window: window, control: control}
            }
        }
    }
    if !(uia := TrayAutomation())
        return 0
    target := 0, walker := 0
    try {
        if point = ""
            ComCall(8, uia, "Ptr*", &target) ; GetFocusedElement
        else
            ComCall(7, uia, "Int64", point, "Ptr*", &target) ; ElementFromPoint
        ComCall(16, uia, "Ptr*", &walker) ; RawViewWalker
        outer := TrayAreaRect(window, area), rect := Buffer(16, 0)
        if !outer
            return 0
        Loop 6 {
            if !target
                break
            focusable := 0, type := 0
            ComCall(27, target, "Int*", &focusable)
            ComCall(21, target, "Int*", &type)
            ComCall(43, target, "Ptr", rect)
            if NumGet(rect, "Int") < NumGet(outer, "Int") - 4 || NumGet(rect, 4, "Int") < NumGet(outer, 4, "Int") - 4
                || NumGet(rect, 8, "Int") > NumGet(outer, 8, "Int") + 4 || NumGet(rect, 12, "Int") > NumGet(outer, 12, "Int") + 4
                break
            if focusable && (type = 50000 || type = 50007 || type = 50011 || type = 50031 || type = 50033) {
                name := TrayString(target, 23)
                id := TrayString(target, 29)
                if name != "" || id != "" {
                    icon := {area: area, element: ComValue(13, target, 1), window: window, name: name,
                        id: id, type: type}
                    target := 0 ; ownership belongs to the ComValue
                    TraceState("tray icon target captured area=" area)
                    return icon
                }
            }
            parent := 0
            ComCall(3, walker, "Ptr", target, "Ptr*", &parent)
            ObjRelease(target)
            target := parent
        }
    } catch as err {
        TraceState("hidden icon lookup failed: " err.Message)
        return 0
    } finally {
        for ptr in [target, walker]
            if ptr
                ObjRelease(ptr)
    }
    return 0
}

RestoreTrayIcon(icon) {
    if !icon
        return false
    if icon.area = "overflow"
        window := VisibleTrayOverflow()
    else {
        window := icon.window
        if !window || !DllCall("IsWindow", "Ptr", window)
            window := WinExist("ahk_class Shell_TrayWnd ahk_exe explorer.exe")
    }
    return window ? RestoreOverflowIcon(window, icon) : false
}

RestoreOverflowIcon(window, icon) {
    try {
        if !WinActive(window)
            WinActivate(window)
        if !WinActive(window)
            return false
        if icon.HasOwnProp("control") {
            if window != icon.window || !DllCall("IsChild", "Ptr", window, "Ptr", icon.control)
                return false
            ControlFocus(icon.control, window)
            return GuiFocus().focus = icon.control
        }
        if window = icon.window && FocusTrayElement(ComObjValue(icon.element))
            return true
        replacement := FindTrayIcon(window, icon)
        return replacement && FocusTrayElement(ComObjValue(replacement))
    }
    return false
}

FocusTrayElement(element) {
    try {
        ComCall(3, element) ; SetFocus. Never invoke the application.
        focus := 0
        ComCall(26, element, "Int*", &focus)
        return !!focus
    }
    return false
}

FindTrayIcon(window, icon) {
    if !(uia := TrayAutomation())
        return 0
    root := 0, condition := 0, cache := 0, items := 0, match := 0, byId := 0, idCount := 0
    try {
        notify := icon.area = "main" ? DllCall("FindWindowExW", "Ptr", window, "Ptr", 0,
            "Str", "TrayNotifyWnd", "Ptr", 0, "Ptr") : 0
        ComCall(6, uia, "Ptr", notify ? notify : window, "Ptr*", &root)
        ComCall(18, uia, "Ptr*", &condition)
        ComCall(20, uia, "Ptr*", &cache)
        for id in [30003, 30005, 30009, 30011]
            ComCall(3, cache, "Int", id)
        ComCall(8, root, "Int", 4, "Ptr", condition, "Ptr", cache, "Ptr*", &items)
        count := 0
        ComCall(3, items, "Int*", &count)
        Loop Min(count, 240) {
            element := 0
            ComCall(4, items, "Int", A_Index - 1, "Ptr*", &element)
            try {
                type := 0, focusable := 0
                ComCall(53, element, "Int*", &type)
                if type != icon.type
                    continue
                ComCall(59, element, "Int*", &focusable)
                if !focusable || TrayString(element, 61) != icon.id
                    continue
                sameName := TrayString(element, 55) = icon.name
                if !sameName && icon.id = ""
                    continue
                candidate := ComValue(13, element, 1)
                element := 0
                if icon.id != "" {
                    idCount += 1
                    byId := idCount = 1 ? candidate : 0
                }
                if sameName {
                    if match
                        return 0
                    match := candidate
                }
            } finally {
                if element
                    ObjRelease(element)
            }
        }
        ; The same application can change its tooltip after a menu action.
        return match ? match : byId
    } catch {
        return 0
    } finally {
        for ptr in [items, cache, condition, root]
            if ptr
                ObjRelease(ptr)
    }
}

OpenFocusedOverflow() {
    if !(uia := TrayAutomation())
        return false
    current := 0
    try {
        ComCall(8, uia, "Ptr*", &current)
        id := TrayString(current, 29)
        name := TrayString(current, 23)
        if !RegExMatch(id, "i)^(NotificationChevron|OverflowButton|NotifyIconOverflowButton)$")
            && !RegExMatch(name, "i)^(show hidden icons|показать скрытые значки|отобразить скрытые значки|скрытые значки|显示隐藏的图标|顯示隱藏的圖示)(?:$|[ ,\.])")
            return false
        SendEvent("{Enter}") ; only after verifying the focused control is the chevron
        return true
    } catch {
        return false
    } finally {
        if current
            ObjRelease(current)
    }
}

AdvanceOverflowIconReturn(job, now) {
    if window := VisibleTrayOverflow() {
        if !job.iconAttemptAt {
            job.iconAttemptAt := now
            if RestoreOverflowIcon(window, job.icon) && TrayOverflowOpen() {
                EndFocusReturn(true, "overflow icon", true)
                return true
            }
            return true
        }
        if now - job.iconAttemptAt < 120
            return true
        if RestoreOverflowIcon(window, job.icon) && TrayOverflowOpen() {
            EndFocusReturn(true, "overflow icon", true)
            return true
        }
        TraceState("hidden icon could not be refocused; return to main tray")
        job.icon := 0
        job.requested := false
        return false
    }
    if job.reopenedOverflow
        return true
    if job.requested && TrayFocusConfirmed(job) {
        if OpenFocusedOverflow() {
            job.reopenedOverflow := true
            return true
        }
        TraceState("hidden icons chevron could not be verified; keep main tray focus")
        job.icon := 0
    }
    return false
}
